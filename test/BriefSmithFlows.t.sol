// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Vm} from "forge-std/Vm.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {BriefSmithToken} from "../src/BriefSmithToken.sol";
import {WalletGas} from "./WalletGas.sol";

/// forge-config: default.fuzz.runs = 1000
contract BriefSmithFlowsTest is WalletGas {
    uint256 private constant SUPPLY = 1_000_000_000e18;
    address private constant HOLDER = address(0x401D);
    address private constant SPENDER = address(0x5EED);
    address private constant RECIPIENT = address(0xCA11);
    BriefSmithToken private token;

    function setUp() public {
        token = new BriefSmithToken();
    }

    function test_walletGasPreservesTransferAndApprovalResultsAndEvents() public {
        assertSameAtWalletGas(address(this), address(token), abi.encodeCall(token.transfer, (HOLDER, SUPPLY)));
        assertSameAtWalletGas(address(this), address(token), abi.encodeCall(token.approve, (SPENDER, SUPPLY)));

        // The helper restores the previous state, so grant the actual allowance before spending.
        assertTrue(token.approve(SPENDER, SUPPLY));
        assertSameAtWalletGas(
            SPENDER, address(token), abi.encodeCall(token.transferFrom, (address(this), HOLDER, SUPPLY))
        );
    }

    function test_create2EmitsExactlyOneMintToTheCreatingContract() public {
        vm.recordLogs();
        BriefSmithToken launched = new BriefSmithToken{salt: keccak256("BriefSmith")}();
        Vm.Log[] memory logs = vm.getRecordedLogs();

        assertEq(logs.length, 1);
        assertEq(logs[0].emitter, address(launched));
        assertEq(logs[0].topics.length, 3);
        assertEq(logs[0].topics[0], IERC20.Transfer.selector);
        assertEq(logs[0].topics[1], bytes32(0));
        assertEq(logs[0].topics[2], bytes32(uint256(uint160(address(this)))));
        assertEq(logs[0].data, abi.encode(SUPPLY));
        assertEq(launched.totalSupply(), SUPPLY);
        assertEq(launched.balanceOf(address(this)), SUPPLY);
        assertEq(launched.balanceOf(address(launched)), 0);
    }

    function test_zeroTransfersFromEmptyAccountEmitAndMoveNothing() public {
        vm.expectEmit(address(token));
        emit IERC20.Transfer(HOLDER, RECIPIENT, 0);
        vm.prank(HOLDER);
        assertTrue(token.transfer(RECIPIENT, 0));

        vm.expectEmit(address(token));
        emit IERC20.Transfer(HOLDER, RECIPIENT, 0);
        vm.prank(SPENDER);
        assertTrue(token.transferFrom(HOLDER, RECIPIENT, 0));
        assertEq(token.allowance(HOLDER, SPENDER), 0);
        assertEq(token.balanceOf(HOLDER), 0);
        assertEq(token.balanceOf(RECIPIENT), 0);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_selfTransferChecksFundsAndDelegatedSelfTransferUsesAllowance() public {
        vm.expectEmit(address(token));
        emit IERC20.Transfer(address(this), address(this), SUPPLY);
        assertTrue(token.transfer(address(this), SUPPLY));
        assertEq(token.balanceOf(address(this)), SUPPLY);

        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, address(this), SUPPLY, SUPPLY + 1)
        );
        token.transfer(address(this), SUPPLY + 1);

        assertTrue(token.approve(SPENDER, SUPPLY));
        vm.prank(SPENDER);
        assertTrue(token.transferFrom(address(this), address(this), SUPPLY));
        assertEq(token.allowance(address(this), SPENDER), 0);
        assertEq(token.balanceOf(address(this)), SUPPLY);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_deployerCannotUseAnotherSpendersApproval() public {
        assertTrue(token.transfer(HOLDER, SUPPLY));
        vm.prank(HOLDER);
        assertTrue(token.approve(SPENDER, SUPPLY));

        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, address(this), 0, 1));
        token.transferFrom(HOLDER, address(this), 1);
        assertEq(token.balanceOf(HOLDER), SUPPLY);
        assertEq(token.allowance(HOLDER, SPENDER), SUPPLY);

        vm.prank(SPENDER);
        assertTrue(token.transferFrom(HOLDER, RECIPIENT, SUPPLY));
        assertEq(token.balanceOf(HOLDER), 0);
        assertEq(token.balanceOf(RECIPIENT), SUPPLY);
        assertEq(token.allowance(HOLDER, SPENDER), 0);
    }

    function test_zeroReceiverRevertsWithoutSpendingApproval() public {
        assertTrue(token.approve(SPENDER, 1));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0)));
        vm.prank(SPENDER);
        token.transferFrom(address(this), address(0), 1);
        assertEq(token.allowance(address(this), SPENDER), 1);
        assertEq(token.balanceOf(address(this)), SUPPLY);
        assertEq(token.balanceOf(address(0)), 0);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_onlyMaxAllowanceIsInfiniteAndItCanBeRevoked() public {
        uint256 max = type(uint256).max;
        assertTrue(token.approve(SPENDER, max - 1));
        vm.prank(SPENDER);
        assertTrue(token.transferFrom(address(this), RECIPIENT, 1));
        assertEq(token.allowance(address(this), SPENDER), max - 2);

        assertTrue(token.approve(SPENDER, max));
        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, address(this), SUPPLY - 1, max)
        );
        vm.prank(SPENDER);
        token.transferFrom(address(this), RECIPIENT, max);
        vm.prank(SPENDER);
        assertTrue(token.transferFrom(address(this), RECIPIENT, 1));
        assertEq(token.allowance(address(this), SPENDER), max);

        vm.expectEmit(address(token));
        emit IERC20.Approval(address(this), SPENDER, 0);
        assertTrue(token.approve(SPENDER, 0));
        assertEq(token.allowance(address(this), SPENDER), 0);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, SPENDER, 0, 1));
        vm.prank(SPENDER);
        token.transferFrom(address(this), RECIPIENT, 1);
        assertEq(token.balanceOf(RECIPIENT), 2);
        assertEq(token.balanceOf(address(this)), SUPPLY - 2);
    }

    function testFuzz_insufficientBalancePreservesApprovalForRetry(uint256 funded) public {
        funded = bound(funded, 0, SUPPLY - 1);
        uint256 requested = funded + 1;
        assertTrue(token.transfer(HOLDER, funded));
        vm.prank(HOLDER);
        assertTrue(token.approve(SPENDER, requested));

        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, HOLDER, funded, requested)
        );
        vm.prank(SPENDER);
        token.transferFrom(HOLDER, RECIPIENT, requested);
        assertEq(token.allowance(HOLDER, SPENDER), requested);
        assertEq(token.balanceOf(HOLDER), funded);
        assertEq(token.balanceOf(RECIPIENT), 0);

        assertTrue(token.transfer(HOLDER, 1));
        vm.prank(SPENDER);
        assertTrue(token.transferFrom(HOLDER, RECIPIENT, requested));
        assertEq(token.allowance(HOLDER, SPENDER), 0);
        assertEq(token.balanceOf(HOLDER), 0);
        assertEq(token.balanceOf(RECIPIENT), requested);
    }

    function testFuzz_splitSpendingAndReturnPreserveEveryUnit(uint256 limit, uint256 first) public {
        // Leave one unit beyond the approval so only the allowance can block the excess spend.
        limit = bound(limit, 1, SUPPLY - 1);
        first = bound(first, 0, limit);
        uint256 remaining = limit - first;
        assertTrue(token.approve(SPENDER, SUPPLY));
        assertTrue(token.approve(SPENDER, limit));
        assertEq(token.allowance(address(this), SPENDER), limit);
        vm.expectEmit(address(token));
        emit IERC20.Transfer(address(this), RECIPIENT, first);
        vm.prank(SPENDER);
        assertTrue(token.transferFrom(address(this), RECIPIENT, first));

        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, SPENDER, remaining, remaining + 1)
        );
        vm.prank(SPENDER);
        token.transferFrom(address(this), RECIPIENT, remaining + 1);
        assertEq(token.balanceOf(RECIPIENT), first);
        assertEq(token.allowance(address(this), SPENDER), remaining);

        vm.prank(SPENDER);
        assertTrue(token.transferFrom(address(this), RECIPIENT, remaining));
        assertEq(token.allowance(address(this), SPENDER), 0);
        assertEq(token.balanceOf(RECIPIENT), limit);
        assertEq(token.balanceOf(address(this)), SUPPLY - limit);
        vm.prank(RECIPIENT);
        assertTrue(token.transfer(address(this), limit));
        assertEq(token.balanceOf(RECIPIENT), 0);
        assertEq(token.balanceOf(address(this)), SUPPLY);
        assertEq(token.totalSupply(), SUPPLY);
    }
}
