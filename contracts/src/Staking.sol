// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {RewardToken} from "./RewardToken.sol";

/**
 * @author  0xshdwfx
 * @title   Staking
 * @dev     Staking contract enabling users to stake ERC20 tokens and earn rewards.
 *          Implements reentrancy protection, pausable functionality, and owner-controlled
 *          reward distribution via the RewardToken contract. Uses immutable token reference
 *          for gas efficiency and security.
 * @notice  Users can stake tokens, claim rewards, and unstake. The contract owner can
 *          pause/unpause staking operations and control reward distribution through the
 *          RewardToken mint function.
 */

contract Staking is Ownable, ReentrancyGuard, Pausable {
    using SafeERC20 for IERC20;

    ////////////////
    //// Types ////
    ///////////////

    /**
     * @notice Per-user staking position and reward checkpoint.
     * @param stakedAmount Tokens currently staked by the user, in token wei.
     * @param pendingRewards Rewards settled but not yet claimed, in RWT wei.
     * @param rewardPerTokenPaid Value of the reward-per-token accumulator at the
     *        user's last settlement, scaled by 1e18.
     */
    struct UserInfo {
        uint256 stakedAmount;
        uint256 pendingRewards;
        uint256 rewardPerTokenPaid;
    }

    ////////////////////////
    /// State Variables ///
    //////////////////////

    IERC20 public immutable STAKING_TOKEN;
    RewardToken public immutable REWARD_TOKEN;

    uint256 public totalStaked;
    /**
     * @notice Global annual reward rate in 18-decimal fixed-point format.
     * @dev `1e17` represents a 10% annual reward rate.
     */
    uint256 public annualRewardRate = 1e17;
    uint256 public constant MAX_REWARD_RATE = 2e17; // 20% annual reward rate - 0.2 * 1e18 = 2e17
    /**
     * @notice Accumulated reward per staked token, scaled by 1e18, as of `lastUpdateTime`.
     */
    uint256 public rewardPerTokenStored;
    /**
     * @notice Timestamp at which `rewardPerTokenStored` was last updated.
     */
    uint256 public lastUpdateTime;

    mapping(address => UserInfo) public userInfo;
    mapping(address => bool) public emergencyWithdrawn;

    /////////////////
    /// Events //////
    /////////////////

    event StakeAdded(address indexed user, uint256 amount);
    event Unstaked(address indexed user, uint256 amount);
    event RewardClaimed(address indexed user, uint256 amount);
    event RewardRateUpdate(uint256 oldRate, uint256 newRate);
    event EmergencyWithdrawal(address indexed user, uint256 amount);

    /////////////////
    /// Errors //////
    /////////////////

    error Staking__InvalidTokenAddress();
    error Staking__InvalidStakeAmount();
    error Staking__AmountToUnstakeExceedsStakedAmount();
    error Staking__CannotClaimAfterEmergencyWithdraw();
    error Staking__EmergencyWithdrawalMustBeFullStake();
    error Staking__CannotStakeAfterEmergencyWithdraw();
    error Staking__RewardAmountIsZero();
    error Staking__InvalidRewardRate();
    error Staking__AmountToWithdrawExceedsStakedAmount();

    /////////////////
    /// Modifiers ///
    /////////////////

    /**
     * @notice Runs `_updateReward` before the function body.
     * @param _user The account to settle, or address(0) to update only the global accumulator.
     */
    modifier updateReward(address _user) {
        _updateReward(_user);
        _;
    }

    ///////////////////
    /// Constructor ///
    ///////////////////

    /**
     * @notice Initialises the Staking contract with staking and reward token references.
     * @param _stakingToken The address of the ERC20 token used for staking.
     * @param _rewardToken The address of the deployed RewardToken contract.
     * @dev Validates that tokenAddress is not zero. Initializes Ownable with msg.sender.
     *      Stores both token references as immutable for gas efficiency and security.
     * @custom:error Staking__InvalidTokenAddress if either _stakingToken or _rewardToken is address(0).
     */
    constructor(address _stakingToken, address _rewardToken) Ownable(msg.sender) {
        if (_stakingToken == address(0)) revert Staking__InvalidTokenAddress();
        if (_rewardToken == address(0)) revert Staking__InvalidTokenAddress();

        STAKING_TOKEN = IERC20(_stakingToken);
        REWARD_TOKEN = RewardToken(_rewardToken);
    }

    ///////////////////
    /// Functions /////
    ///////////////////

    /**
     * @notice Stakes tokens to earn rewards.
     * @param amount Amount of staking tokens to deposit, denominated in the
     *        token's smallest unit.
     * @dev A user cannot create a new staking position after using emergency
     *      withdrawal under the current terminal-state design.
     *
     * @custom:error Staking__CannotStakeAfterEmergencyWithdraw if the caller
     *               previously completed an emergency withdrawal.
     * @custom:error Staking__InvalidStakeAmount if `amount` is zero.
     */
    function stake(uint256 amount) external whenNotPaused nonReentrant updateReward(msg.sender) {
        if (emergencyWithdrawn[msg.sender]) {
            revert Staking__CannotStakeAfterEmergencyWithdraw();
        }

        if (amount == 0) {
            revert Staking__InvalidStakeAmount();
        }

        UserInfo storage user = userInfo[msg.sender];

        // pull tokens in before updating balances (deliberate): if the transfer fails,
        // no state has changed. Safe from reentrancy via nonReentrant.
        STAKING_TOKEN.safeTransferFrom(msg.sender, address(this), amount);

        user.stakedAmount += amount;
        totalStaked += amount;

        emit StakeAdded(msg.sender, amount);
    }

    /**
     * @notice Unstakes tokens and returns them to the caller.
     * @param amount Amount of staking tokens to unstake, in token wei.
     * @dev Rewards accrued up to this call are settled into `pendingRewards` by
     *      `updateReward` before the stake is reduced. Not callable while paused.
     * @custom:error Staking__InvalidStakeAmount if `amount` is zero.
     * @custom:error Staking__AmountToUnstakeExceedsStakedAmount if `amount` exceeds
     *               the caller's staked balance.
     */
    function unstake(uint256 amount) external whenNotPaused nonReentrant updateReward(msg.sender) {
        // validate to ensure amount to unstake is not 0
        if (amount == 0) revert Staking__InvalidStakeAmount();

        UserInfo storage user = userInfo[msg.sender];

        // validate to ensure user has enough staked before withdrawing
        if (amount > user.stakedAmount) revert Staking__AmountToUnstakeExceedsStakedAmount();

        // update balances
        user.stakedAmount -= amount;
        totalStaked -= amount;

        // transfer users staked tokens from contract back to user
        STAKING_TOKEN.safeTransfer(msg.sender, amount);

        // emit event
        emit Unstaked(msg.sender, amount);
    }

    /**
     * @notice Claims all of the caller's accrued rewards.
     * @dev `updateReward` first settles rewards up to this call into `pendingRewards`,
     *      which are then minted to the caller and reset to zero. Remains callable
     *      while paused.
     * @custom:error Staking__CannotClaimAfterEmergencyWithdraw if the caller
     *               previously completed an emergency withdrawal.
     * @custom:error Staking__RewardAmountIsZero if the caller has no rewards to claim.
     */
    function claimReward() external nonReentrant updateReward(msg.sender) {
        // prevent claiming after emergency withdrawal
        if (emergencyWithdrawn[msg.sender]) revert Staking__CannotClaimAfterEmergencyWithdraw();

        UserInfo storage user = userInfo[msg.sender];

        // validate to ensure reward amount is not 0
        uint256 rewardAmount = user.pendingRewards;
        if (rewardAmount == 0) revert Staking__RewardAmountIsZero();

        // clear pending rewards
        user.pendingRewards = 0;

        // send reward to user
        REWARD_TOKEN.mint(msg.sender, rewardAmount);

        // emit event
        emit RewardClaimed(msg.sender, rewardAmount);
    }

    /**
     * @notice Returns the current reward-per-token accumulator, scaled by 1e18.
     * @dev Returns the stored value when nothing is staked, so the accumulator does not
     *      grow while the pool is empty (and does not jump from `lastUpdateTime == 0`
     *      on the first stake).
     */
    function rewardPerToken() public view returns (uint256) {
        if (totalStaked == 0) {
            return rewardPerTokenStored;
        }

        return rewardPerTokenStored + (annualRewardRate * (block.timestamp - lastUpdateTime) / 365 days);
    }

    /**
     * @notice Returns the total unclaimed rewards of `_user`, in RWT wei.
     * @param _user The account to query.
     * @dev pendingRewards + stakedAmount * (rewardPerToken() - rewardPerTokenPaid) / 1e18.
     */
    function earned(address _user) public view returns (uint256) {
        UserInfo memory user = userInfo[_user];

        return user.pendingRewards + (user.stakedAmount * (rewardPerToken() - user.rewardPerTokenPaid)) / 1e18;
    }

    /**
     * @notice Performs a full emergency withdrawal of the caller's staked tokens.
     * @param amount The caller's complete staked balance.
     * @dev Emergency withdrawal bypasses the pause mechanism and forfeits all
     *      pending rewards. Partial emergency withdrawals are not permitted.
     *      It deliberately does not use `updateReward`, so users can always recover
     *      their stake even if the reward accounting is faulty.
     *      After emergency withdrawal, the caller cannot claim rewards or create
     *      a new staking position under the current contract design.
     * @custom:error Staking__InvalidStakeAmount if `amount` is zero.
     * @custom:error Staking__AmountToWithdrawExceedsStakedAmount if `amount`
     *      exceeds the caller's staked balance.
     * @custom:error Staking__EmergencyWithdrawalMustBeFullStake if `amount`
     *      is less than the caller's complete staked balance.
     */
    function emergencyWithdrawal(uint256 amount) external nonReentrant {
        if (amount == 0) {
            revert Staking__InvalidStakeAmount();
        }

        UserInfo storage user = userInfo[msg.sender];

        if (amount > user.stakedAmount) {
            revert Staking__AmountToWithdrawExceedsStakedAmount();
        }

        if (amount != user.stakedAmount) {
            revert Staking__EmergencyWithdrawalMustBeFullStake();
        }

        uint256 withdrawnAmount = user.stakedAmount;

        user.stakedAmount = 0;
        user.pendingRewards = 0;

        totalStaked -= withdrawnAmount;
        emergencyWithdrawn[msg.sender] = true;

        STAKING_TOKEN.safeTransfer(msg.sender, withdrawnAmount);

        emit EmergencyWithdrawal(msg.sender, withdrawnAmount);
    }

    /**
     * @notice Updates the annual reward rate (owner only).
     * @param newRate The new annual reward rate in 18-decimal fixed-point format.
     *        For example, `1e17` represents 10% APR.
     * @dev `updateReward(address(0))` records all accrual up to this call at the
     *      old rate before the new rate is set, so rate changes apply only from
     *      this point forward.
     * @custom:error Staking__InvalidRewardRate if `newRate` is zero or exceeds
     *               the maximum permitted annual reward rate.
     */
    function setRewardRate(uint256 newRate) external onlyOwner updateReward(address(0)) {
        if (newRate == 0 || newRate > MAX_REWARD_RATE) revert Staking__InvalidRewardRate();

        uint256 oldRate = annualRewardRate;

        annualRewardRate = newRate;

        emit RewardRateUpdate(oldRate, newRate);
    }

    /**
     * @notice Pause staking and unstaking (emergency only).
     * @dev Only owner. Users can still claim rewards and emergency withdraw.
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @notice Resume staking and unstaking.
     * @dev Only owner.
     */
    function unpause() external onlyOwner {
        _unpause();
    }

    ////////////////////////////
    ///// Getter Functions /////
    ///////////////////////////

    function getUserInfo(address _user) external view returns (UserInfo memory) {
        return userInfo[_user];
    }

    //////////////////
    /// Internal /////
    //////////////////

    /**
     * @notice Settles global and per-user reward accounting.
     * @param _user The account to settle, or address(0) to update only the global accumulator.
     * @dev Must run before any change to `stakedAmount`, `totalStaked` or `annualRewardRate`,
     *      so that past accrual is recorded at the old values.
     */
    function _updateReward(address _user) internal {
        rewardPerTokenStored = rewardPerToken();
        lastUpdateTime = block.timestamp;
        if (_user != address(0)) {
            UserInfo storage user = userInfo[_user];
            user.pendingRewards = earned(_user);
            user.rewardPerTokenPaid = rewardPerTokenStored;
        }
    }
}
