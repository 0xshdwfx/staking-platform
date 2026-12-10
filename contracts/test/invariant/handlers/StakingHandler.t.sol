// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {Staking} from "../../../src/Staking.sol";
import {StakingToken} from "../../../src/StakingToken.sol";

contract StakingHandler is Test {
    Staking internal immutable STAKING;
    StakingToken internal immutable STAKING_TOKEN;

    address[] internal users;

    constructor(Staking _staking, StakingToken _stakingToken, address[] memory _users) {
        STAKING = _staking;
        STAKING_TOKEN = _stakingToken;
        users = _users;
    }

    function stake(uint256 amount, uint256 actorSeed) external {
        address user = users[actorSeed % users.length];

        if (STAKING.emergencyWithdrawn(user)) {
            return;
        }

        uint256 userBalance = STAKING_TOKEN.balanceOf(user);

        if (userBalance == 0) {
            return;
        }

        amount = bound(amount, 1, userBalance);

        vm.prank(user);
        STAKING.stake(amount);
    }

    function unstake(uint256 amount, uint256 actorSeed) external {
        address user = users[actorSeed % users.length];

        Staking.UserInfo memory userInfo = STAKING.getUserInfo(user);

        if (userInfo.stakedAmount == 0) {
            return;
        }

        amount = bound(amount, 1, userInfo.stakedAmount);

        vm.prank(user);
        STAKING.unstake(amount);
    }

    function emergencyWithdraw(uint256 actorSeed) external {
        address user = users[actorSeed % users.length];

        if (STAKING.emergencyWithdrawn(user)) {
            return;
        }

        Staking.UserInfo memory userInfo = STAKING.getUserInfo(user);

        if (userInfo.stakedAmount == 0) {
            return;
        }

        vm.prank(user);
        STAKING.emergencyWithdrawal(userInfo.stakedAmount);
    }

    function warpTime(uint256 time) external {
        time = bound(time, 1 seconds, 30 days);

        vm.warp(block.timestamp + time);
    }

    function claimReward(uint256 actorSeed) external {
        address user = users[actorSeed % users.length];

        if (STAKING.earned(user) == 0) {
            return;
        }

        vm.prank(user);
        STAKING.claimReward();
    }
}
