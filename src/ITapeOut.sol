// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @notice The subset of a TapeOut processor this protocol reads.
/// @dev Selectors verified against X Layer mainnet (chain 196), and matching TAP-02 section 6:
///      circuitInfo 0x084d60f1 · netlist 0x3fc4be56 · eval 0x934d06ea · step 0xe8281a1a
///      nextId 0x61b8ce8c
interface ITapeOutProcessor {
    /// @return nIn number of input bits
    /// @return nOut number of output bits
    /// @return nLatch number of one-bit state cells
    /// @return nGates the FLAT number of NAND and LATCH gates, including every gate reached
    ///         through REF. It is not a record count: circuit #12 is 11 REF records and reports
    ///         47. TAP-02 section 6, confirmed against all 37 circuits of the Cerebr processor.
    /// @dev    It still does not bound evaluation cost, because a REF adds ~31,600 gas of its own
    ///         on top of the gates inside it. Cost is bounded with a gas cap, never with this.
    function circuitInfo(uint256 circuitId)
        external
        view
        returns (uint256 nIn, uint256 nOut, uint256 nLatch, uint256 nGates);

    /// @notice The raw on-chain netlist bytes. No file header: byte 0 is the first opcode.
    function netlist(uint256 circuitId) external view returns (bytes memory);

    /// @notice Combinational evaluation. Pure: nothing is written.
    /// @dev Reverts "has latch: use step" when the circuit has state, and "no circuit" for an id
    ///      that does not exist. Inputs are read LENIENTLY -- a bit past the end of `inputs`
    ///      reads as 0 and extra bytes are ignored, and a wrong length is never rejected. Callers
    ///      must assert the width themselves; `PayoffCircuit` does.
    function eval(uint256 circuitId, bytes calldata inputs) external view returns (bytes memory);

    /// @notice Sequential evaluation. Pure: the caller holds the state.
    function step(uint256 circuitId, bytes calldata state, bytes calldata inputs)
        external
        view
        returns (bytes memory nextState, bytes memory outputs);

    function ownerOf(uint256 circuitId) external view returns (address);
    function nextId() external view returns (uint256);
}

/// @notice ERC-1967 beacon. TapeOut processors are beacon proxies.
interface IBeacon {
    function implementation() external view returns (address);
}
