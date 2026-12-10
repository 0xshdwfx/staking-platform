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
    address public newUser = makeAddr("newUser");
    uint256 public constant STARTING_USER_BALANCE = 10e18;
    uint256 public constant USER_STAKE_AMOUNT = 1e18;
    uint256 public constant USER_UNSTAKE_AMOUNT = 1e18;
    uint256 public constant USER_EMERGENCY_WITHDRAWAL_AMOUNT = 2e18;
    uint256 public constant TIME_ELAPSED_ONE_DAY = 1 days;
    uint256 public constant TIME_ELAPSED_ONE_YEAR = 365 days;
    uint256 public constant ANNUAL_REWARD_RATE = 1e17;
    uint256 public constant EXCESSIVE_REWARD_RATE = 3e17;
    uint256 public constant NEW_REWARD_RATE = 2e17;

    // errors
    error StakingTest__TransferFailed();

    // events
    event StakeAdded(address indexed user, uint256 amount);
    event Unstaked(address indexed user, uint256 amount);
    event RewardClaimed(address indexed user, uint256 amount);
    event EmergencyWithdrawal(address indexed user, uint256 amount);
    event RewardRateUpdate(uint256 oldRate, uint256 newRate);

    // set up
    function setUp() public {
        stakingToken = new StakingToken();
        rewardToken = new RewardToken();
        staking = new Staking(address(stakingToken), address(rewardToken));

        // transfer tokens from deployer to user
        bool success = stakingToken.transfer(user, STARTING_USER_BALANCE);
        if (!success) revert StakingTest__TransferFailed();

        // transfer tokens from deployer to new user
        bool newUserSuccess = stakingToken.transfer(newUser, STARTING_USER_BALANCE);
        if (!newUserSuccess) revert StakingTest__TransferFailed();

        vm.prank(user);
        stakingToken.approve(address(staking), type(uint256).max);

        vm.prank(newUser);
        stakingToken.approve(address(staking), type(uint256).max);

        rewardToken.transferOwnership(address(staking));
    }

    ///////////////////
    /// Constructor ///
    ///////////////////

    function test_DeployRevertsIfStakingTokenAddressIsZero() public {
        vm.expectRevert(Staking.Staking__InvalidTokenAddress.selector);
        new Staking(address(0), address(rewardToken));
    }

    function test_DeployRevertsIfRewardTokenAddressIsZero() public {
        vm.expectRevert(Staking.Staking__InvalidTokenAddress.selector);
        new Staking(address(stakingToken), address(0));
    }

    ///////////////////
    ///// Stake ///////
    ///////////////////

    function test_StakeRevertsIfAmountIsZero() public {
        vm.prank(user);
        vm.expectRevert(Staking.Staking__InvalidStakeAmount.selector);
        staking.stake(0);
    }

    function test_IfPendingRewardsAreStoredIfUserIsAlreadyStaking() public {
        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_DAY);

        uint256 expectedReward = staking.earned(user);

        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT);

        Staking.UserInfo memory userInfo = staking.getUserInfo(user);
        assertEq(
            userInfo.pendingRewards,
            expectedReward,
            "second stake should save rewards earned so far into pendingRewards"
        );
    }

    function test_PendingRewardsNotCalculatedOnUsersFirstStake() public {
        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_DAY);

        Staking.UserInfo memory userInfo = staking.getUserInfo(user);
        uint256 userPendingRewards = userInfo.pendingRewards;

        assertEq(
            userPendingRewards,
            0,
            "pendingRewards should stay 0 after the first stake, since nothing is settled until the next checkpoint"
        );
    }

    function test_LastUpdateTimeIsResetAfterStake() public {
        // first stake
        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_DAY);

        // second stake
        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT);

        assertEq(
            staking.lastUpdateTime(),
            block.timestamp,
            "lastUpdateTime should be set to the current block time after a stake"
        );
    }

    function test_UserStakesExactAmount() public {
        vm.prank(user);

        staking.stake(USER_STAKE_AMOUNT);

        Staking.UserInfo memory userInfoAfterStake = staking.getUserInfo(user);
        uint256 userBalanceAfterStake = userInfoAfterStake.stakedAmount;

        assertEq(userBalanceAfterStake, USER_STAKE_AMOUNT, "user's stakedAmount should equal exactly USER_STAKE_AMOUNT");
    }

    function test_StakingTokenIsTransferredFromUserToContract() public {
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

    function test_TotalStakedIncreasesAfterUserStakes() public {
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

    function test_RevertWhenContractIsPaused() public {
        staking.pause();

        vm.prank(user);

        vm.expectRevert(Pausable.EnforcedPause.selector);
        staking.stake(USER_STAKE_AMOUNT);
    }

    function test_StakeWorksAfterUnpause() public {
        staking.pause();
        staking.unpause();

        vm.startPrank(user);

        staking.stake(USER_STAKE_AMOUNT);

        vm.stopPrank();
    }

    function test_AddingStakeEmitsEvent() public {
        vm.prank(user);

        vm.expectEmit(true, false, false, true, address(staking));
        emit StakeAdded(user, USER_STAKE_AMOUNT);

        staking.stake(USER_STAKE_AMOUNT);
    }

    /////////////////////
    ////// Unstake //////
    /////////////////////

    function test_UnstakeRevertsIfAmountIsZero() public {
        vm.prank(user);
        vm.expectRevert(Staking.Staking__InvalidStakeAmount.selector);
        staking.unstake(0);
    }

    function test_UserHasEnoughStakedBeforeUnstaking() public {
        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.expectRevert(Staking.Staking__AmountToUnstakeExceedsStakedAmount.selector);
        staking.unstake(USER_UNSTAKE_AMOUNT);
    }

    function test_UnstakeWorksIfAmountIsExactlyEqualToUserStakeAmount() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        staking.unstake(USER_STAKE_AMOUNT);

        Staking.UserInfo memory userInfo = staking.getUserInfo(user);

        vm.stopPrank();

        assertEq(userInfo.stakedAmount, 0, "stakedAmount should be 0 after unstaking the full stake");
    }

    function test_UsersStakedAmountDecreasesAfterUnstake() public {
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
            "user staked amount should decrease by exactly USER_UNSTAKE_AMOUNT"
        );
    }

    function test_TotalStakedDecreasesAfterUserUnstakes() public {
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

    function test_UnstakingEmitsEvent() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.expectEmit(true, false, false, true, address(staking));
        emit Unstaked(user, USER_UNSTAKE_AMOUNT);

        staking.unstake(USER_UNSTAKE_AMOUNT);

        vm.stopPrank();
    }

    function test_UnstakeRevertsWhenContractIsPaused() public {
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

    function test_ClaimRewardsRevertsAfterEmergencyWithdrawal() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_DAY);

        staking.emergencyWithdrawal(USER_STAKE_AMOUNT);

        vm.expectRevert(Staking.Staking__CannotClaimAfterEmergencyWithdraw.selector);
        staking.claimReward();

        vm.stopPrank();
    }

    function test_ClaimRewardsRevertsIfRewardAmountIsZero() public {
        vm.prank(user);
        vm.expectRevert(Staking.Staking__RewardAmountIsZero.selector);
        staking.claimReward();
    }

    function test_RewardSentToUser() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_DAY);
        staking.stake(USER_STAKE_AMOUNT);

        uint256 userTokenBalanceBeforeClaiming = rewardToken.balanceOf(user);

        staking.claimReward();

        uint256 userTokenBalanceAfterClaiming = rewardToken.balanceOf(user);

        vm.stopPrank();

        assertGt(
            userTokenBalanceAfterClaiming,
            userTokenBalanceBeforeClaiming,
            "user's reward token balance should increase after claiming"
        );
    }

    function test_PendingRewardsIsResetToZero() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_DAY);
        staking.stake(USER_STAKE_AMOUNT);

        staking.claimReward();

        Staking.UserInfo memory userInfoAfterClaimReward = staking.getUserInfo(user);

        vm.stopPrank();

        assertEq(userInfoAfterClaimReward.pendingRewards, 0, "pendingRewards should be reset to zero after claiming");
    }

    function test_ClaimRewardEmitsRewardClaimedEvent() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_DAY);
        staking.stake(USER_STAKE_AMOUNT);

        Staking.UserInfo memory userInfo = staking.getUserInfo(user);
        uint256 pendingRewardsAmount = userInfo.pendingRewards;

        vm.expectEmit(true, false, false, true, address(staking));
        emit RewardClaimed(user, pendingRewardsAmount);

        staking.claimReward();

        vm.stopPrank();
    }

    /////////////////////////
    //// RewardPerToken ////
    ////////////////////////

    function test_RewardPerTokenIsCorrectAfterOneDay() public {
        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_DAY);

        // 1 * 0.1 / 365 converted to wei
        uint256 expectedRewardPerToken = 273972602739726;
        uint256 rewardPerTokenAmount = staking.rewardPerToken();

        assertEq(
            rewardPerTokenAmount,
            expectedRewardPerToken,
            "rewardPerToken should grow by 10% / 365 per token after 1 day"
        );
    }

    /////////////////
    //// Earned ////
    ////////////////

    function test_EarnedEqualsStoredPendingRewardsRightAfterSettlement() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_DAY);
        staking.stake(USER_STAKE_AMOUNT);

        Staking.UserInfo memory userInfo = staking.getUserInfo(user);
        uint256 userPendingRewards = userInfo.pendingRewards;

        uint256 earnedAmount = staking.earned(user);

        vm.stopPrank();

        assertEq(
            earnedAmount,
            userPendingRewards,
            "earned() should equal stored pendingRewards when no time has passed since settlement"
        );
    }

    function test_EarnedReturnsZeroWhenUserHasNoStake() public view {
        uint256 earnedAmount = staking.earned(user);

        assertEq(earnedAmount, 0, "earned() should return 0 for a user with no stake");
    }

    function test_EarnedReturnsZeroIfNoTimeHasPassed() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        uint256 earnedReturnedAmount = staking.earned(user);

        vm.stopPrank();

        assertEq(earnedReturnedAmount, 0, "earned should return 0 when no time has elapsed since stake");
    }

    function test_EarnedIsCorrectAfterOneDayHasPassed() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_DAY);

        // 1 * 0.1 / 365 converted to wei
        uint256 reward = 273972602739726;
        uint256 earnedReturnedAmount = staking.earned(user);

        vm.stopPrank();

        assertEq(earnedReturnedAmount, reward, "earned should return correct amount after 1 day has elapsed");
    }

    function test_EachStakerEarnsBasedOnOwnStake() public {
        vm.prank(user);
        staking.stake(3e18);

        vm.prank(newUser);
        staking.stake(1e18);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_DAY);

        // 3 * 0.1 / 365 converted to wei
        uint256 userExpectedReward = 821917808219178;
        // 1 * 0.1 / 365 converted to wei
        uint256 newUserExpectedReward = 273972602739726;

        assertEq(staking.earned(user), userExpectedReward, "user should earn only on their own 3 token stake");

        assertEq(staking.earned(newUser), newUserExpectedReward, "newUser should earn only on their own 1 token stake");
    }

    function test_EarnedIsCorrectAfter365DaysHavePassed() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_YEAR);

        // 1 * 0.1 * 365 / 365
        uint256 reward = 1e17;
        uint256 earnedReturnedAmount = staking.earned(user);

        vm.stopPrank();

        assertEq(earnedReturnedAmount, reward, "earned should return correct amount after 1 year has elapsed");
    }

    function test_EarnedIsCorrectForUserWhoHasStakedAmountOfZero() public {
        vm.prank(newUser);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_YEAR);

        // 1 * 0.1 * 365 / 365
        uint256 reward = 1e17;

        uint256 newUserReturnedReward = staking.earned(newUser);
        uint256 returnedReward = staking.earned(user);

        assertEq(newUserReturnedReward, reward, "newUser should earn 10% of their stake after 365 days");
        assertEq(returnedReward, 0, "earned should return 0 for a user who has staked zero and 365 days have elapsed");
    }

    function test_EarnedEarnsTenPercentApr() public {
        vm.prank(user);

        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_YEAR);

        uint256 returnedReward = staking.earned(user);
        uint256 expectedRwt = 1e17;

        assertEq(returnedReward, expectedRwt, "1 year staked should earn 10% APR");
    }

    //////////////////////////////
    //// EmergencyWithdrawal ////
    ////////////////////////////

    function test_RevertIfAmountToWithdrawIsZero() public {
        vm.prank(user);
        vm.expectRevert(Staking.Staking__InvalidStakeAmount.selector);
        staking.emergencyWithdrawal(0);
    }

    function test_RevertIfAmountToWithdrawExceedsStakedAmount() public {
        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.expectRevert(Staking.Staking__AmountToWithdrawExceedsStakedAmount.selector);
        staking.emergencyWithdrawal(USER_EMERGENCY_WITHDRAWAL_AMOUNT);
    }

    function test_EmergencyWithdrawalEmitsEvent() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        Staking.UserInfo memory userInfo = staking.getUserInfo(user);
        uint256 userStakedAmount = userInfo.stakedAmount;

        vm.expectEmit(true, false, false, true, address(staking));
        emit EmergencyWithdrawal(user, userStakedAmount);

        staking.emergencyWithdrawal(userStakedAmount);

        vm.stopPrank();
    }

    function test_EmergencyWithdrawalMarksUserAsEmergencyWithdrawn() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        // verify user is not marked as emergency withdrawn initially
        assertEq(
            staking.emergencyWithdrawn(user),
            false,
            "user should not be marked as emergency withdrawn before any emergency withdrawal"
        );

        staking.emergencyWithdrawal(USER_STAKE_AMOUNT);

        assertEq(
            staking.emergencyWithdrawn(user),
            true,
            "user should be marked as emergency withdrawn after emergency withdrawal"
        );

        vm.stopPrank();
    }

    function test_EmergencyWithdrawalRevertsForPartialAmount() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.expectRevert(Staking.Staking__EmergencyWithdrawalMustBeFullStake.selector);
        staking.emergencyWithdrawal(USER_STAKE_AMOUNT / 2);

        vm.stopPrank();
    }

    function test_EmergencyWithdrawalClearsStakeAndTotalStaked() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        staking.emergencyWithdrawal(USER_STAKE_AMOUNT);

        Staking.UserInfo memory userInfo = staking.getUserInfo(user);

        vm.stopPrank();

        assertEq(userInfo.stakedAmount, 0, "user's stakedAmount should be 0 after emergency withdrawal");
        assertEq(staking.getTotalStaked(), 0, "totalStaked should be 0 after the only staker emergency withdraws");
    }

    function test_EmergencyWithdrawalForfeitsPendingRewards() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_DAY);

        // Checkpoint accrued rewards into pendingRewards.
        staking.stake(USER_STAKE_AMOUNT);

        Staking.UserInfo memory userInfoBeforeWithdrawal = staking.getUserInfo(user);
        assertGt(
            userInfoBeforeWithdrawal.pendingRewards,
            0,
            "pendingRewards should be above 0 before withdrawal, otherwise the forfeit check proves nothing"
        );

        // The full emergency exit must forfeit those rewards.
        staking.emergencyWithdrawal(USER_STAKE_AMOUNT * 2);

        Staking.UserInfo memory userInfoAfterWithdrawal = staking.getUserInfo(user);

        vm.stopPrank();

        assertEq(userInfoAfterWithdrawal.stakedAmount, 0, "stakedAmount should be 0 after full emergency withdrawal");
        assertEq(
            userInfoAfterWithdrawal.pendingRewards,
            0,
            "pendingRewards should be forfeited (0) after emergency withdrawal"
        );
        assertEq(staking.getTotalStaked(), 0, "totalStaked should be 0 after the only staker emergency withdraws");
    }

    function test_StakeRevertsAfterEmergencyWithdrawal() public {
        vm.startPrank(user);
        staking.stake(USER_STAKE_AMOUNT);
        staking.emergencyWithdrawal(USER_STAKE_AMOUNT);

        vm.expectRevert(Staking.Staking__CannotStakeAfterEmergencyWithdraw.selector);
        staking.stake(USER_STAKE_AMOUNT);

        vm.stopPrank();
    }

    function test_EmergencyWithdrawalWorksWhenContractIsPaused() public {
        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT);

        staking.pause();

        vm.prank(user);
        staking.emergencyWithdrawal(USER_STAKE_AMOUNT);

        Staking.UserInfo memory userInfo = staking.getUserInfo(user);

        assertEq(userInfo.stakedAmount, 0, "emergency withdrawal should clear stakedAmount even while paused");
        assertEq(staking.getTotalStaked(), 0, "totalStaked should be 0 after emergency withdrawal while paused");
        assertTrue(staking.emergencyWithdrawn(user), "user should be marked as emergency withdrawn even while paused");
    }

    ////////////////////////
    //// SetRewardRate ////
    //////////////////////

    function test_SetRewardRateRevertsIfNewRateIsZero() public {
        vm.expectRevert(Staking.Staking__InvalidRewardRate.selector);
        staking.setRewardRate(0);
    }

    function test_SetRewardRateRevertsIfNewRateIsGreaterThanMaxRewardRate() public {
        vm.expectRevert(Staking.Staking__InvalidRewardRate.selector);
        staking.setRewardRate(EXCESSIVE_REWARD_RATE);
    }

    function test_AnnualRewardRateIsSetToNewRate() public {
        staking.setRewardRate(NEW_REWARD_RATE);

        uint256 annualRewardRateAfterRateChange = staking.getAnnualRewardRate();

        assertEq(
            annualRewardRateAfterRateChange,
            NEW_REWARD_RATE,
            "annualRewardRate should be updated to the new rate after setRewardRate"
        );
    }

    function test_RewardRateChangeDoesNotApplyRetroactively() public {
        vm.prank(user);
        staking.stake(USER_STAKE_AMOUNT);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_DAY);
        staking.setRewardRate(NEW_REWARD_RATE);

        vm.warp(block.timestamp + TIME_ELAPSED_ONE_DAY);

        // 2 days added together - day 1 rate 1e17 (10%) - day 2 rate 2e17 (20%)
        // day 1 = 1 * 0.1 * 1 / 365
        // day 2 = 1 * 0.2 * 1 / 365
        uint256 expectedReward = 273972602739726 + 547945205479452;

        assertEq(
            staking.earned(user),
            expectedReward,
            "old rate should apply before the change and new rate after, not retroactively"
        );
    }

    function test_SetRewardRateRevertsIfCallerIsNotOwner() public {
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, user));
        staking.setRewardRate(NEW_REWARD_RATE);
    }

    function test_SetRewardRateEmitsRewardRateUpdateEvent() public {
        vm.expectEmit(false, false, false, true, address(staking));
        emit RewardRateUpdate(ANNUAL_REWARD_RATE, NEW_REWARD_RATE);

        staking.setRewardRate(NEW_REWARD_RATE);
    }

    function test_MaxRewardRateIsPublicAndTwentyPercent() public view {
        assertEq(staking.MAX_REWARD_RATE(), 2e17, "max reward rate should equal 20%");
    }
}
