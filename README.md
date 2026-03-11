# MetroPulse

MetroPulse is a Clarity smart contract deployed on the Stacks blockchain that tracks global urbanization momentum and smart-city infrastructure buildout through synthetic positions. Users can open leveraged long or short positions against city urbanization composite indexes, with scores maintained by a designated oracle. Positions are settled based on index changes, with profit and loss calculated relative to entry points.

---

## Table of Contents

- [Features](#features)
- [Technical Specifications](#technical-specifications)
- [Architecture](#architecture)
- [Installation](#installation)
- [Usage Examples](#usage-examples)
- [Contract Functions](#contract-functions)
  - [Public Functions](#public-functions)
  - [Read-Only Functions](#read-only-functions)
  - [Administrative Functions](#administrative-functions)
- [Error Codes](#error-codes)
- [Deployment Guide](#deployment-guide)
- [Security Notes](#security-notes)
- [License](#license)

---

## Features

- **City Index Registry** -- Register cities with urbanization and infrastructure scores that form a weighted composite index (60% urbanization, 40% infrastructure).
- **Synthetic Positions** -- Open long or short positions on city composite indexes with configurable leverage (1x to 3x).
- **Oracle-Driven Score Updates** -- A dedicated oracle address updates city scores, ensuring data integrity and separation of concerns.
- **Leveraged Trading** -- Support for leverage from 1x (10,000 bps) up to 3x (30,000 bps), expressed in basis points for precision.
- **Automated PnL Settlement** -- Positions are settled on-chain with automatic profit/loss calculation, fee deduction, and STX payout.
- **Platform Fee System** -- Configurable platform fee (up to 5%) deducted from realized gains, with accumulated fees withdrawable by the admin.
- **Emergency Pause Mechanism** -- Contract-wide pause toggle to halt new position openings during emergencies.
- **City Lifecycle Management** -- Admin can activate or deactivate individual city indexes.

---

## Technical Specifications

| Parameter              | Value                                  |
|------------------------|----------------------------------------|
| **Blockchain**         | Stacks                                 |
| **Language**           | Clarity (Version 3)                    |
| **Epoch**              | Latest                                 |
| **Minimum Stake**      | 1 STX (1,000,000 microSTX)             |
| **Maximum Leverage**   | 3x (30,000 basis points)              |
| **Maximum Score**      | 10,000                                 |
| **Default Platform Fee** | 1% (100 basis points)               |
| **Maximum Platform Fee** | 5% (500 basis points)               |
| **Composite Index**    | 60% urbanization + 40% infrastructure  |
| **BPS Denominator**    | 10,000 (representing 100.00%)          |

---

## Architecture

The contract is organized around three core data structures:

**Cities Map** -- Stores city metadata including name, urbanization score, infrastructure score, composite index, last update block height, active status, and total position count.

**Positions Map** -- Tracks each synthetic position with its owner, target city, direction (long/short), stake amount, leverage, entry index, settlement status, realized PnL, and opening block height.

**User Position Count Map** -- Maintains a per-user counter of total positions opened.

### Composite Index Calculation

The composite index is a weighted average of two scores:

```
composite = (urbanization * 60 + infrastructure * 40) / 100
```

### PnL Calculation

Profit and loss is computed as:

```
raw_change = (stake * leverage_bps * |exit_index - entry_index|) / (BPS_DENOMINATOR * entry_index)
fee = (raw_change * platform_fee_bps) / BPS_DENOMINATOR
net_change = raw_change - fee
```

For long positions, a rising index yields a gain. For short positions, a falling index yields a gain. The net payout is `stake + net_pnl` (floored at zero -- a user cannot lose more than their stake).

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) (v2.0 or later)
- [Node.js](https://nodejs.org/) (v18 or later)
- [Stacks Wallet](https://www.hiro.so/wallet) (for mainnet/testnet deployment)

### Setup

1. Clone the repository:

```bash
git clone <repository-url>
cd MetroPulse
```

2. Install test dependencies:

```bash
cd MetroPulse_contract
npm install
```

3. Verify the Clarinet project is configured correctly:

```bash
clarinet check
```

4. Run the test suite:

```bash
clarinet test
```

---

## Usage Examples

### Register a City (Admin Only)

Register a new city with initial urbanization and infrastructure scores:

```clarity
(contract-call? .MetroPulse register-city "Singapore" u8500 u9200)
;; Returns (ok u1) -- the assigned city-id
```

### Update City Scores (Oracle Only)

Push new score data for an existing city:

```clarity
(contract-call? .MetroPulse update-city-scores u1 u8700 u9300)
;; Returns (ok <new-composite-index>)
```

### Open a Long Position

Open a 2x leveraged long position on city index 1 with the minimum stake of 1 STX:

```clarity
(contract-call? .MetroPulse open-position u1 u1 u20000)
;; direction u1 = LONG, leverage u20000 = 2x
;; Returns (ok <position-id>)
```

### Open a Position with Custom Stake

Open a 1.5x leveraged short position with a custom stake of 50 STX:

```clarity
(contract-call? .MetroPulse open-position-with-stake u1 u2 u15000 u50000000)
;; direction u2 = SHORT, leverage u15000 = 1.5x, stake = 50 STX
;; Returns (ok <position-id>)
```

### Settle a Position

Close an open position and receive the payout:

```clarity
(contract-call? .MetroPulse settle-position u1)
;; Returns (ok <realized-pnl>) -- PnL as a signed integer
```

### Query City Data

```clarity
(contract-call? .MetroPulse get-city u1)
;; Returns city tuple or none

(contract-call? .MetroPulse get-city-id-by-name "Singapore")
;; Returns (some { city-id: u1 }) or none
```

### Estimate Unrealized PnL

```clarity
(contract-call? .MetroPulse estimate-pnl u1)
;; Returns (ok <estimated-pnl>) as a signed integer
```

---

## Contract Functions

### Public Functions

| Function | Parameters | Description |
|----------|-----------|-------------|
| `register-city` | `name: string-ascii(64)`, `initial-urban-score: uint`, `initial-infra-score: uint` | Registers a new city index. Admin only. Scores must not exceed 10,000. |
| `update-city-scores` | `city-id: uint`, `new-urban-score: uint`, `new-infra-score: uint` | Updates urbanization and infrastructure scores for a city. Oracle only. |
| `open-position` | `city-id: uint`, `direction: uint`, `leverage-bps: uint` | Opens a position with the minimum stake (1 STX). Transfers MIN_STAKE to the contract. |
| `open-position-with-stake` | `city-id: uint`, `direction: uint`, `leverage-bps: uint`, `stake: uint` | Opens a position with a user-specified stake amount (must be >= 1 STX). |
| `settle-position` | `position-id: uint` | Settles an open position, calculates PnL, deducts fees, and returns the payout. Owner only. |

### Read-Only Functions

| Function | Parameters | Returns |
|----------|-----------|---------|
| `get-city` | `city-id: uint` | City data tuple or `none` |
| `get-city-id-by-name` | `name: string-ascii(64)` | `{ city-id: uint }` or `none` |
| `get-position` | `position-id: uint` | Position data tuple or `none` |
| `get-total-cities` | -- | `uint` total registered cities |
| `get-total-positions` | -- | `uint` total positions opened |
| `get-user-position-count` | `user: principal` | `{ count: uint }` |
| `get-composite-index` | `city-id: uint` | `(ok uint)` or error |
| `estimate-pnl` | `position-id: uint` | `(ok int)` estimated unrealized PnL |
| `get-oracle` | -- | `principal` current oracle address |
| `get-platform-fee` | -- | `uint` fee in basis points |
| `get-protocol-fees` | -- | `uint` accumulated protocol fees |
| `get-is-paused` | -- | `bool` contract pause status |

### Administrative Functions

| Function | Parameters | Description |
|----------|-----------|-------------|
| `set-oracle` | `new-oracle: principal` | Sets the oracle address. Admin only. |
| `toggle-city-status` | `city-id: uint` | Toggles a city between active and inactive. Admin only. |
| `set-platform-fee` | `new-fee-bps: uint` | Updates the platform fee (max 500 bps / 5%). Admin only. |
| `withdraw-fees` | -- | Withdraws all accumulated protocol fees to the admin. Admin only. |
| `set-paused` | `paused: bool` | Pauses or unpauses the contract. Admin only. |

---

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| `u1000` | `ERR_UNAUTHORIZED` | Caller lacks required permissions (not admin, not oracle, or not position owner). |
| `u1001` | `ERR_CITY_NOT_FOUND` | The specified city-id does not exist in the registry. |
| `u1002` | `ERR_CITY_ALREADY_EXISTS` | A city with the given name is already registered. |
| `u1003` | `ERR_POSITION_NOT_FOUND` | The specified position-id does not exist. |
| `u1004` | `ERR_INVALID_AMOUNT` | Invalid stake, leverage, or fee value provided. |
| `u1005` | `ERR_POSITION_ALREADY_SETTLED` | The position has already been settled and cannot be settled again. |
| `u1006` | `ERR_INVALID_DIRECTION` | Direction must be `u1` (long) or `u2` (short). |
| `u1007` | `ERR_INSUFFICIENT_BALANCE` | The caller does not have enough STX to cover the stake. |
| `u1008` | `ERR_CITY_INACTIVE` | The target city is currently deactivated. |
| `u1009` | `ERR_SELF_SETTLE` | Reserved error for self-settlement restrictions. |
| `u1010` | `ERR_INVALID_SCORE` | Score values must not exceed the maximum of 10,000. |

---

## Deployment Guide

### Local Development (Devnet)

1. Start the local Devnet environment:

```bash
cd MetroPulse_contract
clarinet devnet start
```

2. The contract will be automatically deployed according to `settings/Devnet.toml`.

3. Interact with the contract using the Clarinet console:

```bash
clarinet console
```

### Testnet Deployment

1. Configure your deployer wallet in `settings/Testnet.toml`.

2. Ensure your wallet is funded with testnet STX (available from the [Stacks faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet)).

3. Deploy the contract:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

### Mainnet Deployment

1. Configure your deployer wallet in `settings/Mainnet.toml`.

2. Ensure your wallet is funded with sufficient STX to cover deployment transaction fees.

3. Generate and review the deployment plan:

```bash
clarinet deployments generate --mainnet
```

4. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

### Post-Deployment Setup

After deploying to any network, complete the following initialization steps:

1. **Set the oracle address** -- Assign a dedicated oracle principal that will push city score updates:
   ```clarity
   (contract-call? .MetroPulse set-oracle 'SP_ORACLE_ADDRESS)
   ```

2. **Register initial cities** -- Add one or more city indexes:
   ```clarity
   (contract-call? .MetroPulse register-city "Tokyo" u7800 u8900)
   ```

3. **Verify configuration** -- Confirm the oracle and fee settings:
   ```clarity
   (contract-call? .MetroPulse get-oracle)
   (contract-call? .MetroPulse get-platform-fee)
   ```

---

## Security Notes

- **Admin Privileges** -- The contract deployer (`tx-sender` at deployment time) is permanently set as the `CONTRACT_OWNER`. This address has exclusive access to all administrative functions including oracle assignment, fee management, city management, and emergency pause. There is no mechanism to transfer admin ownership; plan the deployer address accordingly.

- **Oracle Trust Model** -- City score updates rely entirely on the designated oracle address. The oracle is a trusted entity; there are no on-chain validations of score accuracy beyond the maximum score boundary (10,000). A compromised oracle could submit manipulated scores that affect all open positions.

- **Leverage Risk** -- Positions support up to 3x leverage. While users cannot lose more than their staked amount (the payout is floored at zero), high leverage amplifies losses and can result in total loss of the staked amount.

- **No Partial Closes** -- Positions must be settled in full. There is no mechanism for partial position closure or stake adjustment after opening.

- **Fee Bounds** -- The platform fee is capped at 500 basis points (5%) at the contract level. The admin cannot set a fee above this threshold.

- **Pause Mechanism** -- The admin can pause the contract to prevent new positions from being opened. Existing positions can still be settled while the contract is paused, ensuring users are not locked out of their funds.

- **STX Custody** -- Staked STX is held by the contract principal. Ensure the contract has been thoroughly audited before depositing significant funds, as there is no time-lock or multi-signature requirement on administrative actions.

- **Integer Arithmetic** -- All calculations use unsigned integer arithmetic with basis-point precision. Rounding occurs in division operations, which may result in minor precision loss on PnL calculations for small positions or small index movements.

- **No Expiration** -- Positions do not expire. An open position remains valid indefinitely until the owner settles it or the city is deactivated. Users should monitor positions and settle them based on their own risk management criteria.

---

## Project Structure

```
MetroPulse/
  README.md
  MetroPulse_contract/
    Clarinet.toml              # Clarinet project configuration
    contracts/
      MetroPulse.clar          # Main smart contract
    tests/
      MetroPulse.test.ts       # Test suite (Vitest)
    settings/
      Devnet.toml              # Local development configuration
      Testnet.toml             # Testnet deployment configuration
      Mainnet.toml             # Mainnet deployment configuration
    package.json               # Node.js dependencies
    vitest.config.js           # Test runner configuration
    tsconfig.json              # TypeScript configuration
```

---

## License

This project is provided as-is. See the repository for license details.
