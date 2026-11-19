// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {ITapeOutFactory} from "../src/Instrument.sol";
import {PayoffCircuit} from "../src/PayoffCircuit.sol";
import {SeriesDeployer} from "../src/SeriesDeployer.sol";
import {StampDeploy} from "../src/StampDeploy.sol";
import {IContainerOpener, StampFactory} from "../src/StampFactory.sol";
import {StampSeries} from "../src/StampSeries.sol";
import {DenomKind, Instrument, Source, SourceKind} from "../src/Types.sol";

interface ITapeOutFull {
    function createCPU(string memory, string memory, string memory, uint256, uint256) external payable returns (address);
    function cpuCount() external view returns (uint256);
    function cpuAt(uint256) external view returns (address);
}

interface ITransistors {
    function mint(uint256, uint256) external payable;
    function protocolFee() external view returns (uint256);
}

interface IProcessorFull {
    function tapeout(bytes memory, uint32, uint32) external payable returns (uint256);
    function transistors() external view returns (address);
    function TAPEOUT_FEE() external view returns (uint256);
}

/// @notice The whole X Layer deployment, in the order it must happen.
///
///   PHASE=tapeout   create the Stamp processor, mint transistors, tape out the collar
///   PHASE=stamp     deploy SeriesDeployer + StampFactory and bind them
///   PHASE=series    create one series over a collateral, against a taped-out circuit
///
/// Each phase prints the addresses the next one needs, and reads what it needs from the
/// environment, so a mainnet session is three short transactions rather than one long one that
/// can half-fail. Rehearse any phase with `--fork-url $XLAYER_RPC` and no `--broadcast`.
///
/// Costs, measured in `test/fork/MainnetSequence.t.sol`:
///   tapeout phase   0.10 BEM (CPU) + 0.01 BEM (mint) + 0.0013 OKB (tape-out) + ~1.9M gas
///   stamp phase     ~12.5M gas
///   series phase    ~4M gas
contract DeployXLayer is Script {
    // X Layer mainnet. Every one verified live; see ARCHITECTURE.md section 17.
    ITapeOutFull constant TAPEOUT = ITapeOutFull(0x1f09DAeFA827f02CBb40967cc91b259763760761);
    IERC20 constant BEM = IERC20(0x60e62Efa9405d6873C5deaBD4E6CC91c25363952);
    address constant OPENER = 0x536adD8F30f03b69f6fbF29d425A816A0dC50106;
    address constant BTC_USD = 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4;
    address constant WBTC = 0xEA034fb02eB1808C2cc3adbC15f447B93CbE08e1;

    uint256 constant ONE = PayoffCircuit.ONE;
    uint32 constant BITS = 24;

    function run() external {
        runPhase(vm.envOr("PHASE", string("stamp")));
    }

    /// @dev The dispatch, callable directly so it can be tested without depending on process
    ///      environment, which `vm.setEnv` makes global and therefore order-dependent.
    function runPhase(string memory phase) public {
        require(block.chainid == 196, "X Layer only");
        bytes32 p = keccak256(bytes(phase));

        if (p == keccak256("tapeout")) tapeoutPhase();
        else if (p == keccak256("stamp")) stampPhase();
        else if (p == keccak256("series")) seriesPhase();
        else revert("PHASE must be tapeout, stamp or series");
    }

    // ------------------------------------------------------------------ phase 1

    /// @dev Public and returning its addresses, so `test/fork/DeployScript.t.sol` drives exactly
    ///      the code a mainnet session runs rather than a copy of it.
    function tapeoutPhase() public returns (address processor, uint256 circuitId) {
        string memory fixturePath = vm.envOr("FIXTURE", string("tools/collar_btc_vectors.json"));
        bytes memory netlist = vm.parseJsonBytes(vm.readFile(fixturePath), ".netlist");
        uint256 gates = vm.parseJsonUint(vm.readFile(fixturePath), ".shape.gates");
        console.log("netlist bytes", netlist.length);
        console.log("gates", gates);

        vm.startBroadcast();
        BEM.approve(address(TAPEOUT), type(uint256).max);
        // createCPU returns the transistor token, not the processor. See ARCHITECTURE.md 3.15.
        TAPEOUT.createCPU("Stamp", "STMP", "Payoffs, stamped into silicon.", 1_000_000, 0);
        processor = TAPEOUT.cpuAt(TAPEOUT.cpuCount() - 1);

        ITransistors tr = ITransistors(IProcessorFull(processor).transistors());
        BEM.approve(address(tr), type(uint256).max);
        tr.mint(0, gates);

        circuitId =
            IProcessorFull(processor).tapeout{value: IProcessorFull(processor).TAPEOUT_FEE()}(netlist, BITS, BITS);
        vm.stopBroadcast();

        console.log("PROCESSOR", processor);
        console.log("TRANSISTORS", address(tr));
        console.log("CIRCUIT_ID", circuitId);
        console.log("-> set PROCESSOR and CIRCUIT_ID for PHASE=series");
    }

    // ------------------------------------------------------------------ phase 2

    function stampPhase() public returns (StampFactory factory, SeriesDeployer deployer) {
        vm.startBroadcast();
        (factory, deployer) = StampDeploy.deployStamp(ITapeOutFactory(address(TAPEOUT)), IContainerOpener(OPENER));
        vm.stopBroadcast();

        require(deployer.factory() == address(factory), "bind failed");
        console.log("FACTORY", address(factory));
        console.log("DEPLOYER", address(deployer));
        console.log("-> set FACTORY for PHASE=series");
    }

    // ------------------------------------------------------------------ phase 3

    function seriesPhase() public returns (StampSeries series) {
        StampFactory factory = StampFactory(vm.envAddress("FACTORY"));
        address processor = vm.envAddress("PROCESSOR");
        uint256 circuitId = vm.envUint("CIRCUIT_ID");
        address collateral = vm.envOr("COLLATERAL", WBTC);
        uint64 observeAt = uint64(vm.envUint("OBSERVE_AT"));

        Source[] memory src = new Source[](1);
        src[0] = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: vm.envOr("FEED", BTC_USD),
            bits: uint8(BITS),
            expo: -2,
            cap: type(uint24).max,
            offset: 0
        });
        Instrument memory ins = Instrument({
            processor: processor,
            circuitId: circuitId,
            sources: src,
            denomKind: DenomKind.Source,
            denomConst: 0,
            denomSource: 0,
            observeAt: observeAt,
            window: uint32(vm.envOr("WINDOW", uint256(3600))),
            fallbackDelay: uint32(vm.envOr("FALLBACK_DELAY", uint256(3600 + 2 hours))),
            fallbackW: ONE,
            authorFeeBps: uint16(vm.envOr("AUTHOR_FEE_BPS", uint256(25)))
        });

        address predicted = factory.predict(collateral, ins);
        vm.startBroadcast();
        series = factory.create(IERC20(collateral), ins);
        vm.stopBroadcast();

        require(address(series) == predicted, "CREATE2 address did not match the prediction");
        console.log("SERIES", address(series));
        console.log("SENIOR", address(series.senior()));
        console.log("JUNIOR", address(series.junior()));
        console.log("CONTAINER", series.container());
        console.log("INTERPRETER_FROZEN", series.interpreterFrozen());
        console.log("OBSERVE_AT", series.observeAt());
    }
}
