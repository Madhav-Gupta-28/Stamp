// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Decode} from "./Decode.sol";
import {ITapeOutProcessor, IBeacon} from "./ITapeOut.sol";

/// @notice Everything about a circuit that must not change between registration and settlement.
/// @dev Five hashes rather than one, because they fail independently. See the table in
///      ARCHITECTURE.md section 5.2.
struct Pin {
    address implementation; // beacon.implementation() when the instrument was registered
    bytes32 netlistHash; // keccak256 of the raw on-chain netlist bytes
    bytes32 processorHash; // EXTCODEHASH of the processor proxy
    bytes32 beaconHash; // EXTCODEHASH of the beacon
    bytes32 implHash; // EXTCODEHASH of the interpreter behind the beacon
    uint32 nIn;
    uint32 nOut;
    uint32 nLatch;
    uint32 nGates; // circuitInfo's 4th field: the FLAT NAND + LATCH count through the
    // REF closure, not a record count. TAP-02 section 6, and ARCHITECTURE.md
    // section 16.1 for the measurement that corrected this.
}

/// @notice The registration snapshot of a circuit's whole trust chain, and the predicate that
///         says whether any of it has moved since.
///
/// TapeOut processors on X Layer are ERC-1967 beacon proxies. Two distinct things could change
/// under an instrument after someone has bought it:
///
///   1. the interpreter      -> caught by pinning `beacon.implementation()` and its code hash
///   2. the stored netlist   -> caught by pinning `keccak256(netlist(id))`
///
/// Check 1 is the pattern used by Stego (MIT, Copyright (c) 2026 Stego contributors,
/// github.com/kvzuobai/stego, PolicyRegistry.sol). Check 2 is independent of it. Neither alone
/// is sufficient: an interpreter change leaves the netlist bytes identical, and a netlist change
/// leaves the implementation identical.
///
/// On X Layer, as of 22 October 2026, check 1 is belt and braces rather than load-bearing: both
/// circuit beacons have had their ownership renounced, so the interpreter cannot be replaced at
/// all. `test/fork/Immutability.t.sol` holds that claim to the chain. The pin is kept anyway,
/// because an instrument that outlives that fact should fail closed rather than silently rely
/// on it.
///
/// Nothing here is an allowlist. The pin records what a particular instrument was backed by at
/// the moment it was registered, and compares. Hard-coding a known-good processor code hash is
/// the mistake TapeOut made in its own DeWEB hub: the factory was recompiled, 43 of 430
/// processors fell outside an immutable constant, and the dependent contract had to be replaced.
library CircuitPin {
    error NotAContract(address who);
    error NoImplementation();
    error EmptyNetlist();
    error PinoutTooLarge(uint256 nIn, uint256 nOut, uint256 nLatch, uint256 nGates);

    /// @notice Record a circuit's identity at registration time.
    function take(ITapeOutProcessor processor, IBeacon beacon, uint256 circuitId)
        internal
        view
        returns (Pin memory pin)
    {
        if (address(processor).code.length == 0) revert NotAContract(address(processor));
        if (address(beacon).code.length == 0) revert NotAContract(address(beacon));

        address impl = beacon.implementation();
        if (impl == address(0) || impl.code.length == 0) revert NoImplementation();

        bytes memory nl = processor.netlist(circuitId);
        if (nl.length == 0) revert EmptyNetlist();

        (uint256 nIn, uint256 nOut, uint256 nLatch, uint256 nGates) = processor.circuitInfo(circuitId);

        // Bound-check rather than truncate: a silently narrowed pinout would let two different
        // circuits record the same Pin.
        if (nIn > type(uint32).max || nOut > type(uint32).max || nLatch > type(uint32).max || nGates > type(uint32).max)
        {
            revert PinoutTooLarge(nIn, nOut, nLatch, nGates);
        }

        // casting to 'uint32' is safe because each value is bound-checked immediately above
        // forge-lint: disable-start(unsafe-typecast)
        pin = Pin({
            implementation: impl,
            netlistHash: keccak256(nl),
            processorHash: address(processor).codehash,
            beaconHash: address(beacon).codehash,
            implHash: impl.codehash,
            nIn: uint32(nIn),
            nOut: uint32(nOut),
            nLatch: uint32(nLatch),
            nGates: uint32(nGates)
        });
        // forge-lint: disable-end(unsafe-typecast)
    }

    /// @notice True only if every part of the trust chain is exactly as it was at registration.
    /// @dev Never reverts. This is load-bearing: a settlement path must be able to branch on
    ///      integrity rather than be blocked by it, or a broken pin becomes indistinguishable
    ///      from a broken node and the fallback path is unreachable.
    /// @dev `public`, not `internal`: deployed once and linked by address rather than copied
    ///      into every caller. Inlined, this and `PayoffCircuit` put `SeriesDeployer` -- which
    ///      carries the series' creation code -- past the EIP-170 limit. It is a view over
    ///      memory and account state, so DELEGATECALL changes nothing about what it can do.
    function intact(Pin memory pin, ITapeOutProcessor processor, IBeacon beacon, uint256 circuitId)
        public
        view
        returns (bool)
    {
        // Code hashes first: three cold account reads and no call, and they catch the cases
        // where a call would answer with something plausible.
        if (address(processor).codehash != pin.processorHash) return false;
        if (address(beacon).codehash != pin.beaconHash) return false;
        if (pin.implementation.codehash != pin.implHash) return false;

        // Every decode below is strict and non-reverting. A hostile beacon or processor can
        // return the right number of bytes with a dirty address word, an impossible offset or a
        // lying length, and `abi.decode` reverts or over-allocates on all three -- which would
        // turn a broken pin into a blocked settlement instead of a detected one. See Decode.sol.
        if (!_implementationUnchanged(pin, beacon)) return false;
        if (!_netlistUnchanged(pin, processor, circuitId)) return false;
        return _pinoutUnchanged(pin, processor, circuitId);
    }

    function _implementationUnchanged(Pin memory pin, IBeacon beacon) private view returns (bool) {
        (bool ok, bytes memory ret) = address(beacon).staticcall(abi.encodeCall(IBeacon.implementation, ()));
        if (!ok) return false;
        (bool decoded, address impl) = Decode.asAddress(ret);
        return decoded && impl == pin.implementation;
    }

    function _netlistUnchanged(Pin memory pin, ITapeOutProcessor processor, uint256 circuitId)
        private
        view
        returns (bool)
    {
        (bool ok, bytes memory ret) =
            address(processor).staticcall(abi.encodeCall(ITapeOutProcessor.netlist, (circuitId)));
        if (!ok) return false;
        (bool decoded, bytes32 h,) = Decode.asBytesHash(ret);
        return decoded && h == pin.netlistHash;
    }

    function _pinoutUnchanged(Pin memory pin, ITapeOutProcessor processor, uint256 circuitId)
        private
        view
        returns (bool)
    {
        (bool ok, bytes memory ret) =
            address(processor).staticcall(abi.encodeCall(ITapeOutProcessor.circuitInfo, (circuitId)));
        if (!ok) return false;
        (bool decoded, uint256[5] memory w) = Decode.asWords(ret, 4);
        if (!decoded) return false;
        return w[0] == pin.nIn && w[1] == pin.nOut && w[2] == pin.nLatch && w[3] == pin.nGates;
    }
}
