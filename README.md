# Staking Platform

[![CI](https://github.com/0xshdwfx/staking-platform/actions/workflows/ci.yml/badge.svg)](https://github.com/0xshdwfx/staking-platform/actions/workflows/ci.yml)

A full-stack ERC-20 staking platform deployed on Sepolia, built with Solidity, Foundry, Next.js, and Wagmi.

**Live Site:** [Staking Platform](https://staking-platform.0xs.to/)

---

## Overview

A secure and efficient ERC20 staking platform that allows users to stake STK tokens, earn RWT reward tokens, and manage their positions with complete transparency. The platform features emergency withdrawal capabilities and real-time reward tracking.

---

## Features

- **Stake & Unstake:** Deposit and withdraw STK tokens anytime
- **Earn Rewards:** Automatically accrue RWT rewards based on staked amount and time
- **Claim Rewards:** Withdraw earned rewards independent of staked principal
- **STK Faucet:** Claim 10 STK once per wallet address through the self-service Sepolia faucet
- **Emergency Withdrawal:** Terminal full-exit mechanism that immediately returns principal and forfeits pending rewards
- **Real-time Tracking:** Live reward calculations and balance updates
- **Professional UI:** Responsive Tailwind CSS interface with transaction notifications
- **Contract Verification:** All smart contracts verified on Etherscan and Sourcify for transparency

---

## How to Use

### 1. Connect Your Wallet

- Click "Connect Wallet" in the top-right corner
- Approve the connection in MetaMask/your Web3 wallet

### Getting STK for Testing

The homepage includes a self-service faucet that distributes **10 STK once per wallet address**. Claims are available only while the faucet has sufficient STK reserves.

Anyone testing the platform therefore needs:

- Sepolia ETH for transaction fees, obtained from a Sepolia ETH faucet
- STK claimed through the platform faucet

The faucet claim is an on-chain transaction and therefore also requires Sepolia ETH for gas. The faucet supplies STK only; it does not supply Sepolia ETH.

If STK is not displayed automatically, import the current STK contract address shown in the [verified contract table](#smart-contracts) into the wallet. Do not use an older STK deployment with the current staking contract.

### 2. View Your Stats

- **Staked Amount:** See how much STK you have locked in staking
- **RWT Balance:** View earned RWT tokens (updates in real-time)

### 3. Stake Tokens

- Enter the amount of STK to stake
- Click "Approve STK" (one-time, allows contract to spend your tokens)
- Click "Stake" to lock tokens and start earning rewards
- Confirm transaction in your wallet

### 4. Claim Rewards

- Check your "Pending Rewards" amount
- Click "Claim Reward" to withdraw earned RWT tokens
- Your staked STK remains locked and continues earning

### 5. Unstake Tokens

- Enter the amount of STK to withdraw
- Click "Unstake" to recover your principal
- Your pending rewards are preserved and can be claimed separately

### 6. Emergency Withdrawal

- Use only when you need an immediate full exit
- **⚠️ Warning:** Forfeits all pending rewards
- The full staked balance will always be withdrawn
- Transfers the complete staked STK balance immediately
- The address cannot stake again after an emergency withdrawal under the current terminal-state design; the frontend displays this restriction and disables staking controls

---

## Smart Contracts

All contracts are deployed on **Sepolia Testnet** and verified on Etherscan and Sourcify.

| Contract               | Address                                      | Verified Source                                                                                                                                                                               |
| ---------------------- | -------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Staking**            | `0x40A264F64beedf051D82E73b5557b8d0FF24821F` | [Etherscan](https://sepolia.etherscan.io/address/0x40A264F64beedf051D82E73b5557b8d0FF24821F#code) · [Sourcify](https://repo.sourcify.dev/11155111/0x40A264F64beedf051D82E73b5557b8d0FF24821F) |
| **StakingToken (STK)** | `0x98C07d1BAfeAEf7e7D98B02501BC39aB4C91813E` | [Etherscan](https://sepolia.etherscan.io/address/0x98C07d1BAfeAEf7e7D98B02501BC39aB4C91813E#code) · [Sourcify](https://repo.sourcify.dev/11155111/0x98C07d1BAfeAEf7e7D98B02501BC39aB4C91813E) |
| **RewardToken (RWT)**  | `0x1606a42d56fEb56a837bb4BF831eA6Dc4249aE03` | [Etherscan](https://sepolia.etherscan.io/address/0x1606a42d56fEb56a837bb4BF831eA6Dc4249aE03#code) · [Sourcify](https://repo.sourcify.dev/11155111/0x1606a42d56fEb56a837bb4BF831eA6Dc4249aE03) |
| **STKFaucet**          | `0x96EAB11dFbdAD8f44cf6D3184DFA1fF4676c716f` | [Etherscan](https://sepolia.etherscan.io/address/0x96EAB11dFbdAD8f44cf6D3184DFA1fF4676c716f#code) · [Sourcify](https://repo.sourcify.dev/11155111/0x96EAB11dFbdAD8f44cf6D3184DFA1fF4676c716f) |

---

## Rewards Mechanism

### How Rewards Work

Rewards accumulate continuously based on:

- **Your staked amount** (STK)
- **Time staked** (seconds since last action)
- **Annual reward rate** (10% annual, stored as annualRewardRate = 1e17; owner-adjustable up to MAX_REWARD_RATE = 20%)

### Formula

```
rewardPerToken += annualRewardRate × Δt / 365 days
earned = stakedAmount × (rewardPerToken − rewardPerTokenPaid) / 1e18 + pendingRewards
```

### Example

Stake 1 STK for 1 day at 10% annual rate:

```
Reward = (1 × 86,400 seconds × 0.1) / 31,536,000 seconds ≈ 0.000274 RWT
```

### Key Points

- Rewards are **calculated in real-time** but only "finalised" when you stake, unstake, or claim, or when the owner calls setRewardRate()
- You can claim rewards **anytime** without unstaking
- Pending rewards are **preserved** when you unstake (only forfeited in emergency withdrawal)

### Reward Accounting

Rewards use global reward-per-token accounting (the Synthetix `StakingRewards` pattern). Every stake, unstake, claim and `setRewardRate()` call checkpoints accrued rewards first, so a rate change applies only from that moment forward. Time that has already passed keeps the rate that was active then. This is covered by the Foundry test `test_RewardRateChangeDoesNotApplyRetroactively()`.

---

## Implementation Scope and Limitations

The contract uses reward-per-token accounting (the Synthetix pattern): one global accumulator tracks rewards, so each action costs the same gas no matter how many users stake. Key design decisions:

- Emergency withdrawal is a terminal full exit: it always withdraws the full stake, pending rewards are forfeited, and post-exit staking is blocked; the frontend reflects this terminal state
- The staking contract can be paused by the owner; staking and unstaking are unavailable while paused, while emergency withdrawal remains available
- OpenZeppelin `SafeERC20` is used for staking, unstaking, and emergency-withdrawal token transfers
- Reward tokens are minted by the staking contract without a prefunded reward reserve or hard emission cap
- The staking contract assumes standard ERC20 transfer behaviour, where the amount requested is the amount received. Fee-on-transfer and deflationary tokens are not supported because the contract does not account for a difference between the requested transfer amount and the amount actually received.
- The self-service faucet is funded with a finite STK reserve; each wallet address can claim only once

These trade-offs are intentional for this Sepolia portfolio demonstration. The Foundry suite (unit, fuzz and invariant tests) passes in CI. See the [self-audit report](audits/self-audit.md) for details.

---

## Security

Self-audit report: [audits/self-audit.md](audits/self-audit.md)

### Post-mortems

| Issue                                                           | Severity | Status |
| --------------------------------------------------------------- | -------- | ------ |
| [Reward formula overpaid by ~86,400×](docs/BugRewardFormula.md) | High     | Fixed  |

Found during review: the reward formula divided by `365` instead of
`365 days`, paying ~86,400× the advertised 10% APR. The write-up covers
the root cause, why the tests missed it, how it was proven, and the fix.

---

## Risk Disclaimer

⚠️ **Before using this platform, please understand:**

- **Smart Contract Risk:** While all contracts are verified and thoroughly tested, smart contracts can contain bugs or vulnerabilities
- **Testnet Only:** This platform is currently on Sepolia testnet for testing purposes
- **No Guarantees:** Staking provides no guaranteed returns
- **Loss of Funds:** Improper use of emergency withdrawal may result in forfeited rewards
- **Technical Risk:** Network congestion, gas spikes, or wallet issues may affect transactions
- **Regulatory Risk:** Crypto regulations may change; always comply with local laws

**Use at your own risk. Only stake amounts you can afford to lose.**

---

## Technology Stack

### Smart Contracts

- **Solidity** ^0.8.26 (compiled with 0.8.30, pinned in foundry.toml)
- **Foundry** (compilation & testing)
- **OpenZeppelin** contracts (ERC20, Ownable, Pausable, ReentrancyGuard)

### Frontend

- **Next.js** 16+ (React framework)
- **TypeScript** (type safety)
- **Tailwind CSS v4** (styling)
- **Wagmi v2** (Web3 hooks)
- **Viem** (Ethereum utilities)
- **RainbowKit** (wallet connection)
- **Sonner** (notifications)

---

## Development

### Prerequisites

- Node.js 18+
- Foundry ≥ 1.10
- Git

### Frontend Setup

```bash
cd frontend
npm install
cp .env.example .env.local   # then add your Alchemy API key
npm run dev
```

### Smart Contracts

```bash
cd contracts
forge build
forge test
```

The fuzz suite covers staking, unstaking, reward accrual and claiming with randomised inputs:

```bash
forge test --match-path "test/fuzz/*"
```

The project also includes a focused Foundry invariant suite covering staking-token solvency and emergency-withdrawal finality. The suite passed 1,000 randomised runs and 500,000 generated handler calls for each invariant:

```bash
FOUNDRY_INVARIANT_RUNS=1000 forge test \
  --match-path "test/invariant/StakingInvariantTest.t.sol"
```

### Deploy to Sepolia

Requires a Foundry keystore account (`cast wallet import`) and `SEPOLIA_RPC_URL`.

```bash
forge script script/Deploy.s.sol --rpc-url $SEPOLIA_RPC_URL --account <keystore> --broadcast --slow
forge script script/DeploySTKFaucet.s.sol --rpc-url $SEPOLIA_RPC_URL --account <keystore> --broadcast --slow
```

## Portfolio

Part of my smart contract portfolio. [View Full Portfolio](https://www.0xs.to/)

## Support

For issues:

1. Check the verified contract code on Etherscan or Sourcify
2. Review the transaction details in your wallet
3. Ensure you're on Sepolia testnet
