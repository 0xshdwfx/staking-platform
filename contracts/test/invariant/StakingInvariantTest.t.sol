// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import {Staking} from "../../src/Staking.sol";
import {StakingToken} from "../../src/StakingToken.sol";
import {RewardToken} from "../../src/RewardToken.sol";
import {StakingHandler} from "./handlers/StakingHandler.t.sol";

contract StakingInvariantTest is Test {
    StakingToken internal stakingToken;
    RewardToken internal rewardToken;
    Staking internal staking;
    StakingHandler internal handler;

    address[] internal users;

    uint256 internal constant INITIAL_USER_BALANCE = 100 ether;

    function setUp() public {
        stakingToken = new StakingToken();
        rewardToken = new RewardToken();
        staking = new Staking(address(stakingToken), address(rewardToken));

        users.push(makeAddr("user1"));
        users.push(makeAddr("user2"));
        users.push(makeAddr("user3"));

        for (uint256 i = 0; i < users.length; i++) {
            bool success = stakingToken.transfer(users[i], INITIAL_USER_BALANCE);
            assertTrue(success, "funding transfer to user should succeed in setUp");

            vm.prank(users[i]);
            stakingToken.approve(address(staking), type(uint256).max);
        }

        rewardToken.transferOwnership(address(staking));

        handler = new StakingHandler(staking, stakingToken, users);

        targetContract(address(handler));
    }

    function invariant_stakingContractIsSolvent() public view {
        uint256 stakingTokenBalance = stakingToken.balanceOf(address(staking));
        uint256 recordedTotalStaked = staking.totalStaked();

        assertGe(stakingTokenBalance, recordedTotalStaked, "staking contract balance is below recorded total staked");
    }

    function invariant_emergencyWithdrawnUserHasNoStake() public view {
        for (uint256 i = 0; i < users.length; i++) {
            if (staking.emergencyWithdrawn(users[i])) {
                Staking.UserInfo memory userInfo = staking.getUserInfo(users[i]);

                assertEq(userInfo.stakedAmount, 0, "emergency-withdrawn user still has a recorded stake");
            }
        }
    }

    function invariant_emergencyWithdrawnUserCannotStake() public {
        for (uint256 i = 0; i < users.length; i++) {
            if (staking.emergencyWithdrawn(users[i])) {
                vm.prank(users[i]);
                vm.expectRevert(Staking.Staking__CannotStakeAfterEmergencyWithdraw.selector);

                staking.stake(1 ether);
            }
        }
    }

    function invariant_sumOfUserStakesEqualsTotalStaked() public view {
        uint256 total = 0;

        for (uint256 i = 0; i < users.length; i++) {
            Staking.UserInfo memory userInfo = staking.getUserInfo(users[i]);

            total += userInfo.stakedAmount;
        }
        assertEq(total, staking.totalStaked(), "sum of all users' staked amounts should equal totalStaked");
    }
}
