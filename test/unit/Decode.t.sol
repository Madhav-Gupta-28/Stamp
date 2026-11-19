// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {Decode} from "../../src/Decode.sol";

/// @notice `Decode` replaces `abi.decode` on every untrusted return in this protocol, so its
///         agreement with the real ABI is load-bearing in both directions: it must accept
///         everything a well-behaved contract returns, and refuse everything else without
///         reverting. The accepting half is checked against `abi.encode` itself rather than
///         against a layout written from memory -- an earlier hand-derived offset in
///         `asTwoBytes` was wrong by exactly one word, and only a mainnet test caught it.
contract DecodeTest is Test {
    // ---------------------------------------------------------------- it accepts the real thing

    function testFuzz_asWord_acceptsAnyWord(uint256 v) public pure {
        (bool ok, uint256 got) = Decode.asWord(abi.encode(v));
        assertTrue(ok);
        assertEq(got, v);
    }

    function testFuzz_asAddress_acceptsAnyAddress(address a) public pure {
        (bool ok, address got) = Decode.asAddress(abi.encode(a));
        assertTrue(ok);
        assertEq(got, a);
    }

    function testFuzz_asUint8_acceptsAnyUint8(uint8 x) public pure {
        (bool ok, uint8 got) = Decode.asUint8(abi.encode(x));
        assertTrue(ok);
        assertEq(got, x);
    }

    function testFuzz_asWords_acceptsFourAndFiveWordReturns(uint256 a, uint256 b, uint256 c, uint256 d) public pure {
        (bool ok4, uint256[5] memory w4) = Decode.asWords(abi.encode(a, b, c, d), 4);
        assertTrue(ok4);
        assertEq(w4[0], a);
        assertEq(w4[1], b);
        assertEq(w4[2], c);
        assertEq(w4[3], d);

        (bool ok5, uint256[5] memory w5) = Decode.asWords(abi.encode(a, b, c, d, a), 5);
        assertTrue(ok5);
        assertEq(w5[4], a);
    }

    /// @notice Agreement with the real encoder, at every width that matters: a numerator is at
    ///         most 8 bytes, a state vector at most 256, and 0 is legal.
    function test_asBytes_agreesWithAbiEncodeAtEveryRelevantWidth() public pure {
        uint256[9] memory widths = [uint256(0), 1, 8, 31, 32, 33, 64, 255, 256];
        for (uint256 i; i < widths.length; ++i) {
            uint256 w = widths[i];
            bytes memory payload = new bytes(w);
            for (uint256 j; j < w; ++j) {
                payload[j] = bytes1(uint8(j + 1));
            }
            (bool ok, bytes memory got) = Decode.asBytes(abi.encode(payload), w);
            assertTrue(ok, "rejected a real encoding");
            assertEq(got, payload, "wrong bytes");
        }
    }

    function testFuzz_asBytes_agreesWithAbiEncode(bytes calldata payload) public pure {
        vm.assume(payload.length <= 512);
        (bool ok, bytes memory got) = Decode.asBytes(abi.encode(payload), payload.length);
        assertTrue(ok);
        assertEq(got, payload);
    }

    /// @notice The one that was wrong. Both widths are varied because the second offset depends
    ///         on the first payload's padded length.
    function testFuzz_asTwoBytes_agreesWithAbiEncode(bytes calldata a, bytes calldata b) public pure {
        vm.assume(a.length <= 300 && b.length <= 300);
        (bool ok, bytes memory ga, bytes memory gb) = Decode.asTwoBytes(abi.encode(a, b), a.length, b.length);
        assertTrue(ok, "rejected a real encoding");
        assertEq(ga, a, "first");
        assertEq(gb, b, "second");
    }

    /// @notice The exact shape the TapeOut processor returns from `step` for circuit #14:
    ///         one byte of state, one byte of output. Pinned as a regression.
    function test_asTwoBytes_theRealStepLayout() public pure {
        bytes memory enc = abi.encode(bytes(hex"02"), bytes(hex"01"));
        assertEq(enc.length, 192, "the layout this protocol actually meets");
        assertEq(uint256(bytes32(_slice(enc, 0))), 64, "offset of the first bytes");
        assertEq(uint256(bytes32(_slice(enc, 32))), 128, "offset of the second -- 128, not 96");
        (bool ok, bytes memory st, bytes memory outp) = Decode.asTwoBytes(enc, 1, 1);
        assertTrue(ok);
        assertEq(uint8(st[0]), 2);
        assertEq(uint8(outp[0]), 1);
    }

    function testFuzz_asBytesHash_agreesWithKeccak(bytes calldata payload) public pure {
        vm.assume(payload.length <= 4200); // a real netlist is 4,130 bytes
        (bool ok, bytes32 h, uint256 len) = Decode.asBytesHash(abi.encode(payload));
        assertTrue(ok);
        assertEq(h, keccak256(payload));
        assertEq(len, payload.length);
    }

    // ---------------------------------------------------------------- it refuses everything else

    function test_asAddress_refusesADirtyWord() public pure {
        (bool ok,) = Decode.asAddress(abi.encode(type(uint256).max));
        assertFalse(ok);
        (bool ok2,) = Decode.asAddress(abi.encode(uint256(1) << 160));
        assertFalse(ok2, "one bit above the address is enough");
    }

    function test_asUint8_refusesADirtyWord() public pure {
        (bool ok,) = Decode.asUint8(abi.encode(uint256(256)));
        assertFalse(ok);
    }

    function test_asBytes_refusesABadHeadOffset() public pure {
        // Right total length, head points past its own length word.
        bytes memory ret = abi.encodePacked(uint256(64), uint256(1), bytes32(0));
        (bool ok,) = Decode.asBytes(ret, 1);
        assertFalse(ok);
    }

    function test_asBytes_refusesALyingLength() public pure {
        bytes memory ret = abi.encodePacked(uint256(32), uint256(1) << 255, bytes32(0));
        (bool ok,) = Decode.asBytes(ret, 1);
        assertFalse(ok, "must not try to allocate 2**255 bytes");
    }

    function test_asBytes_refusesTheWrongWidth() public pure {
        (bool ok,) = Decode.asBytes(abi.encode(bytes(hex"0102")), 1);
        assertFalse(ok, "two bytes offered where one was pinned");
    }

    function test_asTwoBytes_refusesASwappedOffset() public pure {
        // The off-by-one-word mistake, as a test: offset_b = 96 instead of 128.
        bytes memory ret = abi.encodePacked(uint256(64), uint256(96), uint256(1), bytes32(0), uint256(1), bytes32(0));
        (bool ok,,) = Decode.asTwoBytes(ret, 1, 1);
        assertFalse(ok);
    }

    function test_asBytesHash_refusesALyingLength() public pure {
        bytes memory ret = abi.encodePacked(uint256(32), uint256(1) << 255, bytes32(0));
        (bool ok,,) = Decode.asBytesHash(ret);
        assertFalse(ok);
    }

    function test_asBytesHash_refusesUnpaddedTail() public pure {
        // length 1 but 64 bytes of payload: the padding does not match, so the buffer is not a
        // faithful encoding and the hash would be of something nobody committed to.
        bytes memory ret = abi.encodePacked(uint256(32), uint256(1), bytes32(0), bytes32(0));
        (bool ok,,) = Decode.asBytesHash(ret);
        assertFalse(ok);
    }

    function test_asWords_refusesOutOfRangeCounts() public pure {
        (bool z,) = Decode.asWords(abi.encode(uint256(1)), 0);
        assertFalse(z);
        (bool big,) = Decode.asWords(new bytes(192), 6);
        assertFalse(big);
    }

    /// @notice The contract this whole library exists for: it never reverts, for any input.
    function testFuzz_neverReverts(bytes calldata ret, uint8 width, uint8 w0, uint8 w1, uint8 n) public pure {
        Decode.asWord(ret);
        Decode.asAddress(ret);
        Decode.asUint8(ret);
        Decode.asWords(ret, n % 7);
        Decode.asBytes(ret, width);
        Decode.asTwoBytes(ret, w0, w1);
        Decode.asBytesHash(ret);
    }

    function _slice(bytes memory b, uint256 at) private pure returns (bytes memory out) {
        out = new bytes(32);
        for (uint256 i; i < 32; ++i) {
            out[i] = b[at + i];
        }
    }
}
