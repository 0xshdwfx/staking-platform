<!--
  HOW TO REUSE THIS TEMPLATE
  - Copy this file to `audits/self-audit.md` in your next project.
  - Lines inside these comment blocks are notes for you. They do not show on GitHub.
    Delete them or keep them, your choice.
  - Fill sections top to bottom. Write findings LAST, then come back and fill the summary tables.
-->

# Staking Platform: Self-Audit Report

<!-- One line: what was reviewed, by whom, and that it is a SELF-audit (not an independent one). Be honest about this. -->

|                     |                                                                                                                              |
| ------------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| **Project**         | staking-platform                                                                                                             |
| **Repository**      | https://github.com/0xshdwfx/staking-platform                                                                                 |
| **Commit reviewed** | [`e8f02f7`](https://github.com/0xshdwfx/staking-platform/commit/e8f02f7c403d7a6063a9fc87556a2609d528d401) (main, 2026-12-10) |
| **Reviewer**        | 0xshdwfx (self-review)                                                                                                       |
| **Date**            | 2026-12-10                                                                                                                   |
| **Solidity**        | `^0.8.26` (compiled and tested with 0.8.30)                                                                                  |
| **Tooling**         | Foundry 1.5.1 (`forge test`, `forge coverage`, `forge fmt`, `forge lint`)                                                    |

---

## Table of contents

1. [Disclaimer](#1-disclaimer)
2. [Protocol overview](#2-protocol-overview)
3. [Scope](#3-scope)
4. [Roles and trust assumptions](#4-roles-and-trust-assumptions)
5. [Methodology](#5-methodology)
6. [Severity classification](#6-severity-classification)
7. [Findings summary](#7-findings-summary)
8. [Findings](#8-findings)
9. [Test suite results](#9-test-suite-results)
10. [Conclusion](#10-conclusion)

---

## 1. Disclaimer

<!-- Every audit report has this. It says: "this review can miss things". Keep it short. -->

This is a self-review by the author of the code. It is not an independent security audit.
A review finds issues within a time limit and cannot prove that no bugs remain.
The contracts are a portfolio demo on the Sepolia testnet and are not meant to hold real value.

---

## 2. Protocol overview

<!-- Explain what the protocol does in plain words, as if to someone who has never seen it.
     A reviewer who understands the system finds more bugs. -->

Users stake **STK** (an ERC20 token) and earn **RWT** (reward token) over time.

- Rewards are a fixed **annual rate** on the staked amount. The default is 10% APR (`annualRewardRate = 1e17`). The owner can change it to anything above 0 and up to 20%.
- Rewards use a **reward-per-token accumulator** (the Synthetix pattern). `rewardPerToken()` grows with time. Each user stores the value they last "settled" at, so `earned = stake × (rewardPerToken now − rewardPerToken paid) + pendingRewards`.
- RWT is **minted** by the staking contract when a user claims. There is no pre-funded reward pool and no supply cap.
- **Emergency withdrawal** returns the full stake, forfeits unclaimed rewards, and blocks that address from staking or claiming again.
- The owner can **pause** staking and unstaking. Claiming and emergency withdrawal still work while paused.
- **STKFaucet** gives each address a fixed amount of STK, once, so visitors can try the demo.

Simple example: Alice stakes 100 STK at 10% APR. After 1 year she has earned 100 × 0.10 = **10 RWT**. After 1 day she has earned 10 / 365 ≈ **0.0274 RWT**.

---

## 3. Scope

<!-- List EXACTLY what you reviewed and what you did not. Always pin a commit hash,
     because the code will change after the report. -->

### In scope

All files at commit [`e8f02f7`](https://github.com/0xshdwfx/staking-platform/commit/e8f02f7).

| File                             | nSLOC (approx.) | Purpose                                                           |
| -------------------------------- | --------------- | ----------------------------------------------------------------- |
| `contracts/src/Staking.sol`      | ~150            | Staking, reward accounting, emergency exit, admin functions       |
| `contracts/src/RewardToken.sol`  | ~15             | RWT, mintable by its owner (the staking contract)                 |
| `contracts/src/StakingToken.sol` | ~7              | STK, fixed supply minted to deployer                              |
| `contracts/src/STKFaucet.sol`    | ~35             | One-time STK faucet                                               |
| `contracts/script/Deploy.s.sol`  | ~20             | Reviewed only for the deploy order and the RWT ownership transfer |

### Out of scope

- `frontend/` (Next.js app)
- `contracts/lib/` (OpenZeppelin, forge-std); treated as trusted
- Test files (used as tools, not reviewed for bugs)
- `contracts/script/DeploySTKFaucet.s.sol`, broadcast files

### Important note on the live deployment

<!-- If what is deployed is NOT the code you reviewed, say so clearly. Readers will assume the opposite. -->

The Sepolia contracts (staking at `0x311124F2053389962ba2F3D389687Cb0d07c27F4`) were deployed in September 2026, **before** the H-01 fix and the reward-per-token rewrite. The live deployment still has H-01. A redeploy from the reviewed commit is planned after this report.

> **Update (2026-12-12):** Redeployed from the fixed code. Live Staking contract: 0x40A264F64beedf051D82E73b5557b8d0FF24821F (verified on Etherscan and Sourcify). The live demo no longer has H-01.

---

## 4. Roles and trust assumptions

<!-- Who can do what? Auditors always list the privileged roles and what damage each could do.
     "Trusted" means: we assume this role will not act maliciously. -->

| Role                                                      | Powers                                                                               | Trust                                                                                                 |
| --------------------------------------------------------- | ------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------- |
| **Staking owner** (deployer)                              | `setRewardRate` (0 < rate ≤ 20%), `pause`, `unpause`, transfer or renounce ownership | Trusted. Cannot move user stakes.                                                                     |
| **RewardToken owner** (the Staking contract after deploy) | `mint` any amount to anyone                                                          | Only the Staking contract. Staking has no function to transfer this ownership, so it is locked there. |
| **Deployer**                                              | Receives 1,000,000 RWT pre-mint and all 1,000,000 STK                                | Trusted                                                                                               |
| **Faucet owner**                                          | `fund` the faucet                                                                    | Trusted                                                                                               |
| **Users**                                                 | `stake`, `unstake`, `claimReward`, `emergencyWithdrawal`, faucet `claim`             | Untrusted                                                                                             |

Assumptions:

- The staking token is a standard ERC20 (no fee on transfer, no rebasing, no callbacks).
- The deploy script transfers RWT ownership to the Staking contract. If this step is skipped, every `claimReward` reverts.

---

## 5. Methodology

<!-- Say HOW you looked, so readers can judge how deep the review was. -->

1. **Manual review** of every in-scope line, focusing on: reward maths and units, the order of state updates (settle rewards before changing balances), access control, pause behaviour, reentrancy, and rounding.
2. **Unit tests** (48 for Staking, 9 for the faucet) with hard-coded expected values, not values computed with the contract's own formula.
3. **Fuzz tests** (5) for stake, unstake, over-unstake revert, earned vs. APR, and claim amount.
4. **Handler-based invariant tests** (4 invariants, 3 users, actions: stake, unstake, claim, emergency withdraw, time warp; 256 runs × 500 calls).
5. **Coverage** with `forge coverage`.
6. **Static checks**: `forge fmt --check` and `forge lint`.

### Automated analysis

| Tool | Version | Command |
|------|---------|---------|
| Slither | 0.11.6 | `slither . --filter-paths "lib\|test\|script"` (run in `contracts/`) |
| forge lint | Foundry 1.10.1 | `forge lint` |

**Results:** Slither ran 102 detectors over the in-scope contracts and reported 6 results, all `naming-convention` (informational). It found no security issues. `forge lint` is clean.

**Triage:**

| Result | Location | Decision | Reason |
|--------|----------|----------|--------|
| `STAKING_TOKEN`, `REWARD_TOKEN`, `CLAIM_AMOUNT` not in mixedCase | `Staking.sol`, `STKFaucet.sol` | Won't fix | These are `immutable` variables. SCREAMING_SNAKE_CASE is the common convention for immutables and the style `forge lint` enforces, so renaming them would trade one warning for another. |
| `_user` parameters not in mixedCase | `Staking.earned`, `Staking.getUserInfo` | Won't fix | The leading underscore for function parameters is a widely used Solidity convention and is applied consistently across the codebase. |

*Aderyn was considered but is retired and no longer maintained, so it was not used.*

---

## 6. Severity classification

<!-- Standard impact × likelihood matrix used by Code4rena / Cyfrin style reports.
     Impact = how bad if it happens. Likelihood = how easy or probable it is. -->

|                       | **High impact** | **Medium impact** | **Low impact** |
| --------------------- | --------------- | ----------------- | -------------- |
| **High likelihood**   | High            | High              | Medium         |
| **Medium likelihood** | High            | Medium            | Low            |
| **Low likelihood**    | Medium          | Low               | Low            |

| Severity          | Meaning                                                                                     |
| ----------------- | ------------------------------------------------------------------------------------------- |
| **High**          | Funds can be stolen, lost, or minted far beyond intent; or the core feature breaks.         |
| **Medium**        | Funds at risk only under certain conditions, or a feature breaks in a way that hurts users. |
| **Low**           | Small impact, unlikely, or needs a trusted role to misbehave.                               |
| **Informational** | No direct risk. Design notes, code quality, best practice.                                  |
| **Gas**           | Saves gas, no security impact.                                                              |

---

## 7. Findings summary

<!-- Fill this table after writing the findings. Status: Fixed / Acknowledged (known, not fixing) / Open. -->

| Severity      | Count     |
| ------------- | --------- |
| High          | 1 (fixed) |
| Medium        | 0         |
| Low           | 1         |
| Informational | 7         |
| Gas           | 2         |

| ID                                                                                  | Title                                                                 | Severity      | Status                                                                                                                                                     |
| ----------------------------------------------------------------------------------- | --------------------------------------------------------------------- | ------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [H-01](#h-01-reward-formula-paid-86400-the-advertised-apr)                          | Reward formula paid ~86,400× the advertised APR                       | High          | Fixed ([`287e7d1`](https://github.com/0xshdwfx/staking-platform/commit/287e7d1))                                                                           |
| [L-01](#l-01-a-pause-forces-users-to-take-a-permanent-exit-to-get-their-stake-back) | A pause forces users to take a permanent exit to get their stake back | Low           | Acknowledged                                                                                                                                               |
| [I-01](#i-01-rounding-always-favours-the-protocol)                                  | Rounding always favours the protocol                                  | Informational | Acknowledged                                                                                                                                               |
| [I-02](#i-02-emergencywithdrawal-skips-updatereward-safe-by-design)                 | `emergencyWithdrawal` skips `updateReward` (safe by design)           | Informational | Acknowledged                                                                                                                                               |
| [I-03](#i-03-unbounded-rwt-minting-and-deployer-pre-mint)                           | Unbounded RWT minting and deployer pre-mint                           | Informational | Acknowledged                                                                                                                                               |
| [I-04](#i-04-centralisation-single-step-ownership-and-instant-rate-changes)         | Centralisation: single-step ownership and instant rate changes        | Informational | Acknowledged                                                                                                                                               |
| [I-05](#i-05-fee-on-transfer-and-rebasing-tokens-not-supported)                     | Fee-on-transfer and rebasing tokens not supported                     | Informational | Acknowledged                                                                                                                                               |
| [I-06](#i-06-emergency-exit-ban-is-per-address-only)                                | Emergency-exit ban is per address only                                | Informational | Acknowledged                                                                                                                                               |
| [I-07](#i-07-code-quality-notes)                                                    | Code quality notes                                                    | Informational | Fixed (see I-07)                                                                                                                                           |
| [G-01](#g-01-redundant-amount-parameter-in-emergencywithdrawal)                     | Redundant `amount` parameter in `emergencyWithdrawal`                 | Gas           | Fixed ([`6488652`](https://github.com/0xshdwfx/staking-platform/commit/6488652))                                                                           |
| [G-02](#g-02-duplicate-getters-and-unwrapped-modifier)                              | Duplicate getters and unwrapped modifier                              | Gas           | Fixed ([`f6062cd`](https://github.com/0xshdwfx/staking-platform/commit/f6062cd), [`5df29d1`](https://github.com/0xshdwfx/staking-platform/commit/5df29d1)) |

---

## 8. Findings

<!-- FORMAT FOR EVERY FINDING:
     - Title: say the problem AND the effect in one line.
     - Description: what is wrong, with a file:line link.
     - Impact: what happens to users or funds. Use real numbers.
     - Proof of concept: steps or a test name someone can run.
     - Recommendation: how to fix it (in words; you may show a small snippet in your own reports).
     - Status: Fixed (with commit), Acknowledged (with reason), or Open.
     Do NOT inflate severities. A report with honest "Low" findings looks better than one with fake "Highs". -->

### High

#### H-01: Reward formula paid ~86,400× the advertised APR

**Location:** `Staking.sol`, old `calculateReward` (removed in the reward-per-token rewrite)

**Description:**
The old reward formula divided elapsed time by `365 * 1e18`. Elapsed time (`block.timestamp`) is in **seconds**, but `365` is a number of **days**. The divisor needed to be `365 days * 1e18` (`365 days` = 31,536,000 seconds). One day has 86,400 seconds, so rewards were 86,400× too large.

**Impact:**
Staking 1 STK for one year minted **8,640 RWT** instead of **0.1 RWT**. Because RWT is minted on claim with no cap, any staker could mint huge amounts of RWT and dilute every other holder.

**Proof of concept:**
Stake 1 STK, warp 365 days, claim. Expected 0.1e18 RWT; the old code gave 8640e18. The test that proved it failed with `0.1e18 != 8640e18` (commit [`673afdc`](https://github.com/0xshdwfx/staking-platform/commit/673afdc)). The tests missed this at first because they calculated the expected value with the same broken formula.

**Recommendation:**
Use Solidity time units (`days`) for time maths, and assert against hand-calculated values in tests.

**Status:** Fixed in [`287e7d1`](https://github.com/0xshdwfx/staking-platform/commit/287e7d1). The current `rewardPerToken()` divides by `365 days`. Full post-mortem: [`docs/BugRewardFormula.md`](../docs/BugRewardFormula.md). Redeployed to Sepolia on 2026-12-12, so the live contract no longer has this bug (see [Scope](#important-note-on-the-live-deployment)).

---

### Low

#### L-01: A pause forces users to take a permanent exit to get their stake back

**Location:** [`Staking.sol` `unstake`](../contracts/src/Staking.sol), `emergencyWithdrawal`, `pause`

**Description:**
`unstake` has `whenNotPaused`. While paused, the only way to get STK back is `emergencyWithdrawal`, which permanently marks the address (`emergencyWithdrawn = true`) so it can never stake or claim again. The owner can also renounce ownership while paused, which makes the pause permanent.

**Impact:**
Funds are never stuck: users can always exit with `emergencyWithdrawal`, and they can call `claimReward` first (it works while paused), so they lose at most a few seconds of rewards. But any user who needs their tokens during a pause, even a short planned one, is pushed into a one-way exit and is locked out of the protocol from that address. Rewards also keep accruing during a pause, so a pause does not stop reward emissions.

Impact is low (no funds lost) and it needs the trusted owner to pause, so severity is **Low**.

**Proof of concept:**
Suggested test: `test_UserMustEmergencyWithdrawToExitWhilePaused`.

1. Alice stakes 100 STK.
2. Owner calls `pause()`.
3. Alice calls `unstake(100e18)`: reverts with `EnforcedPause`.
4. Alice calls `claimReward()` then `emergencyWithdrawal(100e18)`: succeeds.
5. Owner calls `unpause()`. Alice calls `stake(1e18)`: reverts with `Staking__CannotStakeAfterEmergencyWithdraw`.

**Recommendation:**
Choose one:

- Let `unstake` work while paused (pause only new stakes), which is a common pattern; or
- Only block re-staking after an emergency exit taken while **not** paused; or
- Document clearly in the README and frontend that exiting during a pause is permanent.

**Status:** Acknowledged. Pause plus terminal emergency exit is a deliberate design choice (see README "Implementation Scope and Limitations").

---

### Informational

#### I-01: Rounding always favours the protocol

**Description:**
Both divisions round down: `rewardPerToken()` (`/ 365 days`) and `earned()` (`/ 1e18`). Example: at 10% APR the accumulator grows by about 3.17e9 per second. A stake of 1 wei earns `1 × 3.17e9 / 1e18 = 0` per second, and needs about 10 years to earn 1 wei of RWT.

**Impact:**
Dust stakes earn 0, and each settlement can lose under 1 wei per user. The contract can never pay **more** than the exact amount, which is the safe direction. The fuzz test for earned vs. APR uses `assertApproxEqRel` and a 1-ether minimum stake for this reason.

**Recommendation:** None needed. Optionally document it.

**Status:** Acknowledged.

#### I-02: `emergencyWithdrawal` skips `updateReward` (safe by design)

**Description:**
`emergencyWithdrawal` changes `stakedAmount` and `totalStaked` without running `updateReward`. Normally that would break reward accounting. It was checked and is safe here because:

1. In this fixed-APR design, `rewardPerToken()` does **not** depend on `totalStaked` (except the `totalStaked == 0` check). Other stakers' rewards do not change when someone leaves.
2. The leaving user has `stakedAmount = 0` and `pendingRewards = 0` afterwards, so `earned()` returns 0 for them even with an old `rewardPerTokenPaid`.
3. If they were the last staker, `totalStaked` becomes 0 and `rewardPerToken()` returns the stored value. The next `stake` runs `updateReward`, which resets `lastUpdateTime` to now, so the empty period is never paid to anyone.

Skipping it is also a safety feature: if reward maths ever reverted, users could still get their stake back.

**Impact:** None. The `invariant_stakingContractIsSolvent` and `invariant_sumOfUserStakesEqualsTotalStaked` invariants hold with emergency withdrawals in the handler.

**Recommendation:** Keep the NatSpec comment explaining why. If the reward model ever changes to a fixed reward pool shared between stakers (where `rewardPerToken` divides by `totalStaked`), this must be re-checked, because then skipping the update would change other users' rewards.

**Status:** Acknowledged (intentional).

#### I-03: Unbounded RWT minting and deployer pre-mint

**Description:**
RWT has no supply cap; it is minted on every claim. Emissions are bounded only by the rate (max 20% of `totalStaked` per year). `RewardToken`'s constructor also mints 1,000,000 RWT to the deployer.

**Impact:**
On a mainnet token this would be constant inflation, and the deployer could sell their pre-mint. No risk for this testnet demo. A bug in reward maths (like H-01) has no ceiling on damage, because nothing limits how much can be minted.

**Recommendation:** For a real deployment, use a pre-funded reward pool or a max supply, and remove or disclose the pre-mint.

**Status:** Acknowledged (documented in README).

#### I-04: Centralisation: single-step ownership and instant rate changes

**Description:**

- `Ownable` is single-step. A typo in `transferOwnership` loses admin control forever. `Ownable2Step` needs the new owner to accept.
- `setRewardRate` takes effect immediately with no timelock. It only affects the future (past rewards are settled first), and it is limited to 0 < rate ≤ 20%, so users cannot lose earned rewards.
- The owner can `pause` forever or renounce while paused (see L-01).

**Impact:** Needs the trusted owner to make a mistake or act badly. Users' stakes are never at risk.

**Recommendation:** Use `Ownable2Step`; for a real protocol, put admin functions behind a timelock or multisig.

**Status:** Acknowledged.

#### I-05: Fee-on-transfer and rebasing tokens not supported

**Description:**
`stake` credits `amount`, not the amount actually received. With a fee-on-transfer token the contract would record more than it holds, and the last users to leave could not withdraw.

**Impact:** None with the current `StakingToken` (plain OpenZeppelin ERC20, set as `immutable`).

**Recommendation:** If other tokens are ever supported, measure the balance before and after the transfer.

**Status:** Acknowledged (documented in README).

#### I-06: Emergency-exit ban is per address only

**Description:**
After `emergencyWithdrawal`, the address cannot stake again. A user can simply send their STK to a new address and stake from there.

**Impact:** None for security. The ban is a UX rule, not a protection. Worth knowing so nobody relies on it.

**Status:** Acknowledged.

#### I-07: Code quality notes

- `setRewardRate(0)` reverts with `Staking__ExcessiveRewardRate`; the name is misleading for a zero rate. Consider `Staking__InvalidRewardRate`.
- `RewardRateUpdate` emits only the new rate. Emitting the old rate too helps off-chain tracking.
- `MAX_REWARD_RATE` is `private`; making it `public` lets users and the frontend read the cap.
- `unstake` transfers tokens before updating balances (not strict checks-effects-interactions). It is safe because of `nonReentrant` and a standard ERC20, but updating state first is better practice.
- `claimReward` mints RWT before resetting `pendingRewards` to 0. Safe today because RWT is a standard ERC20 with no callbacks, but "pay out, then reset" is the classic reentrancy pattern. Resetting first (store the amount in a local variable) is better practice.
- Floating pragma `^0.8.26` and no `solc_version` in `foundry.toml`. Pin a version so builds are reproducible.
- `contracts/.github/workflows/test.yml` is a leftover workflow that GitHub never runs (only the repo-root `.github/` folder is used). Consider removing it.

**Status:** Fixed in [`4830601`](https://github.com/0xshdwfx/staking-platform/commit/4830601) (`MAX_REWARD_RATE` public), [`ff823e8`](https://github.com/0xshdwfx/staking-platform/commit/ff823e8) (error renamed), [`b07b094`](https://github.com/0xshdwfx/staking-platform/commit/b07b094) (event emits old rate), [`dd1e6e3`](https://github.com/0xshdwfx/staking-platform/commit/dd1e6e3) (checks-effects-interactions), [`02e310d`](https://github.com/0xshdwfx/staking-platform/commit/02e310d) (solc pinned) and [`d74c271`](https://github.com/0xshdwfx/staking-platform/commit/d74c271) (leftover `.github` removed).

---

### Gas

#### G-01: Redundant `amount` parameter in `emergencyWithdrawal`

`amount` must equal the full stake, so the function could read `stakedAmount` itself and drop the parameter and two checks. Frontend will be updated at the Sepolia redeploy.

**Status:** Fixed in [`6488652`](https://github.com/0xshdwfx/staking-platform/commit/6488652).

#### G-02: Duplicate getters and unwrapped modifier

- `getTotalStaked()` and `getAnnualRewardRate()` duplicate the automatic getters of the `public` variables `totalStaked` and `annualRewardRate`.
- `forge lint` reports `unwrapped-modifier-logic` for `updateReward` (`Staking.sol:103`): the modifier body is copied into every function that uses it. Moving the logic into an internal function reduces bytecode size.

**Status:** Fixed in [`f6062cd`](https://github.com/0xshdwfx/staking-platform/commit/f6062cd) (duplicate getters removed) and [`5df29d1`](https://github.com/0xshdwfx/staking-platform/commit/5df29d1) (modifier logic moved to `_updateReward`).

---

## 9. Test suite results

<!-- Paste real numbers from your own runs. Never copy numbers from an old report. -->

Run on commit [`e8f02f7`](https://github.com/0xshdwfx/staking-platform/commit/e8f02f7):

| Suite                                       | Tests                               | Result       |
| ------------------------------------------- | ----------------------------------- | ------------ |
| `test/unit/StakingTest.t.sol`               | 48                                  | Pass         |
| `test/unit/STKFaucetTest.t.sol`             | 9                                   | Pass         |
| `test/fuzz/StakingFuzzTest.t.sol`           | 5 (256 runs each)                   | Pass         |
| `test/invariant/StakingInvariantTest.t.sol` | 4 invariants (256 runs × 500 calls) | Pass         |
| **Total**                                   | **66**                              | **All pass** |

Invariants tested:

1. The contract holds at least `totalStaked` STK (solvency).
2. The sum of all users' stakes equals `totalStaked`.
3. An emergency-withdrawn user has no stake.
4. An emergency-withdrawn user cannot stake.

Coverage (`forge coverage`, src only):

| File               | Lines | Statements | Branches   | Functions |
| ------------------ | ----- | ---------- | ---------- | --------- |
| `Staking.sol`      | 100%  | 100%       | 100%       | 100%      |
| `RewardToken.sol`  | 100%  | 100%       | 100% (0/0) | 100%      |
| `StakingToken.sol` | 100%  | 100%       | 100% (0/0) | 100%      |
| `STKFaucet.sol`    | 100%  | 100%       | 100%       | 100%      |

Static checks: `forge fmt --check` passes. `forge lint` on `src/` reports one note (see G-02).

<!-- Ideas for invariants you do not have yet (a good "future work" list):
     - A user's claimed + pending rewards never exceed stake × max rate × time (no overpay).
     - totalSupply of RWT only increases by what users claimed. -->

---

## 10. Conclusion

<!-- 3-5 sentences: overall state, the most important issue, and what you would do next. -->

The one serious bug found (H-01, a seconds-vs-days unit error) is fixed and covered by a known-answer test and fuzz tests. The current reward-per-token accounting was reviewed and no new High or Medium issues were found. The remaining items are a pause design trade-off (L-01) and informational or gas notes, most of which are already documented in the README. Before any real-value deployment, the protocol would need a capped or pre-funded reward source, two-step ownership with a timelock, and an independent audit. The Sepolia deployment has since been redeployed from the fixed code (2026-12-12), so the live demo no longer has H-01.

