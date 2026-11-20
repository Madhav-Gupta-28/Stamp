// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

import {Decode} from "./Decode.sol";
import {ITapeOutProcessor} from "./ITapeOut.sol";
import {Pin} from "./CircuitPin.sol";

/// @notice Reads a numerator out of a taped-out circuit, and refuses anything else.
///
/// @dev `readNumerator`, `weigh` and `split` are `public`, so this library is deployed once and
///      linked by address rather than copied into every caller -- see the note in `CircuitPin`.
///      All three are pure or view over memory arguments.
///
/// This is the whole security model of the protocol, and it is deliberately not a review process:
///
///   The circuit chooses the split. The vault enforces that a split is all it can choose.
///
/// A payoff circuit returns one unsigned integer `num`. The instrument separately declares a
/// denominator `den` -- either a constant the author fixed, or the integer value of one of the
/// instrument's own observations. The vault then does the only arithmetic it knows:
///
///   w      = min(num, den) * ONE / den      in [0, ONE] for every possible num
///   senior = collateral * w / ONE           floored
///   junior = collateral - senior            the remainder, never a second division
///
/// So a malicious or simply broken netlist can only ever misallocate between the two claim
/// classes who chose that instrument. It cannot mint, cannot drain, cannot reach another series,
/// and cannot take more than the collateral. That is why no curator, bond, slashing or whitelist
/// is needed. See ARCHITECTURE.md sections 2.1, 6.1 and 8.
///
/// `eval` and `step` are both pure on TapeOut: for `step` the caller passes the state in and gets
/// the next state back, so nothing is written to the processor. Both are therefore reachable by
/// STATICCALL, which is how this library calls them -- so purity is enforced by the EVM at the
/// call site, not merely declared by the callee. Verified on X Layer mainnet against Cerebr
/// circuit #14 (17 NAND + 2 LATCH): state 0 -> 1 -> 2 -> fires and resets, 91,593 gas.
library PayoffCircuit {
    /// @notice Full scale. `w == ONE` sends everything to the senior claim.
    /// @dev The scale lives entirely in the vault, so it costs the circuit nothing. An earlier
    ///      version used 10,000 and made the circuit produce the ratio itself, which forced a
    ///      ~11,000-gate divider into every instrument and quantised the payoff. See
    ///      ARCHITECTURE.md section 16.8.
    uint256 internal constant ONE = 1e18;

    /// @notice The widest numerator a circuit may return; registration caps `nOut` at 64 bits.
    uint256 internal constant MAX_OUT_BITS = 64;

    /// @notice Circuits are read under a gas cap so a pathological netlist cannot consume the
    ///         block. A REF costs ~31,600 gas and a gate ~2,303, against a 210,000,000 limit.
    uint256 internal constant DEFAULT_GAS_CAP = 30_000_000;

    enum Fault {
        None,
        CallFailed, // the processor reverted or ran out of the capped gas
        BadEncoding, // the return was not the exact ABI shape expected
        BadWidth, // the output or state byte count did not match the pinned circuit
        BadObservation, // the observation was not exactly ceil(nIn / 8) bytes -- see below
        ZeroDenominator // the declared denominator evaluated to zero
    }

    /// @notice Read a numerator from a combinational payoff.
    /// @dev The observation width is asserted here because the chain will not do it. TAP-02 section 5
    ///      specifies that inputs are read leniently: a bit past the end of the byte string reads
    ///      as 0 and extra bytes are ignored, and the contracts never reject an input because of
    ///      its length. Verified on mainnet -- `eval(#16, 0x)`, `0x00`, `0x000000` and
    ///      `0x0000000000` all return the same answer for an 18-input circuit. A caller that
    ///      passes a short observation would therefore settle against zero-filled high bits and
    ///      never know. Invariant I-6.
    function readNumerator(ITapeOutProcessor processor, uint256 circuitId, Pin memory pin, bytes memory observation)
        internal
        view
        returns (uint256 num, Fault fault)
    {
        if (observation.length != _byteWidth(pin.nIn)) return (0, Fault.BadObservation);

        bytes memory out;
        (out, fault) = _oneBytes(
            address(processor), abi.encodeCall(ITapeOutProcessor.eval, (circuitId, observation)), _byteWidth(pin.nOut)
        );
        if (fault != Fault.None) return (0, fault);
        return (_toUint(out, pin.nOut), Fault.None);
    }

    /// @notice Read a numerator from a sequential payoff, carrying state across observations.
    function readNumeratorSequential(
        ITapeOutProcessor processor,
        uint256 circuitId,
        Pin memory pin,
        bytes memory state,
        bytes memory observation
    ) internal view returns (uint256 num, bytes memory nextState, Fault fault) {
        uint256 stateWidth = _byteWidth(pin.nLatch);
        if (state.length != stateWidth) return (0, "", Fault.BadWidth);
        if (observation.length != _byteWidth(pin.nIn)) return (0, "", Fault.BadObservation);

        (bool ok, bytes memory ret) = address(processor).staticcall{gas: DEFAULT_GAS_CAP}(
            abi.encodeCall(ITapeOutProcessor.step, (circuitId, state, observation))
        );
        if (!ok) return (0, "", Fault.CallFailed);

        // Expect exactly (bytes nextState, bytes outputs), and nothing else. Strictly decoded:
        // a hostile processor can return the right length with impossible offsets or a lying
        // length word, and `abi.decode` reverts or over-allocates on those. See Decode.sol.
        bytes memory outputs;
        bool decoded;
        (decoded, nextState, outputs) = Decode.asTwoBytes(ret, stateWidth, _byteWidth(pin.nOut));
        if (!decoded) return (0, "", Fault.BadEncoding);

        return (_toUint(outputs, pin.nOut), nextState, Fault.None);
    }

    /// @notice Turn a numerator and the instrument's declared denominator into a weight.
    /// @dev `min` comes first, so `w <= ONE` holds for every numerator a circuit can return --
    ///      including one larger than the denominator, including 2**64 - 1. This single `min` is
    ///      what makes the conservation envelope independent of the circuit's behaviour.
    function weigh(uint256 num, uint256 den) public pure returns (uint256 w, Fault fault) {
        if (den == 0) return (0, Fault.ZeroDenominator);
        return (Math.mulDiv(Math.min(num, den), ONE, den), Fault.None);
    }

    /// @notice The two-leg split as one exact pair, where the junior leg is the remainder, so
    ///         nothing is created or destroyed at any `w`.
    ///
    /// @dev **The vault deliberately does not use this, and must not be changed to.** It is here
    ///      for callers that genuinely hold both legs at one instant -- a front end pricing a
    ///      matched pair, or `redeem`, which pays `amount` at par and needs no arithmetic at all.
    ///
    ///      `StampSeries._claim` instead floors **each** leg independently with
    ///      `mulDiv(amount, weight, ONE)`, because the two legs are burned by different people
    ///      at different times. There is no instant at which both are in hand, so neither payout
    ///      can be computed as the other's remainder. That is exactly why one unit of dust can
    ///      remain -- observed on both live mainnet series -- and why section 16.27 retracted the
    ///      claim that the junior payout *is* the remainder. The divergence is pinned by
    ///      `test_theVaultDoesNotSplitTheWayThisLibraryDoes` so that nobody closes the gap by
    ///      "fixing" the vault to match this function.
    function split(uint256 collateral, uint256 w) public pure returns (uint256 senior, uint256 junior) {
        senior = Math.mulDiv(collateral, w, ONE);
        junior = collateral - senior;
    }

    // ------------------------------------------------------------------ internals

    /// @dev Strictly decode a return that must be exactly one dynamic `bytes` of `width` bytes.
    ///      Checking the length rather than the success flag is not defensive style, it is
    ///      required: DELEGATECALL to a codeless address SUCCEEDS and returns empty data, so a
    ///      beacon pointed at nothing makes every call quietly return nothing. A naive
    ///      `(bool ok, )` check reads `ok == true` and settles on garbage.
    function _oneBytes(address target, bytes memory callData, uint256 width)
        private
        view
        returns (bytes memory out, Fault fault)
    {
        (bool ok, bytes memory ret) = target.staticcall{gas: DEFAULT_GAS_CAP}(callData);
        if (!ok) return ("", Fault.CallFailed);
        bool decoded;
        (decoded, out) = Decode.asBytes(ret, width);
        if (!decoded) return ("", Fault.BadEncoding);
    }

    /// @dev Outputs are bit-packed LSB-first (TAP-02 section 5), so the byte string is a
    ///      little-endian unsigned integer. Masking to `nOut` bits discards the padding bits of
    ///      the final byte, which the specification requires to be zero but which this does not
    ///      assume. `nOut` is capped at 64 at registration, so the result always fits.
    function _toUint(bytes memory out, uint32 nOut) private pure returns (uint256 v) {
        for (uint256 i = out.length; i > 0; --i) {
            v = (v << 8) | uint256(uint8(out[i - 1]));
        }
        if (nOut < 256) v &= (uint256(1) << nOut) - 1;
    }

    function _byteWidth(uint32 bits) private pure returns (uint256) {
        return (uint256(bits) + 7) >> 3;
    }
}
