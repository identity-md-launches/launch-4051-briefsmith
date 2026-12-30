// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script} from "forge-std/Script.sol";
import {BriefSmithToken} from "../src/BriefSmithToken.sol";

/// @notice Reference deployment for local review only. The production launch is performed by IMD's
/// factory from the attested bytecode; this script takes no configuration and reads no environment.
contract Deploy is Script {
    function deploy() public returns (BriefSmithToken token) {
        token = new BriefSmithToken();
    }

    function run() external returns (BriefSmithToken token) {
        vm.startBroadcast();
        token = deploy();
        vm.stopBroadcast();
    }
}
