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
    uint256 public annualRate = 1e17;
    uint256 private constant MAX_REWARD_RATE = 2e17; // 20% annual reward rate - 0.2 * 1e18 = 2e17
    uint256 public rewardPerTokenStored;
    uint256 public lastUpdateTime;

    mapping(address => UserInfo) public userInfo;
    mapping(address => bool) public emergencyWithdrawn;

    /////////////////
    /// Events //////
    /////////////////

    event StakeAdded(address indexed user, uint256 amount);
    event Unstaked(address indexed user, uint256 amount);
    event RewardClaimed(address indexed user, uint256 amount);
    event RewardRateUpdate(uint256 newRate);
    event EmergencyWithdrawal(address indexed user, uint256 amount);

    /////////////////
    /// Errors //////
    /////////////////

    error Staking__InvalidTokenAddress();
    error Staking__InvalidStakeAmount();
    error Staking__InvalidUserAddress();
    error Staking__AmountToUnstakeExceedsStakedAmount();
    error Staking__CannotClaimAfterEmergencyWithdraw();
    error Staking__EmergencyWithdrawalMustBeFullStake();
    error Staking__CannotStakeAfterEmergencyWithdraw();
    error Staking__RewardAmountIsZero();
    error Staking__ExcessiveRewardRate();
    error Staking__AmountToWithdrawExceedsStakedAmount();

    /////////////////
    /// Modifiers ///
    /////////////////

    modifier updateReward(address _user) {
        rewardPerTokenStored = rewardPerToken();
        lastUpdateTime = block.timestamp;

        if (_user != address(0)) {
            UserInfo storage user = userInfo[_user];
            user.pendingRewards = earned(_user);
            user.rewardPerTokenPaid = rewardPerTokenStored;
        }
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
    function stake(uint256 amount) external whenNotPaused nonReentrant {
        if (emergencyWithdrawn[msg.sender]) {
            revert Staking__CannotStakeAfterEmergencyWithdraw();
        }

        if (amount == 0) {
            revert Staking__InvalidStakeAmount();
        }

        UserInfo storage user = userInfo[msg.sender];

        if (user.stakedAmount > 0) {
            user.pendingRewards += calculateReward(msg.sender);
        }

        user.lastRewardTime = block.timestamp;

        STAKING_TOKEN.safeTransferFrom(msg.sender, address(this), amount);

        user.stakedAmount += amount;
        totalStaked += amount;

        emit StakeAdded(msg.sender, amount);
    }

    /**
     * @notice Unstake tokens.
     * @param amount Amount of staking tokens to unstake.
     * @dev Calculates pending reward, removes stake, and updates balances.
     *      Protected by reentrancy guard and pausable modifier.
     * @custom:error Staking__InvalidStakeAmount if amount == 0.
     * @custom:error Staking__AmountToUnstakeExceedsStakedAmount if unstake amount is greater than staked amount.
     */
    function unstake(uint256 amount) external whenNotPaused nonReentrant {
        // validate to ensure amount to unstake is not 0
        if (amount == 0) revert Staking__InvalidStakeAmount();

        UserInfo storage user = userInfo[msg.sender];

        // validate to ensure user has enough staked before withdrawing
        if (amount > user.stakedAmount) revert Staking__AmountToUnstakeExceedsStakedAmount();

        // calculate and store pending rewards if user already staking
        if (user.stakedAmount > 0) {
            user.pendingRewards += calculateReward(msg.sender);
        }

        // reset time
        user.lastRewardTime = block.timestamp;

        // transfer users staked tokens from contract back to user
        STAKING_TOKEN.safeTransfer(msg.sender, amount);

        // update balances
        user.stakedAmount -= amount;
        totalStaked -= amount;

        // emit event
        emit Unstaked(msg.sender, amount);
    }

    /**
     * @notice Claim accrued rewards from staking.
     * @dev Validates that pending rewards exist, mints reward tokens to the user,
     *      clears pending rewards balance, and resets the reward calculation timer.
     *      Protected by reentrancy guard and pausable modifier.
     * @custom:error Staking__RewardAmountIsZero if pendingRewards == 0.
     */
    function claimReward() external nonReentrant {
        // prevent claiming after emergency withdrawal
        if (emergencyWithdrawn[msg.sender]) revert Staking__CannotClaimAfterEmergencyWithdraw();

        UserInfo storage user = userInfo[msg.sender];

        // update the stored state before claiming
        user.pendingRewards += calculateReward(msg.sender);

        // validate to ensure reward amount is not 0
        uint256 rewardAmount = user.pendingRewards;
        if (rewardAmount == 0) revert Staking__RewardAmountIsZero();

        // send reward to user
        REWARD_TOKEN.mint(msg.sender, rewardAmount);

        // clear pending rewards
        user.pendingRewards = 0;

        // reset time
        user.lastRewardTime = block.timestamp;

        // emit event
        emit RewardClaimed(msg.sender, rewardAmount);
    }

    function rewardPerToken() public view returns (uint256) {
        if (totalStaked == 0) {
            return rewardPerTokenStored;
        }

        return rewardPerTokenStored + (annualRate * (block.timestamp - lastUpdateTime) / 365 days);
    }

    /**
     * @notice View total pending rewards for a user.
     * @param _user The user address to check.
     * @return Total pending rewards in wei (stored + accrued since last calculation).
     * @dev Includes both claimed-but-not-withdrawn rewards and newly accrued earnings.
     * @custom:error Staking__InvalidUserAddress if _user is address(0).
     */
    function pendingRewards(address _user) external view returns (uint256) {
        if (_user == address(0)) revert Staking__InvalidUserAddress();

        UserInfo memory user = userInfo[_user];

        // calculate and store pending rewards if user already staking
        if (user.stakedAmount > 0) {
            user.pendingRewards += calculateReward(_user);
        }

        return user.pendingRewards;
    }

    function earned(address _user) public view returns (uint256) {
        UserInfo memory user = userInfo[_user];

        return user.pendingRewards + (user.stakedAmount * (rewardPerToken() - user.rewardPerTokenPaid)) / 1e18;
    }

    /**
     * @notice Performs a full emergency withdrawal of the caller's staked tokens.
     * @param amount The caller's complete staked balance.
     * @dev Emergency withdrawal bypasses the pause mechanism and forfeits all
     *      pending rewards. Partial emergency withdrawals are not permitted.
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
        user.lastRewardTime = block.timestamp;

        totalStaked -= withdrawnAmount;
        emergencyWithdrawn[msg.sender] = true;

        STAKING_TOKEN.safeTransfer(msg.sender, withdrawnAmount);

        emit EmergencyWithdrawal(msg.sender, withdrawnAmount);
    }

    /**
     * @notice Calculates accrued rewards for a user based on stake amount and time elapsed.
     * @param _user The address of the user.
     * @return Reward amount in wei earned since last calculation.
     * @dev Uses 10% APR with formula: (stakedAmount × timeElapsed × rate) / (365 days × 1e18).
     *      Multiplies before dividing to preserve precision.
     * @custom:error Staking__InvalidUserAddress if _user is address(0).
     */
    function calculateReward(address _user) public view returns (uint256) {
        if (_user == address(0)) revert Staking__InvalidUserAddress();

        UserInfo memory user = userInfo[_user];

        // time elapsed since last reward calculation
        uint256 timeElapsed = block.timestamp - user.lastRewardTime;

        uint256 reward = (user.stakedAmount * timeElapsed * annualRate) / (365 days * 1e18);

        return reward;
    }

    /**
     * @notice Update the annual reward rate (owner only).
     * @param newRate newRate The new annual reward rate in 18-decimal fixed-point format.
     *                For example, `1e17` represents 10% APR.).
     * @dev The new rate is applied to all reward accrual that has not yet been
     *      checkpointed for each user. Consequently, changing the rate can affect
     *      rewards accrued before the update if those rewards have not already
     *      been stored through a state-changing interaction.
     *
     *      This implementation does not provide strict future-only rate changes.
     *      A future-only rate model would require checkpointing or a global
     *      reward-per-token accounting redesign.
     * @custom:error Staking__ExcessiveRewardRate if `newRate` is zero or exceeds
     *               the maximum permitted annual reward rate.
     */
    function setRewardRate(uint256 newRate) external onlyOwner {
        if (newRate == 0 || newRate > MAX_REWARD_RATE) revert Staking__ExcessiveRewardRate();

        annualRate = newRate;

        emit RewardRateUpdate(newRate);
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

    function getTotalStaked() external view returns (uint256) {
        return totalStaked;
    }

    function getAnnualRewardRate() external view returns (uint256) {
        return annualRate;
    }
}
