// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {stdJson} from "forge-std/StdJson.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {ITapeOutProcessor} from "../../src/ITapeOut.sol";

interface ITapeOutFull {
    function createCPU(string memory, string memory, string memory, uint256, uint256) external payable returns (address);
    function cpuCount() external view returns (uint256);
    function cpuAt(uint256) external view returns (address);
}

interface ITransistors {
    function mint(uint256, uint256) external payable;
    function balanceOf(address, uint256) external view returns (uint256);
}

interface IProcessorFull {
    function tapeout(bytes memory, uint32, uint32) external payable returns (uint256);
    function transistors() external view returns (address);
    function TAPEOUT_FEE() external view returns (uint256);
    function circuitInfo(uint256) external view returns (uint32, uint32, uint32, uint32);
    function eval(uint256, bytes calldata) external view returns (bytes memory);
}

/// @notice REF composition, measured against the real TapeOut contracts.
///
/// This is the test behind ARCHITECTURE.md section 6.5 -- "the component library, and why it is
/// the real product" -- and behind the one differentiator section 15.1 claims. The argument is
/// economic: a REF-composed circuit burns **zero** transistors, so the gates are paid for once
/// by whoever taped the component out and are free to every instrument that references it
/// afterwards. That turns a circuit into an asset with a cash flow rather than a cost.
///
/// The argument was previously supported by reading four live receipts. Here it is *performed*:
/// two generic components are taped out, a third circuit is composed from them with no gates of
/// its own, and the transistor balance is read before and after.
///
/// The components are **parameter-free**, which is the property that makes a component library
/// possible at all. A comparator with a strike baked into it would need one tape-out per strike.
/// `cmp` and `mux` compare and select between two *variable* operands, and a constant strike is
/// supplied by wiring an operand's bits to TAP-02's constant signals 0 and 1 -- which costs
/// nothing and is what `test_aComposedCollarCostsNoGatesAtAnyStrike` demonstrates.
contract RefCompositionTest is Test {
    using stdJson for string;

    ITapeOutFull constant TAPEOUT = ITapeOutFull(0x1f09DAeFA827f02CBb40967cc91b259763760761);
    IERC20 constant BEM = IERC20(0x60e62Efa9405d6873C5deaBD4E6CC91c25363952);

    uint32 constant BITS = 12;
    uint32 constant CMP_GATES = 156;
    uint32 constant MUX_GATES = 37;

    address author = makeAddr("author");
    address processor;
    ITransistors transistors;

    uint256 cidCmp;
    uint256 cidMux;
    uint256 cidMono;

    function setUp() public {
        vm.createSelectFork("xlayer");
        vm.deal(author, 1 ether);
        deal(address(BEM), author, 1e12);

        vm.startPrank(author);
        BEM.approve(address(TAPEOUT), type(uint256).max);
        TAPEOUT.createCPU("Stamp components", "STMPC", "A parameter-free component library.", 1_000_000, 0);
        processor = TAPEOUT.cpuAt(TAPEOUT.cpuCount() - 1);
        transistors = ITransistors(IProcessorFull(processor).transistors());
        BEM.approve(address(transistors), type(uint256).max);
        vm.stopPrank();

        cidCmp = _tapeout("tools/cmp12_vectors.json");
        cidMux = _tapeout("tools/mux12_vectors.json");
        cidMono = _tapeout("tools/minof2_vectors.json");
    }

    /// @dev Mint exactly the gates the netlist needs, then tape it out.
    function _tapeout(string memory path) internal returns (uint256 id) {
        string memory json = vm.readFile(path);
        bytes memory netlist = json.readBytes(".netlist");
        vm.startPrank(author);
        transistors.mint(0, json.readUint(".shape.gates"));
        id = IProcessorFull(processor).tapeout{value: IProcessorFull(processor).TAPEOUT_FEE()}(
            netlist, uint32(json.readUint(".shape.nIn")), uint32(json.readUint(".shape.nOut"))
        );
        vm.stopPrank();
    }

    /// @dev One TAP-02 REF record: `0x02` + cpu (20) + circuit id (8) + nIns (1) + nOut (1)
    ///      + nIns x 3-byte signal index. 31 + 3 * nIns bytes.
    function _ref(uint256 cid, uint24[] memory ins, uint8 nOut) internal view returns (bytes memory) {
        bytes memory out =
            abi.encodePacked(bytes1(0x02), bytes20(processor), bytes8(uint64(cid)), uint8(ins.length), nOut);
        for (uint256 i; i < ins.length; ++i) {
            out = abi.encodePacked(out, bytes3(ins[i]));
        }
        return out;
    }

    /// @dev `min(a, b)` as two REFs and no gates of its own.
    ///      signals: 0,1 constants | 2..13 = a | 14..25 = b | REF cmp -> 26 | REF mux -> 27..38
    function _composedMin() internal view returns (bytes memory) {
        uint24[] memory ab = new uint24[](2 * BITS);
        for (uint24 i; i < 2 * BITS; ++i) {
            ab[i] = 2 + i;
        }
        uint24[] memory muxIns = new uint24[](1 + 2 * BITS);
        muxIns[0] = uint24(2 + 2 * BITS); // the comparator's verdict
        for (uint24 i; i < 2 * BITS; ++i) {
            muxIns[1 + i] = 2 + i;
        }
        return abi.encodePacked(_ref(cidCmp, ab, 1), _ref(cidMux, muxIns, uint8(BITS)));
    }

    function _pack(uint256 a, uint256 b) internal pure returns (bytes memory) {
        uint256 word = a | (b << BITS);
        bytes memory out = new bytes(3); // 24 bits, LSB-first
        for (uint256 i; i < 2 * BITS; ++i) {
            if ((word >> i) & 1 == 1) out[i >> 3] |= bytes1(uint8(1 << (i & 7)));
        }
        return out;
    }

    function _read(bytes memory outBits) internal pure returns (uint256 v) {
        for (uint256 i; i < BITS; ++i) {
            if (uint8(outBits[i >> 3]) >> (i & 7) & 1 == 1) v |= (1 << i);
        }
    }

    // ================================================================== the measurement

    /// @notice THE test. Composing a circuit out of REFs burns no transistors.
    function test_aComposedCircuitBurnsZeroTransistors() public {
        uint256 before = transistors.balanceOf(author, 0);
        bytes memory composed = _composedMin();
        assertEq(composed.length, 209, "two REF records: (31+3*24) + (31+3*25)");

        vm.startPrank(author);
        uint256 cid =
            IProcessorFull(processor).tapeout{value: IProcessorFull(processor).TAPEOUT_FEE()}(composed, 2 * BITS, BITS);
        vm.stopPrank();

        assertEq(transistors.balanceOf(author, 0), before, "ZERO transistors burned");
        emit log_named_uint("transistors held before and after", before);

        // and the chain agrees about what it now contains
        (,, uint32 nState, uint32 gateCount) = IProcessorFull(processor).circuitInfo(cid);
        assertEq(nState, 0, "combinational");
        emit log_named_uint("circuitInfo gateCount for the composed circuit", gateCount);
        emit log_named_uint("cmp + mux, taped out separately", CMP_GATES + MUX_GATES);
    }

    /// @notice The monolithic tape-out, for contrast: it burns one transistor per gate.
    function test_aMonolithicCircuitBurnsOnePerGate() public {
        string memory json = vm.readFile("tools/minof2_vectors.json");
        bytes memory netlist = json.readBytes(".netlist");

        vm.startPrank(author);
        transistors.mint(0, 500);
        uint256 before = transistors.balanceOf(author, 0);
        IProcessorFull(processor).tapeout{value: IProcessorFull(processor).TAPEOUT_FEE()}(netlist, 2 * BITS, BITS);
        vm.stopPrank();

        assertEq(before - transistors.balanceOf(author, 0), 193, "193 gates, 193 transistors");
    }

    /// @notice The composed circuit computes the same function as the monolithic one, as judged
    ///         by TapeOut's own interpreter rather than by our evaluator.
    function test_theComposedCircuitAnswersIdenticallyToTheMonolithicOne() public {
        vm.startPrank(author);
        uint256 cid = IProcessorFull(processor).tapeout{value: IProcessorFull(processor).TAPEOUT_FEE()}(
            _composedMin(), 2 * BITS, BITS
        );
        vm.stopPrank();

        uint256[8] memory as_ = [uint256(0), 1, 4095, 0, 3, 5, 2048, 4094];
        uint256[8] memory bs = [uint256(0), 0, 4095, 4095, 5, 3, 2047, 4095];

        for (uint256 i; i < 8; ++i) {
            bytes memory input = _pack(as_[i], bs[i]);
            uint256 composed = _read(IProcessorFull(processor).eval(cid, input));
            uint256 mono = _read(IProcessorFull(processor).eval(cidMono, input));
            uint256 want = as_[i] < bs[i] ? as_[i] : bs[i];
            assertEq(composed, want, "the composed circuit computes min(a,b)");
            assertEq(composed, mono, "and agrees with the monolithic one");
        }
    }

    /// @notice What composition costs at evaluation time, measured rather than estimated.
    function test_whatAREFCostsToEvaluate() public {
        vm.startPrank(author);
        uint256 cid = IProcessorFull(processor).tapeout{value: IProcessorFull(processor).TAPEOUT_FEE()}(
            _composedMin(), 2 * BITS, BITS
        );
        vm.stopPrank();

        bytes memory input = _pack(1234, 2345);

        uint256 g0 = gasleft();
        IProcessorFull(processor).eval(cidMono, input);
        uint256 monoGas = g0 - gasleft();

        g0 = gasleft();
        IProcessorFull(processor).eval(cid, input);
        uint256 compGas = g0 - gasleft();

        emit log_named_uint("eval gas, monolithic (193 gates)", monoGas);
        emit log_named_uint("eval gas, composed (2 REFs, 0 own gates)", compGas);
        if (compGas > monoGas) {
            emit log_named_uint("the REF overhead, per REF", (compGas - monoGas) / 2);
        }
        assertLt(compGas, 5_000_000, "composition stays far inside one block either way");
    }

    /// @notice The finding that decides when composition is worth it, measured at 24 bits.
    ///
    /// A composed collar resolves to **385 gates** -- a generic `cmp24` (312) plus `mux24` (73)
    /// -- where a monolithic one is **112**. The difference is specialisation: comparing against
    /// a compile-time constant lets most of each bit's logic collapse, and a component that
    /// takes two variable operands cannot do that. So composition is not a free win. It trades
    /// the author's one-time transistor cost for a permanent, per-settlement gas cost.
    ///
    /// `minof2` is the opposite case and shows where composition does win outright: both
    /// operands really are variable, so there is nothing to specialise, the composed circuit
    /// resolves to exactly the monolithic gate count, and the author pays nothing.
    function test_composition_costsGasWhereMonolithicCouldSpecialise() public {
        uint256 cidCollarMono = _tapeout("tools/collar_btc_vectors.json");
        uint256 cidCollarComposed = _composeCollar24(5_000_000);

        (,,, uint32 composedGates) = IProcessorFull(processor).circuitInfo(cidCollarComposed);
        (,,, uint32 monoGates) = IProcessorFull(processor).circuitInfo(cidCollarMono);
        assertEq(composedGates, 385, "cmp24 (312) + mux24 (73), resolved");
        assertEq(monoGates, 112, "and a strike-specialised collar is 112");

        _compareEval(cidCollarComposed, cidCollarMono, 6_376_277 % (1 << 24), 5_000_000);

        emit log_named_uint("composed collar: gates", composedGates);
        emit log_named_uint("monolithic collar: gates", monoGates);
    }

    /// @dev Tape out cmp24, mux24, min24 = cmp+mux, and a collar = min with the strike wired to
    ///      TAP-02's constant signals. Returns the composed collar's circuit id.
    function _composeCollar24(uint256 strike) internal returns (uint256 cid) {
        uint256 cidCmp24 = _tapeout("tools/cmp24_vectors.json");
        uint256 cidMux24 = _tapeout("tools/mux24_vectors.json");

        uint24[] memory ab = new uint24[](48);
        for (uint24 i; i < 48; ++i) {
            ab[i] = 2 + i;
        }
        uint24[] memory muxIns = new uint24[](49);
        muxIns[0] = 50; // the comparator's verdict
        for (uint24 i; i < 48; ++i) {
            muxIns[1 + i] = 2 + i;
        }

        uint256 fee = IProcessorFull(processor).TAPEOUT_FEE();
        vm.startPrank(author);
        uint256 cidMin24 = IProcessorFull(processor).tapeout{value: fee}(
            abi.encodePacked(_ref(cidCmp24, ab, 1), _ref(cidMux24, muxIns, 24)), 48, 24
        );

        uint24[] memory ins = new uint24[](48);
        for (uint24 i; i < 24; ++i) {
            ins[i] = 2 + i;
            ins[24 + i] = (strike >> i) & 1 == 1 ? 1 : 0;
        }
        uint256 before = transistors.balanceOf(author, 0);
        cid = IProcessorFull(processor).tapeout{value: fee}(_ref(cidMin24, ins, 24), 24, 24);
        vm.stopPrank();
        assertEq(transistors.balanceOf(author, 0), before, "the composed collar burns nothing");
    }

    /// @dev Both forms must compute the same payoff, and this reports what each costs to run.
    function _compareEval(uint256 composedCid, uint256 monoCid, uint256 x, uint256 want) internal {
        bytes memory input = _pack24(x);

        uint256 g = gasleft();
        uint256 composed = _read24(IProcessorFull(processor).eval(composedCid, input));
        uint256 composedGas = g - gasleft();

        g = gasleft();
        uint256 mono = _read24(IProcessorFull(processor).eval(monoCid, input));
        uint256 monoGas = g - gasleft();

        assertEq(composed, mono, "the two forms compute the same payoff");
        assertEq(composed, want, "which above the strike is K");

        emit log_named_uint("composed collar: eval gas", composedGas);
        emit log_named_uint("monolithic collar: eval gas", monoGas);
        emit log_named_uint("the ratio, x100", (composedGas * 100) / monoGas);
        assertGt(composedGas, monoGas, "composition costs gas here, and the document now says so");
    }

    function _pack24(uint256 x) internal pure returns (bytes memory out) {
        out = new bytes(3);
        for (uint256 i; i < 24; ++i) {
            if ((x >> i) & 1 == 1) out[i >> 3] |= bytes1(uint8(1 << (i & 7)));
        }
    }

    function _read24(bytes memory bits) internal pure returns (uint256 v) {
        for (uint256 i; i < 24; ++i) {
            if (uint8(bits[i >> 3]) >> (i & 7) & 1 == 1) v |= (1 << i);
        }
    }

    /// @notice A collar at any strike costs its author the flat fee and no gates at all, because
    ///         the strike is wired to TAP-02's constant signals rather than compiled in.
    function test_aComposedCollarCostsNoGatesAtAnyStrike() public {
        // min12 must exist first, for the collar to reference
        vm.startPrank(author);
        uint256 cidMin = IProcessorFull(processor).tapeout{value: IProcessorFull(processor).TAPEOUT_FEE()}(
            _composedMin(), 2 * BITS, BITS
        );
        vm.stopPrank();

        uint256[3] memory strikes = [uint256(1), 2880, 4095];
        uint256 before = transistors.balanceOf(author, 0);

        for (uint256 s; s < 3; ++s) {
            uint24[] memory ins = new uint24[](2 * BITS);
            for (uint24 i; i < BITS; ++i) {
                ins[i] = 2 + i; // x, the observation
            }
            for (uint24 i; i < BITS; ++i) {
                // the strike, bit by bit, as signal 1 (constant one) or signal 0 (constant zero)
                ins[BITS + i] = (strikes[s] >> i) & 1 == 1 ? 1 : 0;
            }
            bytes memory collar = _ref(cidMin, ins, uint8(BITS));
            assertEq(collar.length, 103, "one REF record: 31 + 3 * 24");

            vm.startPrank(author);
            uint256 cid =
                IProcessorFull(processor).tapeout{value: IProcessorFull(processor).TAPEOUT_FEE()}(collar, BITS, BITS);
            vm.stopPrank();

            // and it really is min(x, K)
            for (uint256 x = 0; x < 4096; x += 409) {
                bytes memory input = new bytes(2);
                input[0] = bytes1(uint8(x & 0xff));
                input[1] = bytes1(uint8((x >> 8) & 0x0f));
                uint256 got = _read(IProcessorFull(processor).eval(cid, input));
                assertEq(got, x < strikes[s] ? x : strikes[s], "min(x, K) from a wired strike");
            }
        }

        assertEq(transistors.balanceOf(author, 0), before, "three strikes, zero transistors");
    }
}
