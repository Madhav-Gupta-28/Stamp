// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";

import {ITapeOutProcessor} from "../../src/ITapeOut.sol";
import {Pin} from "../../src/CircuitPin.sol";
import {PayoffCircuit} from "../../src/PayoffCircuit.sol";
import {Observation} from "../../src/Observation.sol";
import {Source, SourceKind} from "../../src/Types.sol";

/// @notice A processor that returns exactly the output bytes it was given, correctly ABI-encoded.
///         Used to drive `readNumerator` over the whole output domain without a fork.
contract EchoProcessor {
    bytes public out;

    function setOut(bytes memory o) external {
        out = o;
    }

    function eval(uint256, bytes calldata) external view returns (bytes memory) {
        return out;
    }

    function step(uint256, bytes calldata state, bytes calldata) external view returns (bytes memory, bytes memory) {
        return (state, out);
    }
}

contract Harness {
    function readNumerator(address p, uint256 id, Pin memory pin, bytes memory obs)
        external
        view
        returns (uint256, PayoffCircuit.Fault)
    {
        return PayoffCircuit.readNumerator(ITapeOutProcessor(p), id, pin, obs);
    }

    function pack(Source[] memory s, uint256[] memory v, uint32 nIn) external pure returns (bytes memory) {
        return Observation.pack(s, v, nIn);
    }
}

/// @notice TAP-02 section 5 is one sentence -- "bit `i` of a vector is bit `i mod 8` of byte
///         `floor(i / 8)`" -- and getting it backwards would silently change every payoff this
///         protocol settles. So both directions are tested against each other and against the
///         convention written out by hand.
contract BitsTest is Test {
    EchoProcessor proc;
    Harness h;

    function setUp() public {
        proc = new EchoProcessor();
        h = new Harness();
    }

    function _pin(uint32 nOut) internal view returns (Pin memory p) {
        p.nIn = 8;
        p.nOut = nOut;
        p.nLatch = 0;
        p.processorHash = address(proc).codehash;
    }

    function _src(uint8 bits) internal pure returns (Source memory) {
        return Source(SourceKind.AggregatorV3, bytes32(0), address(1), bits, 0, (1 << bits) - 1, 0);
    }

    // ---------------------------------------------------------------- reading a numerator

    /// @notice A circuit's output is a little-endian integer. Written out by hand so the
    ///         convention is pinned by something other than the implementation.
    function test_numerator_isLittleEndian() public {
        proc.setOut(hex"554b61"); // the real packing of 6,376,277 from the Observation suite
        (uint256 num, PayoffCircuit.Fault f) = h.readNumerator(address(proc), 1, _pin(24), hex"00");
        assertEq(uint256(f), uint256(PayoffCircuit.Fault.None));
        assertEq(num, 6_376_277);
        assertEq(num, 0x55 + (0x4b << 8) + (0x61 << 16), "bit i of byte j, LSB first");
    }

    /// @notice I-3 depends on this: the masking is what makes `num <= 2**nOut - 1`, and the
    ///         denominator bound at registration is only sound because of it.
    function testFuzz_numerator_neverExceedsItsDeclaredWidth(bytes8 raw, uint8 bits) public {
        uint32 nOut = uint32(bound(bits, 1, 64));
        uint256 width = (uint256(nOut) + 7) / 8;
        bytes memory out = new bytes(width);
        for (uint256 i; i < width; ++i) {
            out[i] = raw[i];
        }
        proc.setOut(out);
        (uint256 num, PayoffCircuit.Fault f) = h.readNumerator(address(proc), 1, _pin(nOut), hex"00");
        assertEq(uint256(f), uint256(PayoffCircuit.Fault.None));
        if (nOut < 256) {
            assertLe(num, (uint256(1) << nOut) - 1, "padding bits must be masked off");
        }
    }

    /// @notice A circuit that sets the padding bits of its last byte -- which TAP-02 says it
    ///         must not, but which this does not assume -- cannot inflate its own numerator.
    function test_numerator_ignoresPaddingBits() public {
        proc.setOut(hex"ff"); // 8 bits of ones, in a 4-bit output
        (uint256 num,) = h.readNumerator(address(proc), 1, _pin(4), hex"00");
        assertEq(num, 15, "only the low 4 bits count");
    }

    function test_numerator_refusesTheWrongOutputWidth() public {
        proc.setOut(hex"0102"); // two bytes where one was pinned
        (, PayoffCircuit.Fault f) = h.readNumerator(address(proc), 1, _pin(8), hex"00");
        assertEq(uint256(f), uint256(PayoffCircuit.Fault.BadEncoding));
    }

    function test_numerator_refusesTheWrongObservationWidth() public {
        proc.setOut(hex"01");
        Pin memory p = _pin(8);
        p.nIn = 24; // three bytes expected
        (, PayoffCircuit.Fault f) = h.readNumerator(address(proc), 1, p, hex"00");
        assertEq(uint256(f), uint256(PayoffCircuit.Fault.BadObservation), "I-6");
    }

    // ---------------------------------------------------------------- packing an observation

    /// @notice The round trip. Pack a value the way the vault will, then read it back the way
    ///         the circuit does, and require the integer to survive.
    function testFuzz_pack_roundTripsThroughTheCircuitsConvention(uint64 v, uint8 bits) public view {
        uint8 b = uint8(bound(bits, 1, 64));
        uint256 masked = b == 64 ? uint256(v) : uint256(v) & ((uint256(1) << b) - 1);

        Source[] memory srcs = new Source[](1);
        srcs[0] = _src(b);
        uint256[] memory vals = new uint256[](1);
        vals[0] = masked;

        bytes memory obs = h.pack(srcs, vals, b);
        assertEq(obs.length, (uint256(b) + 7) / 8, "exactly ceil(nIn/8)");

        // read it back exactly as PayoffCircuit._toUint does
        uint256 back;
        for (uint256 i = obs.length; i > 0; --i) {
            back = (back << 8) | uint256(uint8(obs[i - 1]));
        }
        if (b < 256) back &= (uint256(1) << b) - 1;
        assertEq(back, masked, "packing and reading are inverses");
    }

    /// @notice Two sources must not bleed into each other, at a boundary that is not byte
    ///         aligned -- which is where an off-by-one in the bit offset would hide.
    function testFuzz_pack_twoSourcesAtAnUnalignedBoundary(uint32 a, uint32 b) public view {
        uint8 bitsA = 12;
        uint8 bitsB = 20;
        uint256 va = a & 0xFFF;
        uint256 vb = b & 0xFFFFF;

        Source[] memory srcs = new Source[](2);
        srcs[0] = _src(bitsA);
        srcs[1] = _src(bitsB);
        uint256[] memory vals = new uint256[](2);
        vals[0] = va;
        vals[1] = vb;

        bytes memory obs = h.pack(srcs, vals, 32);
        uint256 word;
        for (uint256 i = obs.length; i > 0; --i) {
            word = (word << 8) | uint256(uint8(obs[i - 1]));
        }
        assertEq(word & 0xFFF, va, "source 0 occupies bits 0..11");
        assertEq((word >> 12) & 0xFFFFF, vb, "source 1 occupies bits 12..31");
    }

    function test_pack_truncatesAValueWiderThanDeclared() public view {
        Source[] memory srcs = new Source[](2);
        srcs[0] = _src(8);
        srcs[1] = _src(8);
        uint256[] memory vals = new uint256[](2);
        vals[0] = type(uint256).max;
        vals[1] = 0;
        bytes memory obs = h.pack(srcs, vals, 16);
        assertEq(obs, hex"ff00", "the overflow is dropped, never carried into the next field");
    }

    function test_pack_zeroIsAllZeroBytes() public view {
        Source[] memory srcs = new Source[](1);
        srcs[0] = _src(24);
        uint256[] memory vals = new uint256[](1);
        bytes memory obs = h.pack(srcs, vals, 24);
        assertEq(obs, hex"000000");
    }
}
