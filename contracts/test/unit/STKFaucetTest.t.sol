// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {STKFaucet} from "../../src/STKFaucet.sol";
import {StakingToken} from "../../src/StakingToken.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

contract STKFaucetTest is Test {
    STKFaucet public faucet;
    StakingToken public stakingToken;

    address public owner = makeAddr("owner");
    address public user = makeAddr("user");
    address public secondUser = makeAddr("secondUser");

    uint256 public constant CLAIM_AMOUNT = 10e18;
    uint256 public constant FUNDING_AMOUNT = 100e18;

    event TokensClaimed(address indexed user, uint256 amount);
    event FaucetFunded(address indexed funder, uint256 amount);

    function setUp() public {
        vm.prank(owner);
        stakingToken = new StakingToken();

        vm.prank(owner);
        faucet = new STKFaucet(address(stakingToken), CLAIM_AMOUNT);

        vm.prank(owner);
        bool fundingTransferSucceeded = stakingToken.transfer(address(faucet), FUNDING_AMOUNT);
        assertTrue(fundingTransferSucceeded, "funding transfer to the faucet should succeed in setUp");
    }

    function test_ClaimTransfersFixedAmountOnce() public {
        vm.expectEmit(true, false, false, true, address(faucet));
        emit TokensClaimed(user, CLAIM_AMOUNT);

        vm.prank(user);
        faucet.claim();

        assertEq(stakingToken.balanceOf(user), CLAIM_AMOUNT, "user should receive exactly CLAIM_AMOUNT from the faucet");
        assertTrue(faucet.hasClaimed(user), "faucet should record that the user has claimed");
    }

    function test_ClaimRevertsIfUserAlreadyClaimed() public {
        vm.startPrank(user);
        faucet.claim();

        vm.expectRevert(STKFaucet.STKFaucet__AlreadyClaimed.selector);
        faucet.claim();
        vm.stopPrank();
    }

    function test_ClaimRevertsWhenFaucetBalanceIsInsufficient() public {
        vm.prank(owner);
        STKFaucet insufficientFaucet = new STKFaucet(address(stakingToken), CLAIM_AMOUNT);

        vm.prank(owner);
        bool insufficientTransferSucceeded = stakingToken.transfer(address(insufficientFaucet), CLAIM_AMOUNT - 1);
        assertTrue(insufficientTransferSucceeded, "funding transfer to the underfunded faucet should succeed");

        vm.prank(user);
        vm.expectRevert(STKFaucet.STKFaucet__InsufficientFaucetBalance.selector);
        insufficientFaucet.claim();
    }

    function test_OwnerCanFundFaucet() public {
        vm.prank(owner);
        stakingToken.approve(address(faucet), FUNDING_AMOUNT);

        vm.expectEmit(true, false, false, true, address(faucet));
        emit FaucetFunded(owner, FUNDING_AMOUNT);

        vm.prank(owner);
        faucet.fund(FUNDING_AMOUNT);

        assertEq(
            stakingToken.balanceOf(address(faucet)),
            FUNDING_AMOUNT * 2,
            "faucet balance should be the setUp funding plus the new FUNDING_AMOUNT"
        );
    }

    function test_FundRevertsIfAmountIsZero() public {
        vm.prank(owner);
        vm.expectRevert(STKFaucet.STKFaucet__InvalidClaimAmount.selector);
        faucet.fund(0);
    }

    function test_NonOwnerCannotFundFaucet() public {
        vm.prank(user);
        stakingToken.approve(address(faucet), CLAIM_AMOUNT);

        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, user));
        faucet.fund(CLAIM_AMOUNT);
    }

    function test_ConstructorRejectsZeroTokenAddress() public {
        vm.expectRevert(STKFaucet.STKFaucet__InvalidTokenAddress.selector);
        new STKFaucet(address(0), CLAIM_AMOUNT);
    }

    function test_ConstructorRejectsZeroClaimAmount() public {
        vm.expectRevert(STKFaucet.STKFaucet__InvalidClaimAmount.selector);
        new STKFaucet(address(stakingToken), 0);
    }

    function test_DifferentUsersCanClaimOnce() public {
        vm.prank(user);
        faucet.claim();

        vm.prank(secondUser);
        faucet.claim();

        assertEq(stakingToken.balanceOf(user), CLAIM_AMOUNT, "first user should receive exactly CLAIM_AMOUNT");
        assertEq(
            stakingToken.balanceOf(secondUser),
            CLAIM_AMOUNT,
            "second user should also receive CLAIM_AMOUNT, independent of the first user's claim"
        );
    }
}
