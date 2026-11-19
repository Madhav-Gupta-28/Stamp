// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";

import {ITapeOutProcessor, IBeacon} from "../../src/ITapeOut.sol";
import {CircuitPin, Pin} from "../../src/CircuitPin.sol";
import {PayoffCircuit} from "../../src/PayoffCircuit.sol";
import {Observation, IAggregatorV3} from "../../src/Observation.sol";
import {Source, SourceKind} from "../../src/Types.sol";
import {Instruments} from "../../src/Instrument.sol";

/// @notice Returns whatever bytes it is told to, for any selector, with no ABI encoding at all.
/// @dev The point of these tests is that a processor, a beacon or a feed is *untrusted code*.
///      `vm.mockCall` cannot express a hostile return, because it ABI-encodes what you give it.
///      This can: the payload is returned verbatim.
contract RawReturn {
    bytes internal payload;
    bool internal doRevert;

    function set(bytes memory p) external {
        payload = p;
        doRevert = false;
    }

    function setRevert() external {
        doRevert = true;
    }

    fallback() external {
        if (doRevert) revert("no");
        bytes memory p = payload;
        assembly {
            return(add(p, 32), mload(p))
        }
    }
}

/// @notice Harnesses, because a library reverts at the test's own call depth.
contract PinHarness {
    function intact(Pin memory pin, address processor, address beacon, uint256 id) external view returns (bool) {
        return CircuitPin.intact(pin, ITapeOutProcessor(processor), IBeacon(beacon), id);
    }
}

contract PayoffHarness {
    function readNumerator(address processor, uint256 id, Pin memory pin, bytes memory obs)
        external
        view
        returns (uint256, PayoffCircuit.Fault)
    {
        return PayoffCircuit.readNumerator(ITapeOutProcessor(processor), id, pin, obs);
    }

    function readNumeratorSequential(address p, uint256 id, Pin memory pin, bytes memory st, bytes memory obs)
        external
        view
        returns (uint256, bytes memory, PayoffCircuit.Fault)
    {
        return PayoffCircuit.readNumeratorSequential(ITapeOutProcessor(p), id, pin, st, obs);
    }
}

contract BeaconHarness {
    function beaconFromCode(address processor) external view returns (address) {
        return address(Instruments.beaconFromCode(processor));
    }

    function interpreterIsFrozen(address beacon) external view returns (bool) {
        return Instruments.interpreterIsFrozen(IBeacon(beacon));
    }
}

/// @notice Burns gas until it runs out, to prove the staticcall cap holds.
contract GasBurner {
    fallback() external {
        uint256 i;
        while (true) {
            i = i + 1;
            assembly {
                mstore(mul(i, 32), i)
            }
        }
    }
}

contract ObsHarness {
    function read(Source memory src, bytes memory proof, uint64 observeAt, uint32 window)
        external
        view
        returns (Observation.Reading memory, Observation.Fault)
    {
        return Observation.read(src, proof, observeAt, window);
    }

    function pack(Source[] memory srcs, uint256[] memory values, uint32 nIn) external pure returns (bytes memory) {
        return Observation.pack(srcs, values, nIn);
    }
}

contract HostileTest is Test {
    RawReturn processor;
    RawReturn beacon;
    RawReturn feed;
    PinHarness pinH;
    PayoffHarness payH;
    ObsHarness obsH;
    BeaconHarness beaconH;
    BeaconHarness frozenH;

    function setUp() public {
        processor = new RawReturn();
        beacon = new RawReturn();
        feed = new RawReturn();
        pinH = new PinHarness();
        payH = new PayoffHarness();
        obsH = new ObsHarness();
        beaconH = new BeaconHarness();
        frozenH = beaconH;
    }

    /// @dev A Pin whose three code hashes match the mocks, so `intact` gets past them and
    ///      reaches the calls -- which is the part under test.
    function _pin(uint32 nIn, uint32 nOut, uint32 nLatch) internal view returns (Pin memory p) {
        p = Pin({
            implementation: address(beacon), // any address with code
            netlistHash: keccak256(hex"00"),
            processorHash: address(processor).codehash,
            beaconHash: address(beacon).codehash,
            implHash: address(beacon).codehash,
            nIn: nIn,
            nOut: nOut,
            nLatch: nLatch,
            nGates: 1
        });
    }

    function _word(uint256 v) internal pure returns (bytes memory) {
        return abi.encodePacked(v);
    }

    // ================================================================== intact()

    /// @notice `intact` is documented as never reverting, because the settlement path has to be
    ///         able to branch on integrity rather than be blocked by it. A hostile beacon that
    ///         returns a 32-byte word with dirty high bytes must therefore produce `false`,
    ///         not a revert: `abi.decode(..., (address))` validates the top 12 bytes.
    function test_intact_survivesABeaconReturningADirtyAddress() public {
        Pin memory p = _pin(8, 8, 0);
        beacon.set(_word(type(uint256).max)); // not a clean address
        assertFalse(pinH.intact(p, address(processor), address(beacon), 1), "must answer, not revert");
    }

    /// @notice And a processor that returns a well-sized but malformed dynamic `bytes` -- the
    ///         right total length, an impossible offset -- must also produce `false`.
    function test_intact_survivesAProcessorReturningABadOffset() public {
        Pin memory p = _pin(8, 8, 0);
        beacon.set(abi.encode(address(beacon))); // a valid implementation answer
        // 96 bytes: offset = 0x40 (points past the length word), length 1, one byte of data.
        processor.set(abi.encodePacked(uint256(0x40), uint256(1), bytes32(0)));
        assertFalse(pinH.intact(p, address(processor), address(beacon), 1), "must answer, not revert");
    }

    /// @notice A processor whose netlist return is enormous must not be able to exhaust the
    ///         caller's gas through memory expansion inside a view the UI calls.
    function test_intact_survivesAHugeNetlistReturn() public {
        Pin memory p = _pin(8, 8, 0);
        beacon.set(abi.encode(address(beacon)));
        processor.set(abi.encodePacked(uint256(0x20), uint256(40_000), new bytes(40_000)));
        assertFalse(pinH.intact(p, address(processor), address(beacon), 1), "wrong hash, answered");
    }

    // ================================================================== readNumerator()

    /// @notice `readNumerator` must report a `Fault` rather than reverting, whatever the
    ///         processor returns, so that `observe` can fall back to the declared weight.
    function test_readNumerator_survivesABadOffset() public {
        Pin memory p = _pin(8, 8, 0);
        // Correct total length for a 1-byte dynamic bytes (64 + 32), impossible offset.
        processor.set(abi.encodePacked(uint256(0x40), uint256(1), bytes32(0)));
        (uint256 num, PayoffCircuit.Fault f) = payH.readNumerator(address(processor), 1, p, hex"00");
        assertEq(num, 0);
        assertTrue(f != PayoffCircuit.Fault.None, "must fault, not revert");
    }

    /// @notice A length word that disagrees with the data must fault, not revert.
    function test_readNumerator_survivesALyingLengthWord() public {
        Pin memory p = _pin(8, 8, 0);
        // offset 0x20, length claims 2**255, 32 bytes of data. Total length still 96.
        processor.set(abi.encodePacked(uint256(0x20), uint256(1) << 255, bytes32(0)));
        (, PayoffCircuit.Fault f) = payH.readNumerator(address(processor), 1, p, hex"00");
        assertTrue(f != PayoffCircuit.Fault.None, "must fault, not revert");
    }

    function test_readNumeratorSequential_survivesBadOffsets() public {
        Pin memory p = _pin(8, 8, 8);
        // Right total length for (bytes(1), bytes(1)) = 64 + 32+32 + 32+32 = 192, bad offsets.
        processor.set(
            abi.encodePacked(uint256(0xffff), uint256(0xffff), uint256(1), bytes32(0), uint256(1), bytes32(0))
        );
        (,, PayoffCircuit.Fault f) = payH.readNumeratorSequential(address(processor), 1, p, hex"00", hex"00");
        assertTrue(f != PayoffCircuit.Fault.None, "must fault, not revert");
    }

    // ================================================================== Observation

    /// @notice `decimals()` is `uint8` in the interface, so `abi.decode(..., (uint8))` reverts on
    ///         a word with dirty high bits. A hostile feed must produce a `Fault` instead.
    function test_observation_survivesAFeedReturningDirtyDecimals() public {
        Source memory src = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: address(feed),
            bits: 24,
            expo: -2,
            cap: (1 << 24) - 1,
            offset: 0
        });
        // A valid 160-byte round, then a dirty decimals() answer. Both come from `payload`,
        // so encode a round: the library calls getRoundData first, then decimals.
        feed.set(abi.encode(uint80(1), int256(1e8), uint256(1000), uint256(1000), uint80(1)));
        (, Observation.Fault f1) = obsH.read(src, abi.encode(uint256(1)), 1000, 60);
        // getRoundData succeeded; decimals() returned the same 160 bytes, which is the wrong
        // length, so this must be CallFailed rather than a revert.
        assertEq(uint256(f1), uint256(Observation.Fault.CallFailed), "wrong-length decimals");

        // Now the hostile case: a 32-byte word whose high bits are set.
        feed.set(_word(type(uint256).max));
        (, Observation.Fault f2) = obsH.read(src, abi.encode(uint256(1)), 1000, 60);
        assertTrue(f2 != Observation.Fault.None, "must fault, not revert");
    }

    /// @notice `pack` must refuse a mismatched shape cleanly rather than panicking on an
    ///         out-of-bounds array write.
    function test_pack_refusesMoreBitsThanTheCircuitHas() public {
        Source[] memory srcs = new Source[](2);
        srcs[0] = Source(SourceKind.AggregatorV3, bytes32(0), address(feed), 24, -2, 1, 0);
        srcs[1] = Source(SourceKind.AggregatorV3, bytes32(0), address(feed), 24, -2, 1, 0);
        uint256[] memory vals = new uint256[](2);
        vals[0] = type(uint256).max;
        vals[1] = type(uint256).max;
        vm.expectRevert("observation width");
        obsH.pack(srcs, vals, 24); // 48 bits declared, 24 claimed
    }

    function test_pack_refusesAValueCountMismatch() public {
        Source[] memory srcs = new Source[](2);
        srcs[0] = Source(SourceKind.AggregatorV3, bytes32(0), address(feed), 8, -2, 1, 0);
        srcs[1] = Source(SourceKind.AggregatorV3, bytes32(0), address(feed), 8, -2, 1, 0);
        uint256[] memory vals = new uint256[](1);
        vals[0] = 1;
        vm.expectRevert("observation values");
        obsH.pack(srcs, vals, 16);
    }

    /// @notice `decimals()` is a uint8, so 200 is a legal answer, and `10 ** 200` overflows a
    ///         uint256 and panics. A hostile feed must not be able to turn a settlement read
    ///         into a revert.
    function test_observation_survivesAFeedClaimingAbsurdDecimals() public {
        Source memory src = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: address(feed),
            bits: 24,
            expo: 0,
            cap: (1 << 24) - 1,
            offset: 0
        });
        // getRoundData must answer validly first; `payload` serves both calls, so use a feed
        // that returns 5 words for the round and rely on decimals() getting the same 160 bytes
        // (wrong length -> CallFailed). The pure overflow case is forced directly below.
        RawReturn hostile = new RawReturn();
        hostile.set(abi.encode(uint80(1), int256(1e8), uint256(1000), uint256(1000), uint80(1)));
        src.feed = address(hostile);

        // Now make decimals() answer 200 while getRoundData still answers correctly.
        vm.mockCall(address(hostile), abi.encodeWithSignature("decimals()"), abi.encode(uint8(200)));
        (, Observation.Fault f) = obsH.read(src, abi.encode(uint256(1)), 1000, 60);
        assertEq(uint256(f), uint256(Observation.Fault.BadDecimals), "bounded, not overflowed");
    }

    // ================================================================== beaconFromCode

    /// @notice A contract long enough, with PUSH32 at byte 23, but whose immediate is not a
    ///         clean address. Refused rather than truncated to 20 bytes.
    function test_beaconFromCode_refusesADirtyImmediate() public {
        // 56 bytes: 23 filler, 0x7f, then 32 bytes with the top byte set.
        bytes memory code = new bytes(56);
        code[23] = 0x7f;
        code[24] = 0x01; // the most significant byte of the immediate
        address fake = address(0xF00D);
        vm.etch(fake, code);
        vm.expectRevert(abi.encodeWithSelector(Instruments.NotABeaconProxy.selector, fake));
        beaconH.beaconFromCode(fake);
    }

    /// @notice And one whose derived beacon address has no code.
    function test_beaconFromCode_refusesABeaconWithNoCode() public {
        bytes memory code = new bytes(56);
        code[23] = 0x7f;
        code[55] = 0x42; // beacon = 0x...42, which has no code
        address fake = address(0xBEEF1);
        vm.etch(fake, code);
        vm.expectRevert(abi.encodeWithSelector(Instruments.NotABeaconProxy.selector, fake));
        beaconH.beaconFromCode(fake);
    }

    /// @notice Exactly at the minimum length, with a real beacon, it works -- so the bound is
    ///         `>= 56` and not an accidental `> 56`.
    function test_beaconFromCode_acceptsTheMinimumLength() public {
        bytes memory code = new bytes(56);
        code[23] = 0x7f;
        // put `beacon`'s address in the low 20 bytes of the immediate, bytes 36..55
        bytes20 target = bytes20(address(beacon));
        for (uint256 i; i < 20; ++i) {
            code[36 + i] = target[i];
        }
        address fake = address(0xBEEF2);
        vm.etch(fake, code);
        assertEq(address(beaconH.beaconFromCode(fake)), address(beacon));
    }

    // ================================================================== the gas cap

    /// @notice A pathological netlist must be bounded by the library's own cap rather than by
    ///         the block, so that a settlement transaction fails cleanly instead of running out.
    function test_gasCap_boundsARunawayProcessor() public {
        Pin memory p = _pin(8, 8, 0);
        GasBurner burner = new GasBurner();
        p.processorHash = address(burner).codehash;
        uint256 before = gasleft();
        (, PayoffCircuit.Fault f) = payH.readNumerator(address(burner), 1, p, hex"00");
        uint256 used = before - gasleft();
        assertEq(uint256(f), uint256(PayoffCircuit.Fault.CallFailed), "caught, not propagated");
        assertLt(used, 35_000_000, "bounded near the 30M cap, not unbounded");
    }

    /// @notice The kind registration refuses is also refused here, so the two gates cannot drift
    ///         apart when step 11 removes one of them.
    function test_observation_refusesDataStreamsUntilImplemented() public view {
        Source memory src = Source({
            kind: SourceKind.DataStreamsV3,
            feedId: keccak256("NVDA/USD"),
            feed: address(0),
            bits: 24,
            expo: -2,
            cap: (1 << 24) - 1,
            offset: 0
        });
        (, Observation.Fault f) = obsH.read(src, hex"", 1000, 60);
        assertEq(uint256(f), uint256(Observation.Fault.KindUnsupported));
    }

    /// @notice A beacon whose code is not the audited 619 bytes cannot claim to be frozen, even
    ///         if it answers `owner() == 0`. Both conditions are required, not either.
    function test_interpreterIsFrozen_needsTheAuditedCodeAndAZeroOwner() public {
        beacon.set(abi.encode(address(0))); // owner() == 0, but the code is this mock's
        assertFalse(frozenH.interpreterIsFrozen(address(beacon)), "a zero owner alone is not enough");
    }
}
