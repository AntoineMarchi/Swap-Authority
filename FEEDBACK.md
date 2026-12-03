# Feedback on building with Uniswap v4

Written while building [Swap Authority](README.md), a v4 hook that checks a signed form and collects changing taxes on every swap. We add to this file as we go.

## What worked well

- **Return deltas.** A tax that is always paid in the same currency, whatever the direction and exactness of the swap, took two small branches: `beforeSwap` when that currency is specified, `afterSwap` when it is not.
- **`hookData`.** Passing a signed struct to the hook let us identify the trader without trusting any router.
- **The test routers.** `PoolSwapTest` and `PoolModifyLiquidityTest` let us open pools and test against a third-party router within the first hour. Having them deployed on testnets is a real help.

## What slowed us down

1. **Who is swapping?** `beforeSwap` receives the router as `sender`. Every hook with per-user logic has to solve this. We sign an EIP-712 message bound to the router, the pool, the direction and the amount. A recommended standard for a signed swapper identity in `hookData` would save each team from designing its own, and from its own replay bugs.

2. **Hook reverts are hard to surface.** Our hook reverts with a readable error, and the PoolManager wraps it in `WrappedError(address,bytes4,bytes,bytes)`. The wrapper is useful, but a router or a frontend has to unwrap it by hand to show the reason. A small decoding library, in Solidity and in the SDK, would help.

3. **`BaseHook` and `HookMiner` have moved.** Many tutorials import `BaseHook` from `v4-periphery`. It is not in the version we installed, and `HookMiner` now sits under `test/shared`. We wrote the callbacks directly and import the miner from the test folder. A line in the v4-periphery README about where they went would help.

4. **`pragma solidity 0.8.26` on PoolManager.** Deploying it in local tests pins the whole project to 0.8.26, which excludes `transient` state variables (0.8.28). We removed ours.

5. **Partial fills and `beforeSwap` fees.** A fee taken in `beforeSwap` on the specified amount is too high if the swap then stops at its price limit. We revert in that case. This trap deserves a warning next to the `beforeSwapReturnDelta` documentation.

6. **Prices from a frontend.** With viem alone, reading a pool's price and liquidity means calling `extsload` with a computed slot, or knowing that `StateView` exists. Our local chain has no `StateView`, so we did the first.

7. **Universal Router and v4-periphery can disagree.** `ExactInputSingleParams` in the v4-periphery we installed has a `minHopPriceX36` field. The Universal Router deployed on Unichain Sepolia expects the struct without it, so we had to declare the older struct ourselves. Listing, next to each deployed address, the v4-periphery commit it was built from would settle the question.
