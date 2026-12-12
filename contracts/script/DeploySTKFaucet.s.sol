// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script} from "forge-std/Script.sol";
import {STKFaucet} from "../src/STKFaucet.sol";
import {console} from "forge-std/console.sol";

contract DeploySTKFaucetScript is Script {
    address public constant STAKING_TOKEN = 0x98C07d1BAfeAEf7e7D98B02501BC39aB4C91813E;

    uint256 public constant CLAIM_AMOUNT = 10e18;

    function run() external returns (STKFaucet faucet) {
        vm.startBroadcast();

        faucet = new STKFaucet(STAKING_TOKEN, CLAIM_AMOUNT);

        vm.stopBroadcast();

        console.log("STKFaucet deployed at:", address(faucet));
        console.log("StakingToken configured as:", STAKING_TOKEN);
        console.log("Claim amount:", CLAIM_AMOUNT);
    }
}
