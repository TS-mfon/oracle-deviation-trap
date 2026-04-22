// SPDX-License-Identifier: MIT
pragma solidity ^0.8.12;

import {Trap} from "drosera-contracts/Trap.sol";

/// @title OracleDeviationTrap
/// @notice Detects oracle price manipulation attacks (Drift Protocol style - $9M loss)
/// @dev Monitors price feeds and triggers when deviation exceeds threshold between blocks
interface IChainlinkAggregator {
    function latestRoundData() external view returns (
        uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound
    );
    function decimals() external view returns (uint8);
}

struct CollectOutput {
    int256 reportedPrice;
    uint256 updatedAt;
    uint256 blockNumber;
}

contract OracleDeviationTrap is Trap {
    // ETH/USD Chainlink feed on mainnet
    address public constant PRICE_FEED = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419;

    // 15% deviation threshold in basis points
    uint256 public constant DEVIATION_THRESHOLD_BPS = 1500;

    constructor() {}

    function collect() external view override returns (bytes memory) {
        int256 price;
        uint256 updatedAt;

        try IChainlinkAggregator(PRICE_FEED).latestRoundData() returns (
            uint80, int256 answer, uint256, uint256 _updatedAt, uint80
        ) {
            price = answer;
            updatedAt = _updatedAt;
        } catch {
            price = 0;
            updatedAt = 0;
        }

        return abi.encode(CollectOutput({
            reportedPrice: price,
            updatedAt: updatedAt,
            blockNumber: block.number
        }));
    }

    function shouldRespond(
        bytes[] calldata data
    ) external pure override returns (bool, bytes memory) {
        if (data.length < 2) return (false, bytes(""));

        CollectOutput memory current = abi.decode(data[0], (CollectOutput));
        CollectOutput memory previous = abi.decode(data[1], (CollectOutput));

        // Skip if either price is zero (failed fetch)
        if (current.reportedPrice <= 0 || previous.reportedPrice <= 0) {
            return (false, bytes(""));
        }

        // Calculate absolute deviation
        int256 diff = current.reportedPrice - previous.reportedPrice;
        if (diff < 0) diff = -diff;

        // Check if deviation exceeds threshold (15%)
        uint256 absDiff = uint256(diff);
        uint256 absPrev = uint256(previous.reportedPrice > 0 ? previous.reportedPrice : -previous.reportedPrice);

        if (absPrev > 0 && (absDiff * 10000) / absPrev > DEVIATION_THRESHOLD_BPS) {
            return (true, bytes("Oracle price deviation detected"));
        }

        // Also check for stale oracle (not updated in 1 hour = 3600 seconds)
        if (current.updatedAt > 0 && previous.updatedAt > 0) {
            if (current.blockNumber > previous.blockNumber + 300 && current.updatedAt == previous.updatedAt) {
                return (true, bytes("Stale oracle detected"));
            }
        }

        return (false, bytes(""));
    }
}
