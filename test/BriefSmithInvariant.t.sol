// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {CommonBase} from "forge-std/Base.sol";
import {StdUtils} from "forge-std/StdUtils.sol";
import {Test} from "forge-std/Test.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {BriefSmithToken} from "../src/BriefSmithToken.sol";

uint256 constant SUPPLY = 1_000_000_000e18;

/// @dev Only these four accounts can send or receive. The model starts at the
/// specified mint and uses requested amounts, independent of the token's getters.
contract BriefSmithHandler is CommonBase, StdUtils {
    BriefSmithToken private immutable token;
    address[4] private actors;
    mapping(address => uint256) public expectedBalance;
    mapping(address => mapping(address => uint256)) public expectedAllowance;
    bool public unexpectedResult;

    constructor(BriefSmithToken token_, address[4] memory actors_) {
        token = token_;
        actors = actors_;
        expectedBalance[actors_[0]] = SUPPLY;
    }

    function transfer(uint8 fromId, uint8 toId, uint256 amount) external {
        address from = _actor(fromId);
        address to = _actor(toId);
        amount = _bound(amount, 0, expectedBalance[from]);
        _execute(from, abi.encodeCall(token.transfer, (to, amount)));
        _move(from, to, amount);
    }

    function approve(uint8 ownerId, uint8 spenderId, uint256 amount) external {
        _approve(_actor(ownerId), _actor(spenderId), _bound(amount, 0, SUPPLY));
    }

    function toggleUnlimitedApproval(uint8 ownerId, uint8 spenderId, bool enabled) external {
        _approve(_actor(ownerId), _actor(spenderId), enabled ? type(uint256).max : 0);
    }

    function transferFrom(uint8 ownerId, uint8 spenderId, uint8 toId, uint256 amount) external {
        address owner = _actor(ownerId);
        address spender = _actor(spenderId);
        address to = _actor(toId);
        amount = _bound(amount, 0, _spendable(owner, spender));
        _execute(spender, abi.encodeCall(token.transferFrom, (owner, to, amount)));
        _move(owner, to, amount);
        if (expectedAllowance[owner][spender] != type(uint256).max) {
            expectedAllowance[owner][spender] -= amount;
        }
    }

    function exceedSpendableAmount(uint8 ownerId, uint8 spenderId, uint8 toId) external {
        address owner = _actor(ownerId);
        address spender = _actor(spenderId);
        uint256 amount = _spendable(owner, spender) + 1;
        vm.prank(spender);
        (bool ok, bytes memory reason) =
            address(token).call(abi.encodeCall(token.transferFrom, (owner, _actor(toId), amount)));

        // Either check can fail when the two limits coincide. A panic or an
        // unrelated revert must never count as a successful rejection.
        bool overAllowance = amount > expectedAllowance[owner][spender]
            && bytes4(reason) == IERC20Errors.ERC20InsufficientAllowance.selector;
        bool overBalance =
            amount > expectedBalance[owner] && bytes4(reason) == IERC20Errors.ERC20InsufficientBalance.selector;
        if (ok || !(overAllowance || overBalance)) unexpectedResult = true;
    }

    function _actor(uint8 id) private view returns (address) {
        return actors[id % actors.length];
    }

    function _spendable(address owner, address spender) private view returns (uint256) {
        uint256 limit = expectedAllowance[owner][spender];
        uint256 balance = expectedBalance[owner];
        return limit < balance ? limit : balance;
    }

    function _approve(address owner, address spender, uint256 amount) private {
        _execute(owner, abi.encodeCall(token.approve, (spender, amount)));
        expectedAllowance[owner][spender] = amount;
    }

    function _move(address from, address to, uint256 amount) private {
        expectedBalance[from] -= amount;
        expectedBalance[to] += amount;
    }

    // Forge can discard reverting handler calls. Keep unexpected reverts and
    // false or malformed ERC-20 responses visible to the invariant instead.
    function _execute(address caller, bytes memory data) private {
        vm.prank(caller);
        (bool ok, bytes memory result) = address(token).call(data);
        if (!ok || keccak256(result) != keccak256(abi.encode(true))) unexpectedResult = true;
    }
}

/// forge-config: default.invariant.runs = 256
/// forge-config: default.invariant.depth = 64
contract BriefSmithInvariantTest is Test {
    BriefSmithToken private token;
    BriefSmithHandler private handler;
    address[4] private actors;

    function setUp() public {
        token = new BriefSmithToken();
        actors = [address(this), address(0xD157), address(0xB001), address(0x401D)];
        handler = new BriefSmithHandler(token, actors);

        // Distribute to the distributor, pool and holder, then enable both
        // finite and unlimited spending before the first random action.
        handler.transfer(0, 1, SUPPLY / 10);
        handler.transfer(0, 2, SUPPLY * 8 / 10);
        handler.transfer(0, 3, SUPPLY / 10);
        handler.approve(3, 2, SUPPLY / 20);
        handler.toggleUnlimitedApproval(2, 3, true);
        targetContract(address(handler));
    }

    function invariant_fixedSupplyAndExactBalances() public view {
        assertFalse(handler.unexpectedResult(), "unexpected ERC-20 call outcome");
        assertEq(token.totalSupply(), SUPPLY);
        assertEq(token.balanceOf(address(0)), 0);
        uint256 sum;
        for (uint256 i; i < actors.length; ++i) {
            address actor = actors[i];
            uint256 balance = token.balanceOf(actor);
            assertEq(balance, handler.expectedBalance(actor), "incorrect holder balance");
            sum += balance;
        }
        assertEq(sum, SUPPLY, "supply outside the tracked accounts");
    }

    function invariant_eachAllowanceMatchesItsOwnApprovalAndSpending() public view {
        assertFalse(handler.unexpectedResult(), "unexpected ERC-20 call outcome");
        for (uint256 i; i < actors.length; ++i) {
            for (uint256 j; j < actors.length; ++j) {
                address owner = actors[i];
                address spender = actors[j];
                assertEq(token.allowance(owner, spender), handler.expectedAllowance(owner, spender));
            }
        }
    }

    /// @dev Every holder must still be able to move its last unit after the sequence.
    function afterInvariant() public {
        for (uint256 i; i < actors.length; ++i) {
            uint256 balance = token.balanceOf(actors[i]);
            vm.prank(actors[i]);
            assertTrue(token.transfer(address(handler), balance));
            assertEq(token.balanceOf(actors[i]), 0);
        }
        assertEq(token.balanceOf(address(handler)), SUPPLY);
        assertEq(token.totalSupply(), SUPPLY);
    }
}
