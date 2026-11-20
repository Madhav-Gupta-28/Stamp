// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Decode} from "./Decode.sol";
import {ITapeOutProcessor, IBeacon} from "./ITapeOut.sol";
import {CircuitPin, Pin} from "./CircuitPin.sol";
import {IAggregatorV3} from "./Observation.sol";
import {PayoffCircuit} from "./PayoffCircuit.sol";
import {DenomKind, Instrument, Source, SourceKind} from "./Types.sol";

// Mirrors TapeOut's own ABI, so the name is not ours to change.
// forge-lint: disable-start(mixed-case-function)
interface ITapeOutFactory {
    function isCPU(address) external view returns (bool);
}
// forge-lint: disable-end(mixed-case-function)

interface IOwnable {
    function owner() external view returns (address);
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
    /// @dev No real price feed reports more than 18 decimals. Enforced here so an absurd answer
    ///      stops an instrument being created, rather than surfacing at settlement.
    uint8 internal constant MAX_FEED_DECIMALS = 18;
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
    error BadOffset(uint256 index, int32 offset);
    error OverlappingInstants(uint256 i, uint256 j, uint256 gap, uint32 window);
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
    error FeedDecimalsUnusable(uint256 index, uint256 decimals);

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

    /// @dev Reverts if the feed cannot answer at all, which is the right behaviour at
    ///      registration: an unusable feed should stop an instrument being created.
    function _feedDecimals(address feed, uint256 index) private view returns (uint256) {
        (bool ok, bytes memory ret) = feed.staticcall(abi.encodeCall(IAggregatorV3.decimals, ()));
        if (!ok) revert BadSource(index);
        (bool decoded, uint8 dec) = Decode.asUint8(ret);
        if (!decoded) revert BadSource(index);
        return dec;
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
        if (!ok) return false;
        (bool decoded, address owner_) = Decode.asAddress(ret);
        return decoded && owner_ == address(0);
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

            // 4b. this source's appointed instant is in the future, and not before now.
            //
            // `offset` lets an instrument declare a PATH: several sources on one feed at
            // different instants, which is what makes a barrier, an average or a range count
            // expressible without a latch and without anything monitoring the price
            // (ARCHITECTURE.md section 6.6).
            //
            // Both bounds are load-bearing and neither is stylistic:
            //
            //   offset > 0 would appoint an instant AFTER settlement opens, so the reading
            //   could not exist when `observe` first becomes callable.
            //
            //   observeAt + offset < now would let the author appoint an instant in the PAST.
            //   That is the dangerous one: the author would be choosing a path whose outcome
            //   they already knew, which turns "neither side can change the terms" into
            //   "one side picked a term after seeing the answer". Registration runs at
            //   creation, so `block.timestamp` here IS the instrument's birth, and this single
            //   comparison closes it.
            if (s.offset > 0) revert BadOffset(i, s.offset);
            if (int256(uint256(ins.observeAt)) + s.offset < int256(block.timestamp)) {
                revert BadOffset(i, s.offset);
            }
            if (s.kind == SourceKind.DataStreamsV3) {
                if (s.feedId == bytes32(0) || s.feed != address(0)) revert BadSource(i);
                revert DataStreamsNotYetSupported(i);
            } else {
                if (s.feed == address(0) || s.feed.code.length == 0 || s.feedId != bytes32(0)) revert BadSource(i);
                // A feed that reports an absurd number of decimals makes the scaling in
                // `Observation._scale` a division by an enormous power of ten, or an overflow.
                // `decimals()` is a uint8, so 200 is a legal answer. Refuse it here, where the
                // author finds out, rather than at settlement, where a holder does.
                uint256 dec = _feedDecimals(s.feed, i);
                if (dec > MAX_FEED_DECIMALS || int256(dec) + s.expo < 0) {
                    revert FeedDecimalsUnusable(i, dec);
                }
            }
            declared += s.bits;
        }
        if (declared != pin.nIn) revert ObservationWidthMismatch(declared, pin.nIn);

        // 4c. two appointed instants on the SAME source must not be reachable by one reading.
        //
        // Each source accepts a round within `window` of its own instant, so if two instants on
        // the same feed are closer together than `2 * window` there is a round that satisfies
        // both -- and a settler can answer several points of a declared path with ONE reading.
        // The readings are all genuine, which is what makes it plausible: `min(path)` simply
        // collapses to fewer samples than the terms advertise, and a barrier that should have
        // knocked out may not.
        //
        // The drift rule would expose it (a collapsed path is badly placed, so a challenger can
        // replace it with the honest one), but that makes the distinctness of a path depend on
        // somebody watching. Here it is structural: a path of n points is n readings or the
        // instrument does not exist. Verified by
        // `test_ATTACK_aSingleRoundCannotServeTwoPointsOfAPath`.
        //
        // Different feeds at the same instant are untouched -- that is an ordinary spread.
        for (uint256 i; i < n; ++i) {
            for (uint256 j = i + 1; j < n; ++j) {
                if (ins.sources[i].feed != ins.sources[j].feed) continue;
                if (ins.sources[i].feedId != ins.sources[j].feedId) continue;
                uint256 gap = ins.sources[i].offset >= ins.sources[j].offset
                    ? uint256(int256(ins.sources[i].offset) - int256(ins.sources[j].offset))
                    : uint256(int256(ins.sources[j].offset) - int256(ins.sources[i].offset));
                if (gap <= 2 * uint256(ins.window)) {
                    revert OverlappingInstants(i, j, gap, ins.window);
                }
            }
        }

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
