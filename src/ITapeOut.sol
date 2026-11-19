// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @notice The subset of a TapeOut processor this protocol reads.
/// @dev Selectors verified against X Layer mainnet (chain 196) at block 76,234,982:
///      circuitInfo 0x084d60f1 · netlist 0x3fc4be56 · eval 0x934d06ea · step 0xe8281a1a
interface ITapeOutProcessor {
    /// @return nIn number of input bits
    /// @return nOut number of output bits
    /// @return nLatch number of one-bit state cells
    /// @return nElements number of netlist records (NAND + LATCH + REF), NOT flat gate count
    function circuitInfo(uint256 circuitId)
        external
        view
        returns (uint256 nIn, uint256 nOut, uint256 nLatch, uint256 nElements);

    /// @notice The raw on-chain netlist bytes. No file header: byte 0 is the first opcode.
    function netlist(uint256 circuitId) external view returns (bytes memory);

    /// @notice Combinational evaluation. Pure: nothing is written.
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
