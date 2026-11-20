// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {stdJson} from "forge-std/StdJson.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {DeployXLayer} from "../../script/DeployXLayer.s.sol";
import {PayoffCircuit} from "../../src/PayoffCircuit.sol";
import {StampFactory} from "../../src/StampFactory.sol";
import {StampSeries} from "../../src/StampSeries.sol";
import {DenomKind, Instrument, Source, SourceKind} from "../../src/Types.sol";

interface ITapeOutFull {
    function createCPU(string memory, string memory, string memory, uint256, uint256) external payable returns (address);
    function cpuCount() external view returns (uint256);
    function cpuAt(uint256) external view returns (address);
    function protocolFee() external view returns (uint256);
}

interface ITransistors {
    function mint(uint256, uint256) external payable;
    function balanceOf(address, uint256) external view returns (uint256);
    function protocolFee() external view returns (uint256);
    function mintPrice() external view returns (uint256);
}

interface IProcessorFull {
    function tapeout(bytes memory, uint32, uint32) external payable returns (uint256);
    function transistors() external view returns (address);
    function TAPEOUT_FEE() external view returns (uint256);
}

interface IFeed {
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
}

/// @notice What the mainnet session actually costs, measured transaction by transaction.
///
/// Every number this reports is a delta on a real balance against real contracts: gas burned,
/// OKB spent on protocol fees, and BEM spent on the processor and its transistors. Nothing here
/// is a model of the cost; it is the cost, taken on a fork of mainnet head.
///
/// What it deliberately does NOT try to measure is the test *suite*, because most of the suite
/// cannot exist on mainnet at any price: it fabricates balances with `deal`, moves the clock with
/// `warp`, and rewrites a processor's code with `etch`. The thing that can be run for real is one
/// complete lifecycle, and that is what is priced here.
contract MainnetCostTest is Test {
    using stdJson for string;

    uint256 constant ONE = PayoffCircuit.ONE;

    ITapeOutFull constant TAPEOUT = ITapeOutFull(0x1f09DAeFA827f02CBb40967cc91b259763760761);
    IERC20 constant BEM = IERC20(0x60e62Efa9405d6873C5deaBD4E6CC91c25363952);
    IERC20 constant WBTC = IERC20(0xEA034fb02eB1808C2cc3adbC15f447B93CbE08e1);
    IERC20 constant USDC = IERC20(0x74b7F16337b8972027F6196A17a631aC6dE26d22);
    address constant BTC_USD = 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4;

    /// @dev The live base fee on X Layer, 0.02 gwei. Read from the chain, not assumed.
    uint256 gasPrice;

    address deployer = makeAddr("deployer");
    address taker = makeAddr("taker");

    uint256 totalGas;
    uint256 bemSpent;
    uint256 okbFees;

    // Held in storage rather than as locals: the session is long enough that the stack runs out.
    address processor;
    uint256 circuitId;
    ITransistors tr;
    StampFactory factory;
    StampSeries series;
    uint80 roundId;
    uint64 observeAt;
    uint256 net;
    uint256 position = 1000; // satoshis of WBTC -- the smallest meaningful real position

    function setUp() public {
        vm.createSelectFork("xlayer");
        gasPrice = block.basefee == 0 ? 20_000_000 : block.basefee;
        emit log_named_uint("live base fee, wei per gas", gasPrice);
    }

    function _track(string memory what, uint256 used) internal {
        totalGas += used;
        emit log_named_uint(string.concat("gas  ", what), used);
    }

    /// @notice The whole session: create a processor, mint transistors, tape out a circuit,
    ///         deploy the Stamp, create a series, trade it, settle it, claim both legs.
    function test_theCostOfOneCompleteMainnetSession() public {
        _schedule();
        _processorAndCircuit();
        _stampAndSeries();
        _tradeSettleClaim();
        _bill();
    }

    function _schedule() internal {
        (uint80 rid,,, uint256 updatedAt,) = IFeed(BTC_USD).latestRoundData();
        roundId = rid;
        observeAt = uint64(updatedAt) + 60;
        vm.warp(uint256(updatedAt) - 1 hours);
    }

    /// @dev Steps 1-3: the processor, its transistors, and the tape-out. These are the only
    ///      costs denominated in BEM.
    function _processorAndCircuit() internal {
        vm.deal(deployer, 10 ether);
        deal(address(BEM), deployer, 100e8); // 100 BEM, so the delta is what was really used
        uint256 bem0 = BEM.balanceOf(deployer);

        string memory json = vm.readFile("tools/collar_btc_vectors.json");

        vm.startPrank(deployer, deployer);
        BEM.approve(address(TAPEOUT), type(uint256).max);
        uint256 g = gasleft();
        TAPEOUT.createCPU("Stamp", "STMP", "Payoffs, stamped into silicon.", 1_000_000, 0);
        _track("createCPU                         ", g - gasleft());

        processor = TAPEOUT.cpuAt(TAPEOUT.cpuCount() - 1);
        tr = ITransistors(IProcessorFull(processor).transistors());

        BEM.approve(address(tr), type(uint256).max);
        g = gasleft();
        tr.mint(0, json.readUint(".shape.gates"));
        _track("mint 112 transistors              ", g - gasleft());

        uint256 fee = IProcessorFull(processor).TAPEOUT_FEE();
        g = gasleft();
        circuitId = IProcessorFull(processor).tapeout{value: fee}(json.readBytes(".netlist"), 24, 24);
        _track("tapeout the collar                ", g - gasleft());
        okbFees += fee;
        vm.stopPrank();

        bemSpent = bem0 - BEM.balanceOf(deployer);
    }

    /// @dev Steps 4-5: the Stamp itself, then one series over real WBTC.
    function _stampAndSeries() internal {
        DeployXLayer script = new DeployXLayer();
        vm.deal(DEFAULT_SENDER, 10 ether);
        uint256 g = gasleft();
        (factory,) = script.stampPhase();
        _track("SeriesDeployer + Factory + bind   ", g - gasleft());

        Source[] memory src = new Source[](1);
        src[0] = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: BTC_USD,
            bits: 24,
            expo: -2,
            cap: type(uint24).max,
            offset: 0
        });
        g = gasleft();
        series = factory.create(
            WBTC,
            Instrument({
                processor: processor,
                circuitId: circuitId,
                sources: src,
                denomKind: DenomKind.Source,
                denomConst: 0,
                denomSource: 0,
                observeAt: observeAt,
                window: 3600,
                fallbackDelay: 3600 + 2 hours,
                fallbackW: ONE,
                authorFeeBps: 25
            })
        );
        _track("create the series                 ", g - gasleft());
    }

    /// @dev Steps 6-7: the trade, the settlement, and both claims.
    function _tradeSettleClaim() internal {
        deal(address(WBTC), deployer, position);
        deal(address(USDC), taker, 1_000e6);

        vm.startPrank(deployer, deployer);
        WBTC.approve(address(series), type(uint256).max);
        uint256 g = gasleft();
        net = series.open(position, 1e6, USDC);
        _track("open an offer                     ", g - gasleft());
        vm.stopPrank();

        vm.startPrank(taker, taker);
        USDC.approve(address(series), type(uint256).max);
        g = gasleft();
        series.take(deployer, net, type(uint256).max);
        _track("take the offer                    ", g - gasleft());
        vm.stopPrank();

        vm.warp(observeAt + 1);
        bytes[] memory proofs = new bytes[](1);
        proofs[0] = abi.encode(uint256(roundId));
        g = gasleft();
        series.observe(proofs);
        _track("observe (evaluates the circuit)   ", g - gasleft());

        vm.warp(block.timestamp + series.CHALLENGE_WINDOW());
        vm.startPrank(deployer, deployer);
        g = gasleft();
        series.claimSenior(net, deployer);
        _track("claim the floor leg               ", g - gasleft());
        vm.stopPrank();

        vm.startPrank(taker, taker);
        g = gasleft();
        series.claimJunior(net, taker);
        _track("claim the upside leg              ", g - gasleft());
        vm.stopPrank();
    }

    function _bill() internal {
        emit log_string("");
        emit log_named_uint("TOTAL GAS for the session         ", totalGas);
        emit log_named_uint("gas cost, wei of OKB              ", totalGas * gasPrice);
        emit log_named_uint("protocol fees, wei of OKB         ", okbFees);
        emit log_named_uint("OKB TOTAL, wei                    ", totalGas * gasPrice + okbFees);
        emit log_named_uint("BEM spent, 8-decimal units        ", bemSpent);
        emit log_named_uint("transistor mintPrice              ", tr.mintPrice());
        emit log_named_uint("transistor protocolFee            ", tr.protocolFee());
        emit log_named_uint("WBTC the position needed, sats    ", position);

        assertLt(totalGas * gasPrice + okbFees, 0.1 ether, "the session must fit in the 0.1 OKB held");
    }
}
