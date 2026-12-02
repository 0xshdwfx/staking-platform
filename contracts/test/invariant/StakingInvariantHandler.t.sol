// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {Staking} from "../../src/Staking.sol";
import {StakingToken} from "../../src/StakingToken.sol";

contract StakingInvariantHandler is Test {
    Staking internal immutable STAKING;
    StakingToken internal immutable STAKING_TOKEN;
    address internal immutable USER;

    constructor(Staking _staking, StakingToken _stakingToken, address _user) {
        STAKING = _staking;
        STAKING_TOKEN = _stakingToken;
        USER = _user;
    }

    function stake(uint256 amount) external {
        if (STAKING.emergencyWithdrawn(USER)) {
            return;
        }

        uint256 userBalance = STAKING_TOKEN.balanceOf(USER);

        if (userBalance == 0) {
            return;
        }

        amount = bound(amount, 1, userBalance);

        vm.prank(USER);
        STAKING.stake(amount);
    }

    function unstake(uint256 amount) external {
        Staking.UserInfo memory userInfo = STAKING.getUserInfo(USER);

        if (userInfo.stakedAmount == 0) {
            return;
        }

        amount = bound(amount, 1, userInfo.stakedAmount);

        vm.prank(USER);
        STAKING.unstake(amount);
    }

    function emergencyWithdraw() external {
        if (STAKING.emergencyWithdrawn(USER)) {
            return;
        }

        Staking.UserInfo memory userInfo = STAKING.getUserInfo(USER);

        if (userInfo.stakedAmount == 0) {
            return;
        }

        vm.prank(USER);
        STAKING.emergencyWithdrawal(userInfo.stakedAmount);
    }
}
