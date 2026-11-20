// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {stdJson} from "forge-std/StdJson.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

interface ITransistors {
    function mint(uint256 id, uint256 amount) external payable;
    function balanceOf(address owner, uint256 id) external view returns (uint256);
    function protocolFee() external view returns (uint256);
}

interface IProcessorFull {
    function tapeout(bytes memory netlist, uint32 nIn, uint32 nOut) external payable returns (uint256);
    function transistors() external view returns (address);
    function TAPEOUT_FEE() external view returns (uint256);
    function eval(uint256 id, bytes memory inputs) external view returns (bytes memory);
    function circuitInfo(uint256 id) external view returns (uint256, uint256, uint256, uint256);
}

/// @notice Build-order item 11b, rehearsed against the **real** Stamp processor before spending.
///
/// `RefComposition.t.sol` proves REF composition on a processor the test creates, at 12 bits.
/// This rehearses what will actually be broadcast: `cmp24` and `mux24` taped onto the processor
/// we own (section 3.19), and then `min(a, b)` over 24-bit operands composed from them with
/// **no gates of its own**.
///
/// The economic claim being checked is the one that makes a component library worth having: the
/// composed circuit burns **zero** transistors, so 385 gates are paid for once by whoever taped
/// the components out and are free to every instrument that references them afterwards --
/// while `circuitInfo` still reports the full **resolved** gate count, so a counterparty sees
/// the real size and not the local one.
contract MainnetComponentsTest is Test {
    using stdJson for string;

    address constant PROCESSOR = 0xCc42b53B967F341534F285010F4ffF67107B958a;
    IERC20 constant BEM = IERC20(0x60e62Efa9405d6873C5deaBD4E6CC91c25363952);
    address constant AUTHOR = 0x3Db269371064CE030856778340E2053a2d77e5fa;

    uint32 constant BITS = 24;
    uint256 constant CMP_GATES = 312;
    uint256 constant MUX_GATES = 73;

    ITransistors transistors;
    uint256 cidCmp;
    uint256 cidMux;

    function setUp() public {
        vm.createSelectFork("xlayer");
        transistors = ITransistors(IProcessorFull(PROCESSOR).transistors());
        vm.deal(AUTHOR, 1 ether);
        deal(address(BEM), AUTHOR, 1e12);
        vm.prank(AUTHOR);
        BEM.approve(address(transistors), type(uint256).max);
    }

    function test_rehearseTheComponentTapeOutAndCompose() public {
        // One mint for both components: `mintPrice` is zero on our processor, so the whole
        // 385 transistors cost a single `protocolFee` rather than one per gate.
        uint256 bemBefore = BEM.balanceOf(AUTHOR);
        vm.prank(AUTHOR);
        transistors.mint(0, CMP_GATES + MUX_GATES);
        assertEq(
            bemBefore - BEM.balanceOf(AUTHOR),
            transistors.protocolFee(),
            "385 transistors for one protocol fee, because mintPrice is ours and is zero"
        );
        assertEq(transistors.balanceOf(AUTHOR, 0), 385);

        cidCmp = _tapeout("tools/cmp24_vectors.json");
        cidMux = _tapeout("tools/mux24_vectors.json");
        assertEq(transistors.balanceOf(AUTHOR, 0), 0, "both components burned every transistor");

        _assertInfo(cidCmp, 2 * BITS, 1, CMP_GATES);
        _assertInfo(cidMux, 1 + 2 * BITS, BITS, MUX_GATES);

        // --- the composed circuit: two REFs, no gates of its own
        bytes memory composed = _composedMin();
        assertEq(composed.length, 353, "two REF records: (31 + 3*48) + (31 + 3*49)");

        uint256 bemBeforeCompose = BEM.balanceOf(AUTHOR);
        // The fee is read BEFORE the prank: a view call between `vm.prank` and the target
        // consumes the prank, and the tape-out would be attributed to this test contract.
        uint256 fee = IProcessorFull(PROCESSOR).TAPEOUT_FEE();
        vm.prank(AUTHOR);
        uint256 cidMin = IProcessorFull(PROCESSOR).tapeout{value: fee}(composed, 2 * BITS, BITS);

        assertEq(transistors.balanceOf(AUTHOR, 0), 0, "and it needed none: a REF burns nothing");
        assertEq(BEM.balanceOf(AUTHOR), bemBeforeCompose, "no BEM either -- no mint was required");

        // The resolved count, not the local one. This is what a counterparty is shown.
        (uint256 nIn, uint256 nOut, uint256 nState, uint256 nGates) = IProcessorFull(PROCESSOR).circuitInfo(cidMin);
        assertEq(nIn, 2 * BITS);
        assertEq(nOut, BITS);
        assertEq(nState, 0);
        assertEq(nGates, CMP_GATES + MUX_GATES, "circuitInfo resolves through the REFs: 385, not 0");
        emit log_named_uint("composed gateCount reported by the chain", nGates);

        // --- and it computes min(a, b), judged by X Layer's own interpreter
        uint256[8] memory as_ = [uint256(0), 1, 50_000, 5_000_000, 16_777_215, 12, 7, 5_942_528];
        uint256[8] memory bs = [uint256(0), 0, 49_999, 5_000_001, 1, 12, 9, 5_000_000];
        for (uint256 i; i < as_.length; ++i) {
            uint256 got = _eval(cidMin, as_[i], bs[i]);
            uint256 want = as_[i] < bs[i] ? as_[i] : bs[i];
            assertEq(got, want, "the composed circuit computes min(a, b)");
        }
    }

    function _assertInfo(uint256 id, uint256 nIn, uint256 nOut, uint256 gates) internal view {
        (uint256 i, uint256 o, uint256 s, uint256 g) = IProcessorFull(PROCESSOR).circuitInfo(id);
        assertEq(i, nIn);
        assertEq(o, nOut);
        assertEq(s, 0, "combinational");
        assertEq(g, gates);
    }

    function _tapeout(string memory path) internal returns (uint256 id) {
        string memory json = vm.readFile(path);
        bytes memory nl = json.readBytes(".netlist");
        uint32 nIn = uint32(json.readUint(".shape.nIn"));
        uint32 nOut = uint32(json.readUint(".shape.nOut"));
        uint256 fee = IProcessorFull(PROCESSOR).TAPEOUT_FEE();
        vm.prank(AUTHOR); // nothing may be read between here and the call
        id = IProcessorFull(PROCESSOR).tapeout{value: fee}(nl, nIn, nOut);
    }

    /// @dev One TAP-02 REF record: `0x02` + cpu (20) + circuit id (8) + nIns (1) + nOut (1)
    ///      + nIns x 3-byte signal index.
    function _ref(uint256 cid, uint24[] memory ins, uint8 nOut) internal pure returns (bytes memory out) {
        out = abi.encodePacked(bytes1(0x02), bytes20(PROCESSOR), bytes8(uint64(cid)), uint8(ins.length), nOut);
        for (uint256 i; i < ins.length; ++i) {
            out = abi.encodePacked(out, bytes3(ins[i]));
        }
    }

    /// @dev `min(a, b) = mux(a < b, a, b)`, as two REFs and nothing else.
    ///      signals: 0,1 constants | 2..25 = a | 26..49 = b | REF cmp -> 50 | REF mux -> 51..74
    function _composedMin() internal pure returns (bytes memory) {
        uint24[] memory ab = new uint24[](2 * BITS);
        for (uint24 i; i < 2 * BITS; ++i) {
            ab[i] = 2 + i;
        }
        uint24[] memory muxIns = new uint24[](1 + 2 * BITS);
        muxIns[0] = uint24(2 + 2 * BITS); // the comparator's verdict
        for (uint24 i; i < 2 * BITS; ++i) {
            muxIns[1 + i] = 2 + i;
        }
        return abi.encodePacked(_ref(cidCmpConst(), ab, 1), _ref(cidMuxConst(), muxIns, uint8(BITS)));
    }

    // The ids are state, but `_composedMin` must be pure for the length assertion to be cheap,
    // so they are threaded through these two accessors instead.
    function cidCmpConst() internal pure returns (uint256) {
        return 3;
    }

    function cidMuxConst() internal pure returns (uint256) {
        return 4;
    }

    function _eval(uint256 id, uint256 a, uint256 b) internal view returns (uint256 v) {
        bytes memory inp = new bytes(6); // 48 bits, LSB-first: a then b
        for (uint256 i; i < 3; ++i) {
            inp[i] = bytes1(uint8(a >> (8 * i)));
            inp[3 + i] = bytes1(uint8(b >> (8 * i)));
        }
        bytes memory out = IProcessorFull(PROCESSOR).eval(id, inp);
        for (uint256 i = out.length; i > 0; --i) {
            v = (v << 8) | uint256(uint8(out[i - 1]));
        }
    }
}
