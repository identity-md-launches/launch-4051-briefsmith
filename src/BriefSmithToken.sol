// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @title BriefSmith (BRIEFSMITH)
/// @notice Fixed-supply ERC-20. The whole supply of 1,000,000,000 tokens (18 decimals) is minted once,
/// in the constructor, to the deployer (`msg.sender`, the launch factory). There is no owner, no mint,
/// no burn, no pause, no blacklist and no fee: transfers move exactly the amount requested.
contract BriefSmithToken is ERC20 {
    /// @notice Total supply in minor units: 1,000,000,000 * 10**18.
    uint256 public constant TOTAL_SUPPLY = 1_000_000_000 * 10 ** 18;

    constructor() ERC20("BriefSmith", "BRIEFSMITH") {
        _mint(msg.sender, TOTAL_SUPPLY);
    }
}
