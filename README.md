# Oracle Deviation Trap

A Drosera trap that detects oracle price manipulation attacks by monitoring Chainlink price feeds for abnormal deviations between blocks.

## Real-World Hack: Drift Protocol ($9M Loss)

In December 2023, the Drift Protocol on Solana was exploited for approximately **$9 million** through an oracle manipulation attack. The attacker manipulated the oracle price feed that Drift relied on for pricing perpetual futures positions, allowing them to open artificially profitable positions and drain funds from the protocol. The price deviation between the manipulated oracle and the true market price exceeded 15% within a very short window -- far outside normal market volatility.

If an on-chain monitoring trap had been watching the oracle price feed and detected the sudden, extreme deviation, the protocol could have paused trading before the attacker could extract funds.

## Attack Vector: Oracle Price Manipulation

Oracle manipulation attacks follow a common pattern:

1. **Attacker identifies a protocol** that depends on a single oracle price feed for critical operations (liquidations, minting, swaps).
2. **Attacker manipulates the oracle** -- either by exploiting low-liquidity TWAP sources, compromising the oracle itself, or using flash loans to temporarily distort spot prices that feed into the oracle.
3. **Protocol reads the manipulated price** and executes operations at the distorted price (e.g., minting unbacked debt, triggering unfair liquidations, or settling trades at artificial prices).
4. **Attacker profits** from the price discrepancy before the oracle corrects.

The key indicator is a **sudden, large price deviation** that does not reflect genuine market movement.

## How the Trap Works

### Data Collection (`collect()`)

Every block, the trap reads the latest price data from the Chainlink ETH/USD price feed (`0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419`):

- **`reportedPrice`** -- The current price answer from `latestRoundData()`
- **`updatedAt`** -- The timestamp of the last oracle update
- **`blockNumber`** -- The current block number

If the Chainlink call reverts (e.g., feed is down), all values default to zero so the trap does not produce false positives from failed reads.

### Trigger Logic (`shouldRespond()`)

The trap compares the **current** block's data with the **previous** block's data and triggers on two conditions:

**Condition 1: Price Deviation > 15%**

```
absolute_diff = |current_price - previous_price|
deviation_bps = (absolute_diff * 10000) / previous_price
TRIGGER if deviation_bps > 1500 (15%)
```

**Condition 2: Stale Oracle Detection**

```
TRIGGER if current_block > previous_block + 300
         AND current_updatedAt == previous_updatedAt
```

If the oracle has not updated for 300+ blocks (~1 hour on Ethereum) while the trap is still sampling, the feed is considered stale and potentially compromised.

## Threshold Values

| Parameter | Value | Rationale |
|-----------|-------|-----------|
| `DEVIATION_THRESHOLD_BPS` | 1500 (15%) | ETH/USD rarely moves more than 10% in a single block under normal conditions. A 15% threshold catches manipulation while avoiding false positives during volatile markets. |
| Stale oracle threshold | 300 blocks (~1 hour) | Chainlink ETH/USD typically updates every heartbeat (~1 hour) or on 0.5% deviation. If the oracle goes 300+ blocks without updating, the feed may be compromised or decommissioned. |
| `block_sample_size` | 10 | Provides a rolling window of 10 blocks for comparison, giving operators enough context to detect multi-block manipulation. |

## Configuration (`drosera.toml`)

```toml
ethereum_rpc = "https://ethereum-hoodi-rpc.publicnode.com"
drosera_rpc = "https://relay.hoodi.drosera.io"
eth_chain_id = 560048
drosera_address = "0x91cB447BaFc6e0EA0F4Fe056F5a9b1F14bb06e5D"

[traps.oracle_deviation_trap]
path = "out/OracleDeviationTrap.sol/OracleDeviationTrap.json"
response_contract = "0x0000000000000000000000000000000000000000"
response_function = "emergencyPause()"
cooldown_period_blocks = 33
min_number_of_operators = 1
max_number_of_operators = 2
block_sample_size = 10
private_trap = false
whitelist = []
```

| Field | Description |
|-------|-------------|
| `ethereum_rpc` | RPC endpoint for the Ethereum chain being monitored (Hoodi testnet) |
| `drosera_rpc` | RPC endpoint for the Drosera relay network |
| `eth_chain_id` | Chain ID of the target network |
| `drosera_address` | Address of the Drosera protocol contract |
| `path` | Path to the compiled trap artifact (produced by `forge build`) |
| `response_contract` | Address of the contract to call when the trap triggers (set to zero address as placeholder) |
| `response_function` | Function signature to call on the response contract |
| `cooldown_period_blocks` | Minimum blocks between consecutive responses (prevents spam) |
| `min_number_of_operators` | Minimum Drosera operators required to reach consensus |
| `max_number_of_operators` | Maximum operators that can participate |
| `block_sample_size` | Number of consecutive blocks to collect data for |
| `private_trap` | Whether this trap is restricted to whitelisted operators |

## Architecture

```
+---------------------+         +---------------------+
|   Chainlink Oracle  |         |   Drosera Network   |
|   ETH/USD Feed      |         |   (Operators)       |
| 0x5f4eC3Df9cbd...   |         |                     |
+----------+----------+         +----------+----------+
           |                               |
           | latestRoundData()             | consensus
           v                               v
+----------+----------+         +----------+----------+
|                     |         |                     |
|  OracleDeviationTrap|-------->|   shouldRespond()   |
|                     |         |                     |
|  collect():         |         |  Compare blocks:    |
|  - reportedPrice    |         |  - deviation > 15%? |
|  - updatedAt        |         |  - oracle stale?    |
|  - blockNumber      |         |                     |
+---------------------+         +----------+----------+
                                           |
                                           | if triggered
                                           v
                                +----------+----------+
                                |  Response Contract   |
                                |  emergencyPause()    |
                                +---------------------+
```

## Build

```bash
npm install && forge build
```

## Test

```bash
forge test
```

## Dry Run

```bash
drosera dryrun
```

## Deploy

```bash
export DROSERA_PRIVATE_KEY=<your-private-key>
drosera apply
```

## License

MIT
