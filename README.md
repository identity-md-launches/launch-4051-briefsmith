# BriefSmith (BRIEFSMITH)

A plain, fixed-supply ERC-20 token for an IMD custom token launch on Ethereum (chain id 1).

| Property | Value |
| --- | --- |
| Solidity contract | `BriefSmithToken` (`src/BriefSmithToken.sol`) |
| `name()` | `BriefSmith` |
| `symbol()` | `BRIEFSMITH` |
| `decimals()` | 18 |
| `totalSupply()` | 1,000,000,000 × 10^18 = `1000000000000000000000000000` minor units |
| Constructor arguments | none |
| Compiler | solc 0.8.26, optimizer on (200 runs), `bytecode_hash = "none"` |

## Behaviour

- The constructor mints the whole supply **once** to `msg.sender` (the deployer, which is the launch
  factory). Nothing can mint after that.
- It's a standard OpenZeppelin v5.1.0 `ERC20`: `transfer`, `approve`, `transferFrom`. An infinite
  allowance (`type(uint256).max`) never goes down.
- There is no owner, admin, mint, burn, pause, blacklist, fee, tax or transfer hook. Every
  transfer moves exactly the amount requested, so the launch flows (factory → MerkleDistributor,
  pool seed through the Uniswap v4 PoolManager, swaps, claims) arrive in full.
- The runtime code has no DELEGATECALL, CALLCODE or SELFDESTRUCT, and makes no external calls.

## Assumptions

- "Deployer" means the account that runs the contract creation. In the IMD launch that is the
  ProjectFactory, which then pays out the supply: 10% to the swarm's MerkleDistributor, 80%
  (`poolBps` 8000) to seed the IMD-paired pool, and the remaining 10% to
  `0xff3e8d9ba776662ca6ed1420ee366afb436d2684`. The token knows nothing about these amounts.
- The brief asks for no transfer rules, so none were added.

## Deployment parameters

- No constructor arguments. Deploy the creation bytecode of `BriefSmithToken` as built.
- Pool settings (pair IMD `0xd34a99bc0f67ae1bbd63c660e6d0b0dd03e263b7`, fee 12500, tick spacing 60)
  and economics are set by the launch's manifest step, not by this repository. This repository
  has no `launch.json` on purpose.
- `script/Deploy.s.sol` is only for local review. Its `deploy()` function is tested directly.

## After launch

Nothing needs to be configured. There are no owner-settable values and no operational roles.

## Operational responsibilities

- Nobody holds an admin key over the token, so it needs no key management, and it can't be
  upgraded or changed after deployment.
- Holders look after their own keys and allowances. Approving a spender for an unlimited amount
  lets that spender move the holder's whole balance.
- Passing tests is not a security audit. The token is a minimal OpenZeppelin ERC-20. Still, an
  independent review step should come before release. Slither was not run here.

## Development

```
forge build
forge test
forge fmt --check
```

Dependencies are vendored as plain files under `lib/`: forge-std v1.9.7 and
OpenZeppelin Contracts v5.1.0 (only `contracts/`), each with its license.
