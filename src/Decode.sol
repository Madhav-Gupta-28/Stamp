// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @notice Strict decoding of returndata from untrusted contracts.
///
/// Every processor, beacon and price feed this protocol reads is code somebody else wrote, and
/// three of them are code a *stranger* can point us at. `abi.decode` is the wrong tool for that
/// returndata, because it reverts rather than reporting, and a revert in a settlement path is
/// not a safe failure: the paths that read these contracts are documented as returning a fault
/// so that a series can fall back to its declared weight instead of being blocked.
///
/// `abi.decode` reverts on all of the following, every one of which a hostile callee can produce
/// while still returning the expected number of bytes:
///
///   - a `bytes` whose head offset does not point at its own length word;
///   - a `bytes` whose length word claims more data than was returned, which makes the decoder
///     attempt an enormous allocation (panic 0x41);
///   - an `address` whose top 12 bytes are not zero;
///   - a `uint8` whose top 248 bits are not zero.
///
/// Each function here returns `ok == false` instead. Nothing in this library reverts, allocates
/// in proportion to an unvalidated length, or reads outside the buffer it was given.
library Decode {
    /// @dev Word `i` of a returndata buffer. The caller MUST have checked the length first.
    function _word(bytes memory ret, uint256 i) private pure returns (uint256 v) {
        assembly ("memory-safe") {
            v := mload(add(add(ret, 32), mul(i, 32)))
        }
    }

    function _ceil32(uint256 n) private pure returns (uint256) {
        return (n + 31) & ~uint256(31);
    }

    /// @notice A single 32-byte word, with no interpretation.
    function asWord(bytes memory ret) internal pure returns (bool ok, uint256 v) {
        if (ret.length != 32) return (false, 0);
        return (true, _word(ret, 0));
    }

    /// @notice A clean 20-byte address. Dirty high bytes are a refusal, not a revert.
    function asAddress(bytes memory ret) internal pure returns (bool ok, address a) {
        if (ret.length != 32) return (false, address(0));
        uint256 v = _word(ret, 0);
        if (v >> 160 != 0) return (false, address(0));
        // forge-lint: disable-start(unsafe-typecast)
        return (true, address(uint160(v)));
        // forge-lint: disable-end(unsafe-typecast)
    }

    /// @notice A `uint8` that really is one.
    function asUint8(bytes memory ret) internal pure returns (bool ok, uint8 x) {
        if (ret.length != 32) return (false, 0);
        uint256 v = _word(ret, 0);
        if (v > type(uint8).max) return (false, 0);
        // forge-lint: disable-start(unsafe-typecast)
        return (true, uint8(v));
        // forge-lint: disable-end(unsafe-typecast)
    }

    /// @notice Exactly `n` static words, `n` in 1..5.
    function asWords(bytes memory ret, uint256 n) internal pure returns (bool ok, uint256[5] memory w) {
        if (n == 0 || n > 5 || ret.length != n * 32) return (false, w);
        for (uint256 i; i < n; ++i) {
            w[i] = _word(ret, i);
        }
        return (true, w);
    }

    /// @notice One dynamic `bytes` of exactly `width` bytes, fully validated.
    /// @dev `width` is always small here -- at most 8 bytes for a numerator and 256 for a state
    ///      vector -- so the copy is bounded by the caller's own pinned circuit, never by the
    ///      callee's claim.
    function asBytes(bytes memory ret, uint256 width) internal pure returns (bool ok, bytes memory out) {
        if (ret.length != 64 + _ceil32(width)) return (false, out);
        if (_word(ret, 0) != 32) return (false, out); // the head must point at the length word
        if (_word(ret, 1) != width) return (false, out); // which must say what we expect
        out = new bytes(width);
        for (uint256 i; i < width; ++i) {
            out[i] = ret[64 + i];
        }
        return (true, out);
    }

    /// @notice Two dynamic `bytes` of exactly `w0` and `w1` bytes, fully validated.
    function asTwoBytes(bytes memory ret, uint256 w0, uint256 w1)
        internal
        pure
        returns (bool ok, bytes memory a, bytes memory b)
    {
        // The ABI layout of a returned (bytes, bytes), derived rather than remembered:
        //   0x00  offset of a          = 0x40
        //   0x20  offset of b          = 0x60 + ceil32(w0)
        //   0x40  length of a          = w0
        //   0x60  a's data, padded
        //   ..    length of b          = w1      at `lenB`
        //   ..    b's data, padded
        // Offsets are measured from the start of the returndata, not from the end of the head.
        uint256 lenB = 96 + _ceil32(w0);
        if (ret.length != lenB + 32 + _ceil32(w1)) return (false, a, b);
        if (_word(ret, 0) != 64) return (false, a, b);
        if (_word(ret, 1) != lenB) return (false, a, b);
        if (_word(ret, 2) != w0) return (false, a, b);
        if (_word(ret, lenB / 32) != w1) return (false, a, b);

        a = new bytes(w0);
        for (uint256 i; i < w0; ++i) {
            a[i] = ret[96 + i];
        }
        b = new bytes(w1);
        for (uint256 i; i < w1; ++i) {
            b[i] = ret[lenB + 32 + i];
        }
        return (true, a, b);
    }

    /// @notice The keccak256 of a dynamic `bytes` of unknown length, without copying it.
    /// @dev Used for the netlist, which can be thousands of bytes and whose length is exactly
    ///      what is being hashed. The length word is checked against the buffer that actually
    ///      arrived, so a lying length is a refusal rather than an allocation.
    function asBytesHash(bytes memory ret) internal pure returns (bool ok, bytes32 h, uint256 len) {
        if (ret.length < 64) return (false, 0, 0);
        if (_word(ret, 0) != 32) return (false, 0, 0);
        len = _word(ret, 1);
        if (len > ret.length - 64) return (false, 0, 0);
        if (ret.length - 64 != _ceil32(len)) return (false, 0, 0);
        assembly ("memory-safe") {
            h := keccak256(add(ret, 96), len)
        }
        return (true, h, len);
    }
}
