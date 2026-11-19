// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

// The data an instrument is made of. Kept in their own file so that `Instrument.sol` and
// `Observation.sol` can both see them without importing each other.

/// @notice Where an observation comes from.
enum SourceKind {
    DataStreamsV3, // a Chainlink Data Streams report, verified by Chainlink's own proxy
    AggregatorV3 // a Chainlink push feed, read with latestRoundData()
}

/// @notice Where the denominator of the payoff comes from.
enum DenomKind {
    Constant, // the author fixes the value of `num` that means "all to senior"
    Source // one of the instrument's own observations
}

/// @notice One observation the instrument consumes.
/// @dev `bits` of the circuit's input are filled from this source, LSB-first, in declaration
///      order. `expo` shifts the decimal point before truncation to an integer, and `cap` clamps
///      the result. Both are the author's declaration and neither can change afterwards.
struct Source {
    SourceKind kind;
    bytes32 feedId; // DataStreamsV3: the stream id.  AggregatorV3: 0
    address feed; // AggregatorV3: the proxy.        DataStreamsV3: 0
    uint8 bits;
    int8 expo; // in [-18, 0]: a division, so it can never overflow
    uint256 cap; // <= 2**bits - 1
    /// @dev Seconds from `observeAt` at which THIS source is appointed to be read. Zero means
    ///      the settlement instant itself, which is every single-observation instrument. A
    ///      negative offset appoints an earlier instant, which is how an instrument declares a
    ///      **path**: four sources on the same feed at -18h, -12h, -6h and 0 are four points on
    ///      it, and a circuit over those four inputs is a barrier, an average or a range count
    ///      -- combinationally, with no latch and no monitor. See ARCHITECTURE.md section 6.6.
    ///
    ///      Registration refuses an offset that reaches back before the instrument existed,
    ///      because an author who could observe the past could pick a path whose outcome they
    ///      already knew.
    int32 offset;
}

/// @notice The complete, immutable terms of one instrument.
/// @dev The beacon is deliberately NOT a field: it is derived from the processor's own code, so
///      an author cannot name the wrong one. See `beaconFromCode`.
struct Instrument {
    address processor; // a TapeOut processor; factory.isCPU(processor) must be true
    uint256 circuitId;
    Source[] sources; // 1 .. MAX_SOURCES, packed LSB-first in this order
    DenomKind denomKind;
    uint64 denomConst; // Constant: the value of `num` that means "all to senior"
    uint8 denomSource; // Source:   index into sources
    uint64 observeAt; // the instant the instrument observes
    uint32 window; // a report's timestamp must land in [observeAt, observeAt + window]
    uint32 fallbackDelay; // after observeAt + this, settleFallback() opens
    uint256 fallbackW; // the weight used if no valid observation is ever made; <= ONE
    uint16 authorFeeBps; // <= MAX_AUTHOR_FEE_BPS, taken on mint, paid to ownerOf(circuitId)
}
