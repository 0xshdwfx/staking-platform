// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {Staking} from "../../src/Staking.sol";
import {RewardToken} from "../../src/RewardToken.sol";
import {StakingToken} from "../../src/StakingToken.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

contract StakingTest is Test {
    StakingToken public stakingToken;
    RewardToken public rewardToken;
    Staking public staking;

    // test user
    address public user = makeAddr("user");
    uint256 public constant STARTING_USER_BALANCE = 10e18;
    uint256 public constant USER_STAKE_AMOUNT = 1e18;
    uint256 public constant USER_UNSTAKE_AMOUNT = 1e18;
    uint256 public constant USER_EMERGENCY_WITHDRAWAL_AMOUNT = 2e18;
    uint256 public constant TIME_ELAPSED_ONE_DAY = 1 days;
    uint256 public constant TIME_ELAPSED_ONE_YEAR = 365 days;
    uint256 public constant DAILY_REWARD_RATE = 1e17;
    uint256 public constant EXCESSIVE_REWARD_RATE = 3e17;
    uint256 public constant NEW_REWARD_RATE = 2e17;

    // errors
    error StakingTest__TransferFailed();

    // events
    event StakeAdded(address indexed user, uint256 amount);
    event Unstaked(address indexed user, uint256 amount);
    event RewardClaimed(address indexed user, uint256 amount);
    event EmergencyWithdrawal(address indexed user, uint256 amount);
    event RewardRateUpdate(uint256 newRate);

    // set up
    function setUp() public {
        stakingToken = new StakingToken(); //
        rewardToken = new RewardToken();
        staking = new Staking(address(stakingToken), address(rewardToken));

        // transfer tokens from deployer to user
        bool success = stakingToken.transfer(user, STARTING_USER_BALANCE);
        if (!success) revert StakingTest__TransferFailed();

        vm.prank(user);
        stakingToken.approve(address(staking), type(uint256).max);
        rewardToken.transferOwnership(address(staking));
    }

    ///////////////////
    /// Constructor ///
    ///////////////////

    function testDeployRevertsIfStakingTokenAddressIsZero() public {
        vm.expectRevert(Staking.Staking__InvalidTokenAddress.selector);
        new Staking(address(0), address(rewardToken));
    }

    function testDeployRevertsIfRewardTokenAddressIsZero() public {
        vm.expectRevert(Staking.Staking__InvalidTokenAddress.selector);
        new Staking(address(stakingToken), address(0));
    }

    ///////////////////
    ///// Stake ///////
    ///////////////////

    function testStakeRevertsIfAmountIsZero() public {
        vm.prank(user);
        vm.expectRevert(Staking.Staking__InvalidStakeAmount.selector);
        staking.stake(0);
    }

    function testIfPendingRewardsAreStoredIfUserIsAlreadyStaking() public {
        // first stake
        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT); // 1 token

        // advance the time
        vm.warp(block.timestamp + 1 days); // 1 = 1 day

        // calculate expected reward before second stake
        uint256 expectedReward = staking.calculateReward(user);

        // second stake
        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT);

        // check pending rewards
        Staking.UserInfo memory userInfo = staking.getUserInfo(user);
        assertEq(userInfo.pendingRewards, expectedReward);
    }

    function testPendingRewardsNotCalculatedOnUsersFirstStake() public {
        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + 1 days);

        Staking.UserInfo memory userInfo = staking.getUserInfo(user);
        uint256 userPendingRewards = userInfo.pendingRewards;

        assertEq(userPendingRewards, 0, "pendingRewards should return 0 on users first stake");
    }

    function testLastRewardTimeIsResetAfterStake() public {
        // first stake
        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + 1 days);

        // second stake
        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT);

        Staking.UserInfo memory userInfo = staking.getUserInfo(user);
        assertEq(userInfo.lastRewardTime, block.timestamp);
    }

    function testUserStakesExactAmount() public {
        vm.prank(user);

        staking.stake(USER_STAKE_AMOUNT);

        Staking.UserInfo memory userInfoAfterStake = staking.getUserInfo(user);
        uint256 userBalanceAfterStake = userInfoAfterStake.stakedAmount;

        assertEq(userBalanceAfterStake, USER_STAKE_AMOUNT);
    }

    function testStakingTokenIsTransferredFromUserToContract() public {
        vm.startPrank(user);

        uint256 stakingTokenBalanceBeforeStake = stakingToken.balanceOf(address(staking));
        uint256 userBalanceBeforeStake = stakingToken.balanceOf(user);

        staking.stake(USER_STAKE_AMOUNT);

        uint256 stakingTokenBalanceAfterStake = stakingToken.balanceOf(address(staking));
        uint256 userBalanceAfterStake = stakingToken.balanceOf(user);

        vm.stopPrank();

        assertEq(
            stakingTokenBalanceAfterStake,
            stakingTokenBalanceBeforeStake + USER_STAKE_AMOUNT,
            "contract stakingToken balance should increase by exactly USER_STAKE_AMOUNT"
        );
        assertEq(
            userBalanceAfterStake,
            userBalanceBeforeStake - USER_STAKE_AMOUNT,
            "user stakingToken balance should decrease by exactly USER_STAKE_AMOUNT"
        );
    }

    function testTotalStakedIncreasesAfterUserStakes() public {
        vm.startPrank(user);

        uint256 totalStakedAmountBeforeUserStake = staking.getTotalStaked();

        staking.stake(USER_STAKE_AMOUNT);

        uint256 totalStakedAmountAfterUserStake = staking.getTotalStaked();

        vm.stopPrank();

        assertEq(
            totalStakedAmountAfterUserStake,
            totalStakedAmountBeforeUserStake + USER_STAKE_AMOUNT,
            "totalStaked should increase by exactly USER_STAKE_AMOUNT"
        );
    }

    function testRevertWhenContractIsPaused() public {
        staking.pause();

        vm.prank(user);

        vm.expectRevert(Pausable.EnforcedPause.selector);
        staking.stake(USER_STAKE_AMOUNT);
    }

    function testStakeWorksAfterUnpause() public {
        staking.pause();
        staking.unpause();

        vm.startPrank(user);

        staking.stake(USER_STAKE_AMOUNT);

        vm.stopPrank();
    }

    function testAddingStakeEmitsEvent() public {
        vm.prank(user);

        vm.expectEmit(true, false, false, true, address(staking));
        emit StakeAdded(user, USER_STAKE_AMOUNT);

        staking.stake(USER_STAKE_AMOUNT);
    }

    /////////////////////
    ////// Unstake //////
    /////////////////////

    function testUnstakeRevertsIfAmountIsZero() public {
        vm.prank(user);
        vm.expectRevert(Staking.Staking__InvalidStakeAmount.selector);
        staking.unstake(0);
    }

    function testUserHasEnoughStakedBeforeUnstaking() public {
        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.expectRevert(Staking.Staking__AmountToUnstakeExceedsStakedAmount.selector);
        staking.unstake(USER_UNSTAKE_AMOUNT);
    }

    function testUnstakeWorksIfAmountIsExactlyEqualToUserStakeAmount() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        staking.unstake(USER_STAKE_AMOUNT);

        Staking.UserInfo memory userInfo = staking.getUserInfo(user);

        vm.stopPrank();

        assertEq(userInfo.stakedAmount, 0);
    }

    function testUsersStakedAmountDecreasesAfterUnstake() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        Staking.UserInfo memory userInfoBeforeUnstake = staking.getUserInfo(user);
        uint256 userStakedAmountBeforeUnstake = userInfoBeforeUnstake.stakedAmount;

        staking.unstake(USER_UNSTAKE_AMOUNT);

        Staking.UserInfo memory userInfoAfterUnstake = staking.getUserInfo(user);
        uint256 userStakedAmountAfterUnstake = userInfoAfterUnstake.stakedAmount;

        vm.stopPrank();

        assertEq(
            userStakedAmountAfterUnstake,
            userStakedAmountBeforeUnstake - USER_UNSTAKE_AMOUNT,
            "User staked amount should decrease by exactly USER_UNSTAKE_AMOUNT"
        );
    }

    function testTotalStakedDecreasesAfterUserUnstakes() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        uint256 totalStakedAmountBeforeUserUnstake = staking.getTotalStaked();

        staking.unstake(USER_UNSTAKE_AMOUNT);

        uint256 totalStakedAmountAfterUserUnstake = staking.getTotalStaked();

        vm.stopPrank();

        assertEq(
            totalStakedAmountAfterUserUnstake,
            totalStakedAmountBeforeUserUnstake - USER_UNSTAKE_AMOUNT,
            "totalStaked should decrease by exactly USER_UNSTAKE_AMOUNT"
        );
    }

    function testUnstakingEmitsEvent() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.expectEmit(true, false, false, true, address(staking));
        emit Unstaked(user, USER_UNSTAKE_AMOUNT);

        staking.unstake(USER_UNSTAKE_AMOUNT);

        vm.stopPrank();
    }

    function testUnstakeRevertsWhenContractIsPaused() public {
        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT);

        staking.pause();

        vm.prank(user);
        vm.expectRevert(Pausable.EnforcedPause.selector);
        staking.unstake(USER_STAKE_AMOUNT);
    }

    /////////////////////
    //// ClaimReward ////
    /////////////////////

    function testClaimRewardsRevertsAfterEmergencyWithdrawal() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + 1 days);

        staking.emergencyWithdrawal(USER_STAKE_AMOUNT);

        vm.expectRevert(Staking.Staking__CannotClaimAfterEmergencyWithdraw.selector);
        staking.claimReward();

        vm.stopPrank();
    }

    function testClaimRewardsRevertsIfRewardAmountIsZero() public {
        vm.prank(user);
        vm.expectRevert(Staking.Staking__RewardAmountIsZero.selector);
        staking.claimReward();
    }

    function testRewardSentToUser() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + 1 days);
        staking.stake(USER_STAKE_AMOUNT);

        uint256 userTokenBalanceBeforeClaiming = rewardToken.balanceOf(user);

        staking.claimReward();

        uint256 userTokenBalanceAfterClaiming = rewardToken.balanceOf(user);

        vm.stopPrank();

        assertGt(userTokenBalanceAfterClaiming, userTokenBalanceBeforeClaiming);
    }

    function testPendingRewardsIsResetToZero() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + 1 days);
        staking.stake(USER_STAKE_AMOUNT);

        staking.claimReward();

        Staking.UserInfo memory userInfoAfterClaimReward = staking.getUserInfo(user);

        vm.stopPrank();

        assertEq(userInfoAfterClaimReward.pendingRewards, 0, "pendingRewards should be reset to zero after claiming");
    }

    function testClaimRewardEmitsRewardClaimedEvent() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + 1 days);
        staking.stake(USER_STAKE_AMOUNT);

        Staking.UserInfo memory userInfo = staking.getUserInfo(user);
        uint256 pendingRewardsAmount = userInfo.pendingRewards;

        vm.expectEmit(true, false, false, true, address(staking));
        emit RewardClaimed(user, pendingRewardsAmount);

        staking.claimReward();

        vm.stopPrank();
    }

    /////////////////////////
    //// PendingRewards ////
    //////////////////////

    function testPendingRewardsRevertsIfUserDoesNotExist() public {
        vm.prank(user);
        vm.expectRevert(Staking.Staking__InvalidUserAddress.selector);
        staking.pendingRewards(address(0));
    }

    function testPendingRewardsReturnsStoredAmount() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + 1 days);
        staking.stake(USER_STAKE_AMOUNT);

        Staking.UserInfo memory userInfo = staking.getUserInfo(user);
        uint256 userPendingRewards = userInfo.pendingRewards;

        uint256 pendingRewardsReturnedAmount = staking.pendingRewards(user);

        vm.stopPrank();

        assertEq(
            pendingRewardsReturnedAmount,
            userPendingRewards,
            "pendingRewards() should return the same amount as stored in user info"
        );
    }

    function testPendingRewardsReturnsZeroWhenUserHasNoStake() public view {
        uint256 pendingRewardsReturnedAmount = staking.pendingRewards(user);

        assertEq(pendingRewardsReturnedAmount, 0, "pendingRewards() should return 0 for a user with no stake");
    }

    /////////////////////////////
    //// EmergencyWithdrawal ////
    ////////////////////////////

    function testRevertIfAmountToWithdrawIsZero() public {
        vm.prank(user);
        vm.expectRevert(Staking.Staking__InvalidStakeAmount.selector);
        staking.emergencyWithdrawal(0);
    }

    function testRevertIfAmountToWithdrawExceedsStakedAmount() public {
        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.expectRevert(Staking.Staking__AmountToWithdrawExceedsStakedAmount.selector);
        staking.emergencyWithdrawal(USER_EMERGENCY_WITHDRAWAL_AMOUNT);
    }

    function testEmergencyWithdrawalEmitsEvent() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        Staking.UserInfo memory userInfo = staking.getUserInfo(user);
        uint256 userStakedAmount = userInfo.stakedAmount;

        vm.expectEmit(true, false, false, true, address(staking));
        emit EmergencyWithdrawal(user, userStakedAmount);

        staking.emergencyWithdrawal(userStakedAmount);

        vm.stopPrank();
    }

    function testEmergencyWithdrawalMarksUserAsEmergencyWithdrawn() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        // verify user is not marked as emergency withdrawn initially
        assertEq(
            staking.emergencyWithdrawn(user),
            false,
            "user should be marked as emergency withdrawn after emergency withdrawal"
        );

        staking.emergencyWithdrawal(USER_STAKE_AMOUNT);

        assertEq(staking.emergencyWithdrawn(user), true);

        vm.stopPrank();
    }

    function testEmergencyWithdrawalRevertsForPartialAmount() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.expectRevert(Staking.Staking__EmergencyWithdrawalMustBeFullStake.selector);
        staking.emergencyWithdrawal(USER_STAKE_AMOUNT / 2);

        vm.stopPrank();
    }

    function testEmergencyWithdrawalClearsStakeAndTotalStaked() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        staking.emergencyWithdrawal(USER_STAKE_AMOUNT);

        Staking.UserInfo memory userInfo = staking.getUserInfo(user);

        vm.stopPrank();

        assertEq(userInfo.stakedAmount, 0);
        assertEq(staking.getTotalStaked(), 0);
    }

    function testEmergencyWithdrawalForfeitsPendingRewards() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_DAY);

        // Checkpoint accrued rewards into pendingRewards.
        staking.stake(USER_STAKE_AMOUNT);

        Staking.UserInfo memory userInfoBeforeWithdrawal = staking.getUserInfo(user);
        assertGt(userInfoBeforeWithdrawal.pendingRewards, 0);

        // The full emergency exit must forfeit those rewards.
        staking.emergencyWithdrawal(USER_STAKE_AMOUNT * 2);

        Staking.UserInfo memory userInfoAfterWithdrawal = staking.getUserInfo(user);

        vm.stopPrank();

        assertEq(userInfoAfterWithdrawal.stakedAmount, 0);
        assertEq(userInfoAfterWithdrawal.pendingRewards, 0);
        assertEq(staking.getTotalStaked(), 0);
    }

    function testStakeRevertsAfterEmergencyWithdrawal() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);
        staking.emergencyWithdrawal(USER_STAKE_AMOUNT);

        vm.expectRevert(Staking.Staking__CannotStakeAfterEmergencyWithdraw.selector);
        staking.stake(USER_STAKE_AMOUNT);

        vm.stopPrank();
    }

    function testEmergencyWithdrawalWorksWhenContractIsPaused() public {
        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT);

        staking.pause();

        vm.prank(user);
        staking.emergencyWithdrawal(USER_STAKE_AMOUNT);

        Staking.UserInfo memory userInfo = staking.getUserInfo(user);

        assertEq(userInfo.stakedAmount, 0);
        assertEq(staking.getTotalStaked(), 0);
        assertTrue(staking.emergencyWithdrawn(user));
    }

    //////////////////////////
    //// CalculateReward ////
    ////////////////////////

    function testCalculateRewardsRevertsIfUserDoesNotExist() public {
        vm.prank(user);
        vm.expectRevert(Staking.Staking__InvalidUserAddress.selector);
        staking.calculateReward(address(0));
    }

    function testCalculateRewardReturnsZeroIfNoTimeHasPassed() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        uint256 calculateRewardsReturnedAmount = staking.calculateReward(user);

        vm.stopPrank();

        assertEq(
            calculateRewardsReturnedAmount, 0, "calculateReward should return 0 when no time has elapsed since stake"
        );
    }

    function testCalculateRewardsIsCorrectAfterOneDayHasPassed() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + 1 days);

        uint256 reward = (USER_STAKE_AMOUNT * TIME_ELAPSED_ONE_DAY * DAILY_REWARD_RATE) / (365 days * 1e18);
        uint256 calculateRewardsReturnedAmount = staking.calculateReward(user);

        vm.stopPrank();

        assertEq(
            calculateRewardsReturnedAmount,
            reward,
            "calculateReward should return correct amount after 1 day has elapsed"
        );
    }

    function testCalculateRewardsIsCorrectAfter365DaysHavePassed() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + 365 days);

        uint256 reward = (USER_STAKE_AMOUNT * TIME_ELAPSED_ONE_YEAR * DAILY_REWARD_RATE) / (365 days * 1e18);
        uint256 calculateRewardsReturnedAmount = staking.calculateReward(user);

        vm.stopPrank();

        assertEq(
            calculateRewardsReturnedAmount,
            reward,
            "calculateReward should return correct amount after 1 year has elapsed"
        );
    }

    function testCalculateRewardsIsCorrectForUserWhoHasStakedAmountOfZero() public {
        vm.prank(user);

        uint256 returnedReward = staking.calculateReward(user);

        assertEq(returnedReward, 0, "calculateReward should return 0 for a user who has staked zero");
    }

    function testCalculateRewardsEarnsTenPercentApr() public {
        vm.prank(user);

        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + 365 days);

        uint256 returnedReward = staking.calculateReward(user);
        uint256 expectedRWT = 1e17;

        assertEq(returnedReward, expectedRWT, "1 year staked should earn 10% APR");
    }

    ////////////////////////
    //// SetRewardRate ////
    //////////////////////

    function testSetRewardRateRevertsIfNewRateIsZero() public {
        vm.expectRevert(Staking.Staking__ExcessiveRewardRate.selector);
        staking.setRewardRate(0);
    }

    function testSetRewardRateRevertsIfNewRateIsGreaterThanMaxRewardRate() public {
        vm.expectRevert(Staking.Staking__ExcessiveRewardRate.selector);
        staking.setRewardRate(EXCESSIVE_REWARD_RATE);
    }

    function testDailyRewardRateIsSetToNewRate() public {
        staking.setRewardRate(NEW_REWARD_RATE);

        uint256 dailyRewardRateAfterRateChange = staking.getDailyRewardRate();

        assertEq(
            dailyRewardRateAfterRateChange,
            NEW_REWARD_RATE,
            "dailyRewardRate should be updated to the new rate after setRewardRate"
        );
    }

    /**
     * @notice Documents the current simplified reward-rate semantics.
     * @dev Because accrual is not checkpointed when the rate changes, the new
     *      rate is applied to the full uncheckpointed period on the next read
     *      or state-changing interaction. A production implementation should
     *      use rate-period checkpoints or reward-per-token accounting instead.
     */
    function testRewardRateChangeAppliesToUncheckpointedAccrual() public {
        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_DAY);
        staking.setRewardRate(NEW_REWARD_RATE);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_DAY);

        uint256 expectedReward = (USER_STAKE_AMOUNT * 2 days * NEW_REWARD_RATE) / (365 days * 1e18);

        assertEq(
            staking.calculateReward(user), expectedReward, "the current rate applies to the full uncheckpointed period"
        );
    }

    function testSetRewardRateRevertsIfCallerIsNotOwner() public {
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, user));
        staking.setRewardRate(NEW_REWARD_RATE);
    }

    function testSetRewardRateEmitsRewardRateUpdateEvent() public {
        vm.expectEmit(false, false, false, true, address(staking));
        emit RewardRateUpdate(NEW_REWARD_RATE);

        staking.setRewardRate(NEW_REWARD_RATE);
    }
}
