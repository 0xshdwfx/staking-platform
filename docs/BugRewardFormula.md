# Post-mortem: reward formula overpaid by ~86,400×

**Severity:** High
**Status:** Fixed in `287e7d1`

## Summary

`calculateReward` divided elapsed time by `365` instead of `365 days`.
Because `block.timestamp` is measured in seconds, rewards were paid at
roughly 86,400× the advertised 10% APR.

## Impact

Staking 1 STK for one year minted **8,640 RWT** instead of **0.1 RWT**.
On a live deployment this would let any staker mint reward tokens far
beyond the intended rate, diluting RWT and draining any capped reward pool.

## Root cause

The formula mixed units: elapsed time in seconds, divided by a year
expressed in days. Solidity's time suffixes (`days`, `hours`) exist to
prevent exactly this.

## Why the tests missed it

The unit tests computed the expected reward using the same formula as
the contract. When a test mirrors the implementation, it inherits its
bugs, so the tests passed while the maths was wrong.

## How it was found and proven

Found during code review. Proven with a test that stakes 1 STK, warps
365 days, and asserts the hand-calculated value from the README
(0.1 RWT). It failed with `0.1e18 != 8640e18` (commit `673afdc`).

## Fix

Changed the divisor to `365 days`, renamed `dailyRewardRate` to reflect
that it is an annual rate, and corrected NatSpec from APY to APR.

## Lessons

- Assert against independently calculated values, never the contract's own formula.
- Be explicit about units in any time-based maths.
- Misleading names (`dailyRewardRate`) hide bugs.
