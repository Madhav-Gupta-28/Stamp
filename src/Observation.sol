// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Decode} from "./Decode.sol";
import {Source, SourceKind} from "./Types.sol";

interface IAggregatorV3 {
    function decimals() external view returns (uint8);
    function getRoundData(uint80 roundId)
        external
        view
        returns (uint80 roundId_, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound);
}

/// @notice Turns a declared observation source into the bits a payoff circuit consumes.
///
/// @dev `read`, `pack` and `distance` are `public`, not `internal`, so this library is **deployed
///      once and linked by address** rather than copied into every caller. That is not a style
///      choice: inlined into `StampSeries` it put `SeriesDeployer`, which carries the series'
///      creation code, past the EIP-170 limit. The functions are pure or view over memory
///      arguments, so reaching them by DELEGATECALL changes nothing about what they can do.
///
/// Three rules govern everything here, and all three exist because of a measurement rather
/// than a preference:
///
///  1. **No path that reads a feed reverts.** `read` returns a `Fault` for every failure, so a
///     settlement can branch on a bad observation and fall back to the instrument's declared
///     weight instead of being blocked by it. Same discipline as `CircuitPin.intact` and
///     `PayoffCircuit`.
///
///     The one exception is deliberate and is `pack`, which `require`s that the sources' widths
///     sum to the circuit's input width. That is not a condition a settler can cause: the sum is
///     checked against `pin.nIn` at registration (`Instrument.ObservationWidthMismatch`), and
///     every `cap` is bounded by its own `bits`, so no registered instrument can reach it. A
///     `Fault` there would be a fault nobody could ever act on, whereas a revert on an
///     impossible shape is an assertion -- and it fires before a single bit is written, so a
///     mismatched instrument refuses cleanly instead of panicking out of bounds.
///  2. **The settler names the observation, and this library checks it.** For a push feed the
///     settler supplies a round id; for a pull feed, a signed report. Either way the observation
///     is only accepted if its own timestamp is close enough to the instrument's `observeAt`,
///     and a challenger can replace it with one that is strictly closer. That makes the choice
///     objective -- there is nothing for anyone to decide.
///  3. **A non-positive answer is never cast to unsigned.** This is the single most common way a
///     Chainlink integration goes catastrophically wrong, and on this feed it is not theoretical:
///     `getRoundData` for a round that does not exist returns all zeros rather than reverting
///     (verified on X Layer), so a caller that only checks for a revert reads a price of 0.
library Observation {
    /// @dev The largest power of ten that fits in a uint256: 10**77 < 2**256 < 10**78.
    uint256 internal constant MAX_POW10 = 77;

    /// @notice The scaled, clamped integer handed to the circuit, and the time it speaks for.
    struct Reading {
        uint256 value;
        uint64 timestamp;
    }

    enum Fault {
        None,
        BadProof, // the settler's proof was not the shape this source kind needs
        CallFailed, // the feed reverted, or returned something that was not the ABI shape
        NoAnswer, // the round does not exist: updatedAt == 0
        NotPositive, // answer <= 0
        OutsideWindow, // |updatedAt - observeAt| > window
        BadDecimals, // decimals() + expo < 0, so the scaling would be a multiplication
        KindUnsupported // see the note on DataStreamsV3 below
    }

    /// @notice Read one source, and say in a `Fault` why not if it cannot be read.
    /// @param proof For `AggregatorV3`, `abi.encode(uint80 roundId)`. For `DataStreamsV3`, the
    ///        signed report -- not yet implemented, see `KindUnsupported`.
    /// @param window The half-width, in seconds, of the interval around `observeAt` in which an
    ///        observation is acceptable. The window is **two-sided**: a reading from just before
    ///        `observeAt` is as good an estimate of the price at `observeAt` as one from just
    ///        after, and "closest to observeAt" is the objective rule a challenge can enforce.
    function read(Source memory src, bytes memory proof, uint64 observeAt, uint32 window)
        public
        view
        returns (Reading memory r, Fault fault)
    {
        if (src.kind == SourceKind.DataStreamsV3) {
            // Step 11 of the build order. Registration refuses this kind until then, so no
            // series can reach settlement with one; this branch is the belt to that braces.
            return (r, Fault.KindUnsupported);
        }

        (uint256 answer, uint64 ts, Fault f) = _round(src.feed, proof, observeAt, window);
        if (f != Fault.None) return (r, f);

        (uint256 value, Fault g) = _scale(src, answer);
        if (g != Fault.None) return (r, g);

        return (Reading({value: value, timestamp: ts}), Fault.None);
    }

    /// @dev Fetch the round the settler named, and establish everything about it that the
    ///      scaling is then allowed to assume: it exists, its answer is strictly positive, and
    ///      it speaks for an instant close enough to `observeAt`.
    function _round(address feed, bytes memory proof, uint64 observeAt, uint32 window)
        private
        view
        returns (uint256 answerAbs, uint64 ts, Fault fault)
    {
        if (proof.length != 32) return (0, 0, Fault.BadProof);
        // `proof` is exactly 32 bytes, so bytes32 takes all of it and the uint256 cast is a
        // reinterpretation rather than a truncation. `roundId` is then bound-checked.
        // forge-lint: disable-start(unsafe-typecast)
        uint256 raw = uint256(bytes32(proof));
        if (raw > type(uint80).max) return (0, 0, Fault.BadProof);
        uint80 roundId = uint80(raw);
        // forge-lint: disable-end(unsafe-typecast)

        (bool ok, bytes memory ret) = feed.staticcall(abi.encodeCall(IAggregatorV3.getRoundData, (roundId)));
        if (!ok) return (0, 0, Fault.CallFailed);
        // Five static words, strictly. `uint80` and `int256` members of a tuple are decoded by
        // `abi.decode` with validation that reverts on a dirty word, so this reads raw.
        (bool decoded, uint256[5] memory w) = Decode.asWords(ret, 5);
        if (!decoded) return (0, 0, Fault.CallFailed);
        uint256 answerRaw = w[1];
        uint256 updatedAt = w[3];

        // A round that does not exist answers with zeros. Verified on the live BTC/USD feed:
        // getRoundData(latestRound + 5) returns 160 bytes of zero and does not revert, so a
        // caller that only checks for a revert would settle against a price of 0.
        if (updatedAt == 0 || updatedAt > type(uint64).max) return (0, 0, Fault.NoAnswer);
        // `answer` is int256 on the wire. Non-positive means the sign bit is set or the word is
        // zero, and in neither case is there a price. This is the only place the sign is read,
        // and it is read without ever casting a negative value to unsigned.
        if (answerRaw == 0 || answerRaw >> 255 == 1) return (0, 0, Fault.NotPositive);

        // bound-checked immediately above
        // forge-lint: disable-start(unsafe-typecast)
        ts = uint64(updatedAt);
        // forge-lint: disable-end(unsafe-typecast)
        answerAbs = answerRaw;

        if (distance(ts, observeAt) > window) return (0, 0, Fault.OutsideWindow);
        return (answerAbs, ts, Fault.None);
    }

    /// @dev Scale a positive answer by the instrument's declared exponent and clamp it.
    function _scale(Source memory src, uint256 answerAbs) private view returns (uint256, Fault) {
        (bool ok, bytes memory ret) = src.feed.staticcall(abi.encodeCall(IAggregatorV3.decimals, ()));
        if (!ok) return (0, Fault.CallFailed);
        (bool decoded, uint8 dec) = Decode.asUint8(ret);
        if (!decoded) return (0, Fault.CallFailed);

        // `expo` is in [-18, 0] by registration rule 7, so this is always a division and never
        // a multiplication: a positive exponent is refused at registration precisely so that no
        // multiplication by an attacker-influenced price ever happens here.
        //
        // The upper bound is the other half, and it is not theoretical. `decimals()` is a
        // `uint8`, so a hostile feed may legally answer 200, and `10 ** 200` overflows a
        // uint256 and reverts with a panic -- which would break the contract that this library
        // always reports rather than reverts. 10**77 is the largest power of ten that fits.
        int256 shift = int256(uint256(dec)) + src.expo;
        if (shift < 0 || shift > int256(MAX_POW10)) return (0, Fault.BadDecimals);

        // forge-lint: disable-start(unsafe-typecast)
        uint256 value = answerAbs / (10 ** uint256(shift));
        // forge-lint: disable-end(unsafe-typecast)
        if (value > src.cap) value = src.cap; // clamp, never revert
        return (value, Fault.None);
    }

    /// @notice |a - b|, for comparing how close two observations are to the appointed instant.
    function distance(uint64 a, uint64 b) public pure returns (uint64) {
        return a >= b ? a - b : b - a;
    }

    /// @notice Pack the readings into the circuit's input bits, LSB-first, in declaration order.
    /// @dev TAP-02 section 5: bit `i` of a vector is bit `i mod 8` of byte `floor(i / 8)`, and
    ///      outputs are exactly `ceil(n / 8)` bytes with the unused high bits zero. The contracts
    ///      read inputs leniently and will not reject a wrong length, so this produces exactly
    ///      `ceil(nIn / 8)` bytes and `PayoffCircuit` asserts that width again at the call site.
    ///      Invariant I-6.
    function pack(Source[] memory srcs, uint256[] memory values, uint32 nIn) internal pure returns (bytes memory obs) {
        // Validate the shape BEFORE writing a single bit. Packing first and checking afterwards
        // turns a mismatched instrument into an out-of-bounds panic instead of a clean refusal.
        require(srcs.length == values.length, "observation values");
        uint256 total;
        for (uint256 i; i < srcs.length; ++i) {
            total += srcs[i].bits;
        }
        require(total == nIn, "observation width");

        obs = new bytes((uint256(nIn) + 7) >> 3);
        uint256 offset;
        for (uint256 i; i < srcs.length; ++i) {
            uint256 bits = srcs[i].bits;
            uint256 v = values[i];
            for (uint256 j; j < bits; ++j) {
                if ((v >> j) & 1 == 1) {
                    uint256 bit = offset + j;
                    // `1 << (bit & 7)` is the LSB-first bit position within the byte, which is
                    // what TAP-02 section 5 specifies; the operands are not transposed.
                    // forge-lint: disable-start(incorrect-shift)
                    obs[bit >> 3] |= bytes1(uint8(1 << (bit & 7)));
                    // forge-lint: disable-end(incorrect-shift)
                }
            }
            offset += bits;
        }
    }
}
