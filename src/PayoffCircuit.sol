// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {ITapeOutProcessor} from "./ITapeOut.sol";
import {Pin} from "./CircuitPin.sol";

/// @notice Reads a settlement ratio out of a taped-out circuit, and refuses anything else.
///
/// This is the whole security model of the protocol, and it is deliberately not a review process:
///
///   The circuit chooses the split. The vault enforces that a split is all it can choose.
///
/// A payoff circuit returns one number `w` in [0, ONE]. The escrow does the division itself, so a
/// malicious or simply broken netlist can only ever misallocate between the two claim classes who
/// chose that instrument. It cannot mint, cannot drain, cannot reach another series, and cannot
/// take more than the collateral. That is why no curator, bond, slashing or whitelist is needed.
///
/// `eval` and `step` are both pure on TapeOut: for `step` the caller passes the state in and gets
/// the next state back, so nothing is written to the processor. Both are therefore reachable by
/// STATICCALL from inside a transaction. Verified on X Layer mainnet against Cerebr circuit #14
/// (17 NAND + 2 LATCH): state 0 -> 1 -> 2 -> fires and resets, 91,593 gas.
library PayoffCircuit {
    /// @notice Full scale. `w == ONE` sends everything to the senior claim.
    uint256 internal constant ONE = 10_000;

    /// @notice Ratios are read under a gas cap so a pathological netlist cannot consume the block.
    uint256 internal constant DEFAULT_GAS_CAP = 30_000_000;

    enum Fault {
        None,
        CallFailed, // the processor reverted or ran out of the capped gas
        BadEncoding, // the return was not the exact ABI shape expected
        BadWidth, // the output byte count did not match the pinned nOut
        OutOfRange // w > ONE
    }

    /// @notice Read a ratio from a combinational payoff.
    function readSplit(ITapeOutProcessor processor, uint256 circuitId, Pin memory pin, bytes memory observation)
        internal
        view
        returns (uint256 w, Fault fault)
    {
        bytes memory out;
        (out, fault) = _oneBytes(
            address(processor), abi.encodeCall(ITapeOutProcessor.eval, (circuitId, observation)), _byteWidth(pin.nOut)
        );
        if (fault != Fault.None) return (0, fault);
        return _toRatio(out, pin.nOut);
    }

    /// @notice Read a ratio from a sequential payoff, carrying state across observations.
    function readSplitSequential(
        ITapeOutProcessor processor,
        uint256 circuitId,
        Pin memory pin,
        bytes memory state,
        bytes memory observation
    ) internal view returns (uint256 w, bytes memory nextState, Fault fault) {
        uint256 stateWidth = _byteWidth(pin.nLatch);
        if (state.length != stateWidth) return (0, "", Fault.BadWidth);

        (bool ok, bytes memory ret) = address(processor).staticcall{gas: DEFAULT_GAS_CAP}(
            abi.encodeCall(ITapeOutProcessor.step, (circuitId, state, observation))
        );
        if (!ok) return (0, "", Fault.CallFailed);

        // Expect exactly (bytes nextState, bytes outputs).
        uint256 outWidth = _byteWidth(pin.nOut);
        uint256 expected = 64 + 32 + _ceil32(stateWidth) + 32 + _ceil32(outWidth);
        if (ret.length != expected) return (0, "", Fault.BadEncoding);

        bytes memory outputs;
        (nextState, outputs) = abi.decode(ret, (bytes, bytes));
        if (nextState.length != stateWidth || outputs.length != outWidth) return (0, "", Fault.BadWidth);

        (w, fault) = _toRatio(outputs, pin.nOut);
        if (fault != Fault.None) return (0, "", fault);
    }

    /// @notice The conservation envelope. Exact by construction: the junior claim is the remainder,
    ///         so no rounding dust is created or destroyed at any `w`.
    function split(uint256 collateral, uint256 w) internal pure returns (uint256 senior, uint256 junior) {
        senior = (collateral * w) / ONE;
        junior = collateral - senior;
    }

    // ------------------------------------------------------------------ internals

    /// @dev Strictly decode a return that must be exactly one dynamic `bytes` of `width` bytes.
    function _oneBytes(address target, bytes memory callData, uint256 width)
        private
        view
        returns (bytes memory out, Fault fault)
    {
        (bool ok, bytes memory ret) = target.staticcall{gas: DEFAULT_GAS_CAP}(callData);
        if (!ok) return ("", Fault.CallFailed);
        if (ret.length != 64 + _ceil32(width)) return ("", Fault.BadEncoding);
        out = abi.decode(ret, (bytes));
        if (out.length != width) return ("", Fault.BadWidth);
    }

    /// @dev Outputs are bit-packed LSB-first, so the byte string is a little-endian integer.
    function _toRatio(bytes memory out, uint32 nOut) private pure returns (uint256 w, Fault fault) {
        uint256 acc;
        for (uint256 i = out.length; i > 0; --i) {
            acc = (acc << 8) | uint256(uint8(out[i - 1]));
        }
        if (nOut < 256) acc &= (uint256(1) << nOut) - 1;
        if (acc > ONE) return (0, Fault.OutOfRange);
        return (acc, Fault.None);
    }

    function _byteWidth(uint32 bits) private pure returns (uint256) {
        return (uint256(bits) + 7) >> 3;
    }

    function _ceil32(uint256 n) private pure returns (uint256) {
        return (n + 31) & ~uint256(31);
    }
}
