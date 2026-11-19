// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {ITapeOutProcessor, IBeacon} from "./ITapeOut.sol";

/// @notice Everything about a circuit that must not change between registration and settlement.
struct Pin {
    address implementation; // beacon.implementation() when the instrument was registered
    bytes32 netlistHash; // keccak256 of the raw on-chain netlist bytes
    uint32 nIn;
    uint32 nOut;
    uint32 nLatch;
    uint32 nElements;
}

/// @notice Two orthogonal integrity checks on a taped-out circuit.
///
/// TapeOut processors on X Layer are ERC-1967 beacon proxies in a disclosed test phase, so the
/// interpreter that runs a netlist can be upgraded. Two distinct things can therefore change
/// under an instrument after someone has bought it:
///
///   1. the interpreter      -> caught by pinning `beacon.implementation()`
///   2. the stored netlist   -> caught by pinning `keccak256(netlist(id))`
///
/// Check 1 is the pattern used by Stego (MIT, Copyright (c) 2026 Stego contributors,
/// github.com/kvzuobai/stego, PolicyRegistry.sol). Check 2 is independent of it. Neither alone
/// is sufficient: an interpreter change leaves the netlist bytes identical, and a netlist change
/// leaves the implementation identical.
///
/// The `beacon` address is supplied by the deployer and is verifiable by anyone off-chain: it is
/// the ERC-1967 beacon slot of the processor,
///   0xa3f0ad74e5423aebfd80d3ef4346578335a9a72aeaee59ff6cb3582b35133d50
/// which for the Cerebr processor 0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF reads
///   0xf70d1ed4f62cf3780157b0b421b7e2f45bd0991c   (verified on mainnet, block 76,234,982)
/// A contract cannot read another contract's storage, so this cannot be derived on-chain.
library CircuitPin {
    error NotAContract(address who);
    error NoImplementation();
    error EmptyNetlist();
    error PinoutTooLarge(uint256 nIn, uint256 nOut, uint256 nLatch, uint256 nElements);

    /// @notice Record a circuit's identity at registration time.
    function take(ITapeOutProcessor processor, IBeacon beacon, uint256 circuitId)
        internal
        view
        returns (Pin memory pin)
    {
        if (address(processor).code.length == 0) revert NotAContract(address(processor));
        if (address(beacon).code.length == 0) revert NotAContract(address(beacon));

        address impl = beacon.implementation();
        if (impl == address(0)) revert NoImplementation();

        bytes memory nl = processor.netlist(circuitId);
        if (nl.length == 0) revert EmptyNetlist();

        (uint256 nIn, uint256 nOut, uint256 nLatch, uint256 nElements) = processor.circuitInfo(circuitId);

        // Bound-check rather than truncate: a silently narrowed pinout would let two different
        // circuits record the same Pin.
        if (
            nIn > type(uint32).max || nOut > type(uint32).max || nLatch > type(uint32).max
                || nElements > type(uint32).max
        ) {
            revert PinoutTooLarge(nIn, nOut, nLatch, nElements);
        }

        // casting to 'uint32' is safe because each value is bound-checked immediately above
        // forge-lint: disable-start(unsafe-typecast)
        pin = Pin({
            implementation: impl,
            netlistHash: keccak256(nl),
            nIn: uint32(nIn),
            nOut: uint32(nOut),
            nLatch: uint32(nLatch),
            nElements: uint32(nElements)
        });
        // forge-lint: disable-end(unsafe-typecast)
    }

    /// @notice True only if the interpreter, the netlist and the pinout are all unchanged.
    /// @dev Never reverts: a settlement path must be able to branch on this, not be blocked by it.
    function intact(Pin memory pin, ITapeOutProcessor processor, IBeacon beacon, uint256 circuitId)
        internal
        view
        returns (bool)
    {
        (bool okImpl, bytes memory implRet) = address(beacon).staticcall(abi.encodeCall(IBeacon.implementation, ()));
        if (!okImpl || implRet.length != 32) return false;
        if (abi.decode(implRet, (address)) != pin.implementation) return false;

        (bool okNl, bytes memory nlRet) =
            address(processor).staticcall(abi.encodeCall(ITapeOutProcessor.netlist, (circuitId)));
        if (!okNl || nlRet.length < 64) return false;
        if (keccak256(abi.decode(nlRet, (bytes))) != pin.netlistHash) return false;

        (bool okInfo, bytes memory infoRet) =
            address(processor).staticcall(abi.encodeCall(ITapeOutProcessor.circuitInfo, (circuitId)));
        if (!okInfo || infoRet.length != 128) return false;
        (uint256 nIn, uint256 nOut, uint256 nLatch, uint256 nElements) =
            abi.decode(infoRet, (uint256, uint256, uint256, uint256));

        return nIn == pin.nIn && nOut == pin.nOut && nLatch == pin.nLatch && nElements == pin.nElements;
    }
}
