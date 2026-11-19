// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {stdJson} from "forge-std/StdJson.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {ITapeOutProcessor} from "../../src/ITapeOut.sol";

interface ITapeOutFactoryFull {
    function createCPU(string memory name, string memory symbol, string memory story, uint256 cap, uint256 mintPrice)
        external
        payable
        returns (address);
    function cpuCount() external view returns (uint256);
    function cpuAt(uint256 i) external view returns (address);
    function isCPU(address) external view returns (bool);
}

interface ITransistors {
    function mint(uint256 id, uint256 amount) external payable;
    function creator() external view returns (address);
    function balanceOf(address owner, uint256 id) external view returns (uint256);
    function mintPrice() external view returns (uint256);
    function protocolFee() external view returns (uint256);
}

interface IProcessorFull {
    function tapeout(bytes memory netlist, uint32 nIn, uint32 nOut) external payable returns (uint256);
    function transistors() external view returns (address);
    function TAPEOUT_FEE() external view returns (uint256);
    function eval(uint256 id, bytes memory inputs) external view returns (bytes memory);
    function circuitInfo(uint256 id) external view returns (uint256, uint256, uint256, uint256);
    function ownerOf(uint256 id) external view returns (address);
}

/// @notice Build-order step 6, rehearsed against the real TapeOut contracts on a fork.
///
/// Step 6 spends money and signs transactions, so everything that can fail is made to fail here
/// first: the CPU fee token and amount, the transistor mint, the burn, the tape-out, and -- the
/// part no off-chain tool can establish -- that **X Layer's own interpreter** computes
/// `min(x, K)` from the netlist `tools/compile_instruments.py` produced.
///
/// Step 5 proved the netlist correct on all 16,777,216 inputs against TAP-02's reference
/// implementation, and proved it well-formed by simulating `tapeout`. Neither of those is the
/// deployed evaluator. This is.
contract MainnetSequenceTest is Test {
    using stdJson for string;

    ITapeOutFactoryFull constant FACTORY = ITapeOutFactoryFull(0x1f09DAeFA827f02CBb40967cc91b259763760761);
    IERC20 constant BEM = IERC20(0x60e62Efa9405d6873C5deaBD4E6CC91c25363952);

    /// @dev What CPU #429 paid on 18 Nov 2026: 0.1 BEM, and no native value at all.
    uint256 constant CPU_FEE_BEM = 10_000_000; // BEM has 8 decimals

    /// @dev Minting transistors is **also** priced in BEM since the November fee migration, not
    ///      in OKB as Cerebr's October receipts show. The cost is the transistor contract's
    ///      `protocolFee()` per transaction plus `mintPrice()` per unit -- and `mintPrice` is a
    ///      parameter of `createCPU`, so on our own processor we set it, and we set it to zero.
    uint256 constant MINT_PRICE = 0;

    uint256 constant STRIKE = 22_000;
    uint32 constant BITS = 24;

    address author = makeAddr("stamp-author");
    bytes netlist;

    function setUp() public {
        vm.createSelectFork("xlayer");
        netlist = vm.readFile("tools/collar_vectors.json").readBytes(".netlist");
        assertEq(netlist.length, 784, "the committed collar netlist");
    }

    /// @notice The whole of step 6, in order, with nothing mocked but our own balances.
    function test_step6_createMintTapeoutAndEvaluate() public {
        vm.deal(author, 1 ether);
        deal(address(BEM), author, CPU_FEE_BEM * 10);

        uint256 before = FACTORY.cpuCount();

        // 1. create the processor. The fee is BEM, and `value` is zero.
        vm.startPrank(author);
        BEM.approve(address(FACTORY), type(uint256).max);
        address returned = FACTORY.createCPU("Stamp", "STMP", "Payoffs, stamped into silicon.", 1_000_000, MINT_PRICE);
        vm.stopPrank();

        // `createCPU` does not return the processor: the factory's own registry is where the
        // processor lives, and the return value is the paired transistor token. Worth pinning,
        // because taking the return value for the processor is an easy and silent mistake.
        assertEq(FACTORY.cpuCount(), before + 1, "the registry grew by one");
        address processor = FACTORY.cpuAt(before);
        assertTrue(processor != returned, "createCPU returns the transistor token, not the CPU");
        assertEq(IProcessorFull(processor).transistors(), returned, "and that is what it returns");
        assertTrue(FACTORY.isCPU(processor), "isCPU, which Stamp's registration rule 1 requires");
        assertEq(BEM.balanceOf(author), CPU_FEE_BEM * 9, "exactly 0.1 BEM left the author");

        // 2. mint the transistors the tape-out will burn. Paid in BEM, with no native value.
        ITransistors tr = ITransistors(IProcessorFull(processor).transistors());
        uint256 gates = 112;
        uint256 bemBefore = BEM.balanceOf(author);
        vm.startPrank(author);
        BEM.approve(address(tr), type(uint256).max);
        tr.mint(0, gates);
        vm.stopPrank();
        assertEq(tr.balanceOf(author, 0), gates, "112 transistors, one per gate");
        assertEq(
            bemBefore - BEM.balanceOf(author),
            tr.protocolFee(),
            "with mintPrice at zero, a mint costs only the protocol fee, per transaction"
        );

        // 3. tape out the collar.
        uint256 fee = IProcessorFull(processor).TAPEOUT_FEE();
        vm.prank(author);
        uint256 circuitId = IProcessorFull(processor).tapeout{value: fee}(netlist, BITS, BITS);

        assertEq(tr.balanceOf(author, 0), 0, "every transistor burned, one per gate");
        assertEq(IProcessorFull(processor).ownerOf(circuitId), author, "the circuit NFT is ours");
        _assertPinout(processor, circuitId, gates);

        // 4. the part only the chain can establish: does TapeOut's interpreter agree with the
        //    compiler? Every probe the exhaustive verification recorded, on the real evaluator.
        _assertProbes(processor, circuitId);
    }

    function _assertPinout(address processor, uint256 id, uint256 gates) internal view {
        (uint256 nIn, uint256 nOut, uint256 nState, uint256 nGates) = IProcessorFull(processor).circuitInfo(id);
        assertEq(nIn, BITS);
        assertEq(nOut, BITS);
        assertEq(nState, 0, "combinational, as StampFactory requires for now");
        assertEq(nGates, gates, "the chain counts the same 112 gates the compiler emitted");
    }

    function _assertProbes(address processor, uint256 id) internal view {
        string memory json = vm.readFile("tools/collar_vectors.json");
        for (uint256 i; i < 9; ++i) {
            string memory k = string.concat(".probes[", vm.toString(i), "]");
            if (!vm.keyExistsJson(json, k)) break;
            assertEq(
                _evalAt(processor, id, json.readUint(string.concat(k, ".x"))),
                json.readUint(string.concat(k, ".expected")),
                "the interpreter disagrees with the compiler"
            );
        }
        assertEq(_evalAt(processor, id, 19_000), 19_000, "below the strike: min is x");
        assertEq(_evalAt(processor, id, 25_000), STRIKE, "above it: min is K");
    }

    /// @notice Gas, measured on the real interpreter, against the model in section 3.5.
    function test_step6_evaluationGasMatchesTheCostModel() public {
        vm.deal(author, 1 ether);
        deal(address(BEM), author, CPU_FEE_BEM * 10);
        vm.startPrank(author);
        BEM.approve(address(FACTORY), type(uint256).max);
        FACTORY.createCPU("Stamp", "STMP", "s", 1_000_000, MINT_PRICE);
        address processor = FACTORY.cpuAt(FACTORY.cpuCount() - 1);
        ITransistors tr = ITransistors(IProcessorFull(processor).transistors());
        BEM.approve(address(tr), type(uint256).max);
        tr.mint(0, 112);
        uint256 id =
            IProcessorFull(processor).tapeout{value: IProcessorFull(processor).TAPEOUT_FEE()}(netlist, BITS, BITS);
        vm.stopPrank();

        uint256 g0 = gasleft();
        IProcessorFull(processor).eval(id, hex"000000");
        uint256 used = g0 - gasleft();
        uint256 predicted = 47_023 + 2_303 * 112;
        emit log_named_uint("measured eval gas", used);
        emit log_named_uint("cost model predicts", predicted);
        assertApproxEqRel(used, predicted, 0.25e18, "within 25% of the 37-circuit fit");
    }

    function _evalAt(address processor, uint256 id, uint256 x) internal view returns (uint256 v) {
        bytes memory inp = new bytes(3); // LSB-first, ceil(24/8)
        inp[0] = bytes1(uint8(x));
        inp[1] = bytes1(uint8(x >> 8));
        inp[2] = bytes1(uint8(x >> 16));
        bytes memory out = IProcessorFull(processor).eval(id, inp);
        assertEq(out.length, 3, "nOut = 24 bits");
        for (uint256 i = out.length; i > 0; --i) {
            v = (v << 8) | uint256(uint8(out[i - 1]));
        }
    }
}
