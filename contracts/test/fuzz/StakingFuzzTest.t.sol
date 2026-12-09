// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {Staking} from "../../src/Staking.sol";
import {RewardToken} from "../../src/RewardToken.sol";
import {StakingToken} from "../../src/StakingToken.sol";

contract StakingFuzzTest is Test {
    StakingToken internal stakingToken;
    RewardToken internal rewardToken;
    Staking internal staking;

    address internal user = makeAddr("user");
    uint256 internal constant INITIAL_USER_BALANCE = 100 ether;

    function setUp() public {
        stakingToken = new StakingToken();
        rewardToken = new RewardToken();
        staking = new Staking(address(stakingToken), address(rewardToken));

        bool success = stakingToken.transfer(user, INITIAL_USER_BALANCE);
        assertTrue(success, "funding transfer to user should succeed in setUp");

        vm.prank(user);
        stakingToken.approve(address(staking), type(uint256).max);

        rewardToken.transferOwnership(address(staking));
    }

    function testFuzz_StakeRecordsExactAmount(uint256 amount) public {
        amount = bound(amount, 1, INITIAL_USER_BALANCE);

        vm.prank(user);
        staking.stake(amount);

        Staking.UserInfo memory userInfoAfterStake = staking.getUserInfo(user);

        assertEq(userInfoAfterStake.stakedAmount, amount, "stakedAmount should equal the fuzzed stake amount");
    }

    function testFuzz_UnstakeLeavesExactRemainder(uint256 stakeAmount, uint256 unstakeAmount) public {
        stakeAmount = bound(stakeAmount, 1, INITIAL_USER_BALANCE);
        unstakeAmount = bound(unstakeAmount, 1, stakeAmount);

        vm.startPrank(user);
        staking.stake(stakeAmount);

        staking.unstake(unstakeAmount);
        vm.stopPrank();

        Staking.UserInfo memory userInfoAfterUnstake = staking.getUserInfo(user);

        assertEq(
            userInfoAfterUnstake.stakedAmount,
            stakeAmount - unstakeAmount,
            "stakedAmount should equal the difference between user's stake and unstake amounts"
        );
    }

    function testFuzz_UnstakeMoreThanStakedReverts(uint256 stakeAmount, uint256 unstakeAmount) public {
        stakeAmount = bound(stakeAmount, 1, INITIAL_USER_BALANCE);
        unstakeAmount = bound(unstakeAmount, stakeAmount + 1, type(uint256).max);

        vm.startPrank(user);
        staking.stake(stakeAmount);

        vm.expectRevert(Staking.Staking__AmountToUnstakeExceedsStakedAmount.selector);
        staking.unstake(unstakeAmount);
        vm.stopPrank();
    }

    function testFuzz_EarnedMatchesStakeAndTime(uint256 stakeAmount, uint256 timeElapsed) public {
        stakeAmount = bound(stakeAmount, 1 ether, INITIAL_USER_BALANCE);
        timeElapsed = bound(timeElapsed, 1 seconds, 5 * 365 days);

        vm.prank(user);
        staking.stake(stakeAmount);

        // 10% APR over timeElapsed (in seconds)
        uint256 expectedAmount = (stakeAmount * 10 * timeElapsed) / (100 * 365 days);

        vm.warp(block.timestamp + timeElapsed);

        uint256 returnedReward = staking.earned(user);

        assertApproxEqRel(
            returnedReward, expectedAmount, 1e12, "earned should match 10% APR for the fuzzed stake and time"
        );
    }

    function testFuzz_ClaimRewardPaysExactlyEarned(uint256 stakeAmount, uint256 timeElapsed) public {
        stakeAmount = bound(stakeAmount, 1 ether, INITIAL_USER_BALANCE);
        timeElapsed = bound(timeElapsed, 1 seconds, 5 * 365 days);

        vm.prank(user);
        staking.stake(stakeAmount);

        vm.warp(block.timestamp + timeElapsed);

        uint256 earnedBeforeClaim = staking.earned(user);

        vm.prank(user);
        staking.claimReward();

        uint256 rewardTokenBalance = rewardToken.balanceOf(user);

        assertEq(
            rewardTokenBalance, earnedBeforeClaim, "user's earned reward should be equal to their reward token balance"
        );

        assertEq(staking.earned(user), 0, "user's earned amount should reset back to 0 after claiming");
    }
}
