// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {ITapeOutProcessor, IBeacon} from "./ITapeOut.sol";
import {CircuitPin, Pin} from "./CircuitPin.sol";
import {PayoffCircuit} from "./PayoffCircuit.sol";

// Mirrors TapeOut's own ABI, so the name is not ours to change.
// forge-lint: disable-start(mixed-case-function)
interface ITapeOutFactory {
    function isCPU(address) external view returns (bool);
}
// forge-lint: disable-end(mixed-case-function)

interface IOwnable {
    function owner() external view returns (address);
}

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

/// @notice Validation of an instrument's terms, run exactly once, at registration.
///
/// Nothing here is a review of what the payoff means. These rules establish only that the
/// instrument is well-formed and that its circuit can be read at all, so that a malformed
/// instrument fails before money is in rather than at settlement when money is already in.
/// Whether the payoff is a good idea is the buyer's judgement, and the netlist is public.
library Instruments {
    uint256 internal constant ONE = PayoffCircuit.ONE;
    uint256 internal constant BPS = 10_000;

    uint256 internal constant MAX_SOURCES = 4;
    uint256 internal constant MAX_AUTHOR_FEE_BPS = 50; // 0.50%
    uint256 internal constant MAX_OUT_BITS = 64;
    uint256 internal constant MAX_LATCH_BITS = 2048;
    uint256 internal constant MIN_WINDOW = 60;
    uint256 internal constant MAX_WINDOW = 1 days;
    uint256 internal constant MIN_FALLBACK_SLACK = 1 hours;

    /// @dev Byte 23 of a TapeOut processor proxy is PUSH32 and its immediate holds the beacon.
    uint256 internal constant BEACON_IMMEDIATE_OFFSET = 24;
    uint256 internal constant MIN_PROXY_CODE_LEN = BEACON_IMMEDIATE_OFFSET + 32;

    /// @dev The beacon this protocol was written against, whose 619 bytes expose exactly
    ///      upgradeTo, implementation, renounceOwnership, owner and transferOwnership, and whose
    ///      body contains no DELEGATECALL, CALL, CREATE or SELFDESTRUCT. Used ONLY to decide
    ///      whether `frozen` can be claimed -- never to accept or reject an instrument. A code
    ///      hash that gates admission is the mistake ARCHITECTURE.md section 3.8 documents.
    bytes32 internal constant AUDITED_BEACON_CODEHASH =
        0xc7cc9854e1465f48d6d8d6d220c04efa6509939832930be4b04ee7fe86575362;

    error NotATapeOutProcessor(address processor);
    error NotABeaconProxy(address processor);
    error BadSourceCount(uint256 n);
    error BadSource(uint256 index);
    error ObservationWidthMismatch(uint256 declared, uint256 nIn);
    error BadOutputWidth(uint256 nOut);
    error BadDenominator();
    error ObserveAtInThePast(uint64 observeAt);
    error BadWindow(uint32 window);
    error BadFallbackDelay(uint32 fallbackDelay);
    error BadFallback(uint256 fallbackW);
    error FeeTooHigh(uint16 bps);
    error StateTooLarge(uint32 nLatch);
    error CircuitDoesNotEvaluate(PayoffCircuit.Fault fault);
    /// @dev Temporary, and removed by build-order step 11. `Observation` cannot yet verify a
    ///      Data Streams report, so a series declaring one could never settle normally and would
    ///      always take the fallback. Refusing registration is safer than accepting a trap.
    error DataStreamsNotYetSupported(uint256 index);

    /// @notice The instrument's identity. Two series with the same terms over the same collateral
    ///         are the same series, because a series IS its terms.
    /// @dev Plain abi.encode plus keccak256. The assembly alternative saves a little gas in a
    ///      path that runs once per series, and the terms of a financial instrument are not the
    ///      place to trade legibility for that.
    function hash(Instrument memory ins) internal pure returns (bytes32) {
        // forge-lint: disable-start(asm-keccak256)
        return keccak256(abi.encode(ins));
        // forge-lint: disable-end(asm-keccak256)
    }

    /// @notice Recover the beacon a processor will actually delegate to, from its code.
    /// @dev The beacon address is a PUSH32 immediate in the proxy's runtime code, not a storage
    ///      slot: an opcode census of the 295-byte proxy finds one STATICCALL, one DELEGATECALL
    ///      and no SSTORE or SLOAD at all. So it cannot be rewritten by anyone, ever, and reading
    ///      it from code is strictly better than trusting a field the author supplies.
    ///
    ///      This parses a structure rather than matching a code hash. That distinction is the
    ///      whole of ARCHITECTURE.md section 3.8: the executable prefix is byte-identical across
    ///      all 430 processors while the full code hash is not, because the metadata trailer
    ///      changes whenever TapeOut recompiles. A hash would have orphaned 43 of them.
    function beaconFromCode(address processor) internal view returns (IBeacon) {
        if (processor.code.length < MIN_PROXY_CODE_LEN) revert NotABeaconProxy(processor);

        bytes memory buf = new bytes(64);
        assembly ("memory-safe") {
            // byte 23 must be PUSH32, and bytes 24..55 are its immediate
            extcodecopy(processor, add(buf, 32), sub(BEACON_IMMEDIATE_OFFSET, 1), 33)
        }
        if (uint8(buf[0]) != 0x7f) revert NotABeaconProxy(processor);

        uint256 v;
        for (uint256 i = 1; i <= 32; ++i) {
            v = (v << 8) | uint256(uint8(buf[i]));
        }
        if (v >> 160 != 0) revert NotABeaconProxy(processor); // the high 12 bytes must be zero
        // forge-lint: disable-next-line(unsafe-typecast)
        address beacon = address(uint160(v));
        if (beacon.code.length == 0) revert NotABeaconProxy(processor);
        return IBeacon(beacon);
    }

    /// @notice True only if the interpreter behind this beacon can never be replaced.
    /// @dev Both conditions are required. `owner() == 0` alone proves nothing about an unknown
    ///      beacon, which could have any number of other upgrade paths; the code hash is what
    ///      makes "upgradeTo is the only way in, and it is onlyOwner" a statement about this
    ///      specific 619 bytes.
    ///
    ///      This is recorded, never enforced. An instrument on a beacon that still has an owner
    ///      is perfectly safe -- the Pin detects any change and the series falls back -- it just
    ///      cannot claim the stronger property. Buyers see the flag before they buy.
    function interpreterIsFrozen(IBeacon beacon) internal view returns (bool) {
        if (address(beacon).codehash != AUDITED_BEACON_CODEHASH) return false;
        (bool ok, bytes memory ret) = address(beacon).staticcall(abi.encodeCall(IOwnable.owner, ()));
        if (!ok || ret.length != 32) return false;
        return abi.decode(ret, (address)) == address(0);
    }

    /// @notice Check an instrument's terms and snapshot its circuit. Reverts on anything
    ///         malformed; returns the Pin, the beacon and whether the interpreter is frozen.
    function validate(Instrument memory ins, ITapeOutFactory factory)
        internal
        view
        returns (Pin memory pin, IBeacon beacon, bool frozen)
    {
        // 1. the processor is one the TapeOut factory created
        if (!factory.isCPU(ins.processor)) revert NotATapeOutProcessor(ins.processor);

        // 2. and its beacon comes from its own code, not from the author
        beacon = beaconFromCode(ins.processor);
        frozen = interpreterIsFrozen(beacon);

        // 3. the circuit exists and has a netlist; CircuitPin reverts if not
        pin = CircuitPin.take(ITapeOutProcessor(ins.processor), beacon, ins.circuitId);

        // 4. the sources fill the circuit's inputs exactly
        uint256 n = ins.sources.length;
        if (n == 0 || n > MAX_SOURCES) revert BadSourceCount(n);
        uint256 declared;
        for (uint256 i; i < n; ++i) {
            Source memory s = ins.sources[i];
            if (s.bits == 0 || s.bits > 64) revert BadSource(i);
            if (s.expo > 0 || s.expo < -18) revert BadSource(i);
            if (s.cap == 0 || s.cap > (uint256(1) << s.bits) - 1) revert BadSource(i);
            if (s.kind == SourceKind.DataStreamsV3) {
                if (s.feedId == bytes32(0) || s.feed != address(0)) revert BadSource(i);
                revert DataStreamsNotYetSupported(i);
            } else {
                if (s.feed == address(0) || s.feed.code.length == 0 || s.feedId != bytes32(0)) revert BadSource(i);
            }
            declared += s.bits;
        }
        if (declared != pin.nIn) revert ObservationWidthMismatch(declared, pin.nIn);

        // 5. the output is a numerator this vault can hold
        if (pin.nOut == 0 || pin.nOut > MAX_OUT_BITS) revert BadOutputWidth(pin.nOut);

        // 6. the denominator resolves, and can never be zero by construction
        if (ins.denomKind == DenomKind.Constant) {
            if (ins.denomConst == 0) revert BadDenominator();
            if (pin.nOut < 64 && ins.denomConst > (uint64(1) << pin.nOut) - 1) revert BadDenominator();
        } else {
            if (ins.denomSource >= n) revert BadDenominator();
            // a source clamped to zero would make every settlement a fallback
            if (ins.sources[ins.denomSource].cap == 0) revert BadDenominator();
        }

        // 7. the schedule is in the future and leaves room to settle before the fallback opens
        if (ins.observeAt <= block.timestamp) revert ObserveAtInThePast(ins.observeAt);
        if (ins.window < MIN_WINDOW || ins.window > MAX_WINDOW) revert BadWindow(ins.window);
        if (uint256(ins.fallbackDelay) < uint256(ins.window) + MIN_FALLBACK_SLACK) {
            revert BadFallbackDelay(ins.fallbackDelay);
        }

        // 8. the declared fallback is inside the envelope, and the fee is bounded
        if (ins.fallbackW > ONE) revert BadFallback(ins.fallbackW);
        if (ins.authorFeeBps > MAX_AUTHOR_FEE_BPS) revert FeeTooHigh(ins.authorFeeBps);

        // 9. the state fits
        if (pin.nLatch > MAX_LATCH_BITS) revert StateTooLarge(pin.nLatch);

        // 10. a combinational circuit must actually evaluate. A circuit that cannot be read
        //     should fail here, with no money in it, rather than at settlement with money in it.
        if (pin.nLatch == 0) {
            bytes memory zero = new bytes((uint256(pin.nIn) + 7) >> 3);
            (, PayoffCircuit.Fault fault) =
                PayoffCircuit.readNumerator(ITapeOutProcessor(ins.processor), ins.circuitId, pin, zero);
            if (fault != PayoffCircuit.Fault.None) revert CircuitDoesNotEvaluate(fault);
        }
    }
}
