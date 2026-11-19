// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {stdJson} from "forge-std/StdJson.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {ITapeOutFactory, Instruments} from "../../src/Instrument.sol";
import {Observation, IAggregatorV3} from "../../src/Observation.sol";
import {PayoffCircuit} from "../../src/PayoffCircuit.sol";
import {SeriesDeployer} from "../../src/SeriesDeployer.sol";
import {StampDeploy} from "../../src/StampDeploy.sol";
import {IContainerOpener, StampFactory} from "../../src/StampFactory.sol";
import {StampSeries} from "../../src/StampSeries.sol";
import {DenomKind, Instrument, Source, SourceKind} from "../../src/Types.sol";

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

/// @notice Build-order step 8 and step 10, rehearsed end to end against X Layer mainnet state.
///
/// Nothing here is mocked. The collateral is the real **WBTC** on X Layer, the observation is
/// the real **Chainlink BTC/USD feed**, the payoff is the collar that
/// `tools/compile_instruments.py` compiled and verified on all 16,777,216 inputs, taped out onto a
/// real TapeOut processor and evaluated by TapeOut's own interpreter. The only things supplied
/// by the test are balances.
///
/// The instrument is economically coherent, which matters for the demo: a holder of WBTC keeps
/// the floor below $50,000 and sells everything above it.
contract FullTradeTest is Test {
    using stdJson for string;

    uint256 constant ONE = PayoffCircuit.ONE;

    ITapeOutFull constant TAPEOUT = ITapeOutFull(0x1f09DAeFA827f02CBb40967cc91b259763760761);
    IERC20 constant BEM = IERC20(0x60e62Efa9405d6873C5deaBD4E6CC91c25363952);
    IERC20 constant WBTC = IERC20(0xEA034fb02eB1808C2cc3adbC15f447B93CbE08e1); // 8 decimals
    IERC20 constant USDC = IERC20(0x74b7F16337b8972027F6196A17a631aC6dE26d22); // 6 decimals
    address constant BTC_USD = 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4;
    address constant OPENER = 0x536adD8F30f03b69f6fbF29d425A816A0dC50106;

    uint256 constant STRIKE_CENTS = 5_000_000; // $50,000.00
    uint32 constant BITS = 24;

    address author = makeAddr("author");
    address maker = makeAddr("maker");
    address taker = makeAddr("taker");

    StampFactory factory;
    StampSeries series;
    address processor;
    uint256 circuitId;

    uint80 roundId;
    uint256 roundPrice;
    uint64 roundTime;
    uint64 observeAt;

    function setUp() public {
        vm.createSelectFork("xlayer");

        // The real feed's latest round is the observation this series will settle against.
        (uint80 rid, int256 answer,, uint256 updatedAt,) = IAggregatorV3Full(BTC_USD).latestRoundData();
        roundId = rid;
        roundPrice = uint256(answer);
        roundTime = uint64(updatedAt);
        assertGt(roundPrice, 0, "the live feed should have a price");

        // Place the series' observation instant just after that round, and start the clock
        // before it, so the schedule is realistic rather than a day-wide window.
        observeAt = roundTime + 60;
        vm.warp(roundTime - 1 hours);

        _tapeOutTheCollar();
        (factory,) = StampDeploy.deployStamp(TAPEOUT_IF(), IContainerOpener(OPENER));
        series = factory.create(WBTC, _instrument());

        deal(address(WBTC), maker, 10e8); // 10 WBTC
        deal(address(USDC), taker, 1_000_000e6);
        vm.prank(maker);
        WBTC.approve(address(series), type(uint256).max);
        vm.prank(taker);
        USDC.approve(address(series), type(uint256).max);
    }

    function TAPEOUT_IF() internal pure returns (ITapeOutFactory) {
        return ITapeOutFactory(address(TAPEOUT));
    }

    function _tapeOutTheCollar() internal {
        bytes memory netlist = vm.readFile("tools/collar_btc_vectors.json").readBytes(".netlist");
        vm.deal(author, 1 ether);
        deal(address(BEM), author, 1e10);

        vm.startPrank(author);
        BEM.approve(address(TAPEOUT), type(uint256).max);
        TAPEOUT.createCPU("Stamp", "STMP", "Payoffs, stamped into silicon.", 1_000_000, 0);
        processor = TAPEOUT.cpuAt(TAPEOUT.cpuCount() - 1);
        ITransistors tr = ITransistors(IProcessorFull(processor).transistors());
        BEM.approve(address(tr), type(uint256).max);
        tr.mint(0, 112);
        circuitId =
            IProcessorFull(processor).tapeout{value: IProcessorFull(processor).TAPEOUT_FEE()}(netlist, BITS, BITS);
        vm.stopPrank();
    }

    function _instrument() internal view returns (Instrument memory ins) {
        Source[] memory src = new Source[](1);
        src[0] = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: BTC_USD,
            bits: uint8(BITS),
            expo: -2, // the feed has 8 decimals, so this is the price in whole cents
            cap: type(uint24).max,
            offset: 0
        });
        ins = Instrument({
            processor: processor,
            circuitId: circuitId,
            sources: src,
            denomKind: DenomKind.Source, // min(S,K)/S -- the observation is the denominator
            denomConst: 0,
            denomSource: 0,
            observeAt: observeAt,
            window: 3600,
            fallbackDelay: 3600 + 2 hours,
            fallbackW: ONE, // if nothing can be observed, the floor keeps the whole coin
            authorFeeBps: 25
        });
    }

    function _proofs() internal view returns (bytes[] memory p) {
        p = new bytes[](1);
        p[0] = abi.encode(uint256(roundId));
    }

    // ================================================================== the whole thing

    /// @notice Create, offer, take, settle, claim — on real contracts, with real decimals.
    function test_fullTrade_onRealWbtcAndRealFeed() public {
        assertEq(series.senior().decimals(), 8, "claims follow WBTC's 8 decimals, not 18");
        assertTrue(series.interpreterFrozen(), "the X Layer interpreter is ownerless");
        assertTrue(series.pinIntact());

        // --- the maker sells the upside above $50,000 for 200 USDC a coin
        vm.prank(maker);
        uint256 net = series.open(1e8, 200e6, USDC);
        assertEq(net, 1e8 - (1e8 * 25) / 10_000, "0.25% author fee off the top");
        assertEq(WBTC.balanceOf(address(series)), net, "I-1");
        assertEq(series.senior().totalSupply(), net);

        // --- a stranger takes the whole offer
        uint256 makerUsdcBefore = USDC.balanceOf(maker);
        vm.prank(taker);
        uint256 cost = series.take(maker, net, type(uint256).max);
        assertEq(USDC.balanceOf(maker) - makerUsdcBefore, cost, "paid straight to the maker");
        assertEq(USDC.balanceOf(address(series)), 0, "I-15: the vault never holds the quote");
        assertEq(series.junior().balanceOf(taker), net);

        // --- settlement, from the real round
        vm.warp(observeAt + 1);
        vm.prank(address(0xDEADBEEF)); // permissionless
        series.observe(_proofs());

        uint256 cents = roundPrice / 1e6;
        uint256 expectedW = (Math.min(cents, STRIKE_CENTS) * ONE) / cents;
        assertEq(series.w(), expectedW, "min(S,K)/S from the live price");
        assertEq(series.observedTs(), roundTime);
        emit log_named_uint("BTC price, cents", cents);
        emit log_named_uint("w (1e18)", series.w());

        // --- claims, after the challenge window
        vm.warp(block.timestamp + series.CHALLENGE_WINDOW());
        vm.prank(maker);
        uint256 floorPaid = series.claimSenior(net, maker);
        vm.prank(taker);
        uint256 upsidePaid = series.claimJunior(net, taker);

        // I-2, stated exactly. The two legs are burned by different people at different times,
        // so the junior leg cannot be computed as a remainder -- each claim floors on its own.
        // The sum is therefore at most the supply and at least one unit short of it, and the
        // shortfall stays in the contract forever. See ARCHITECTURE.md section 8.3.
        assertLe(floorPaid + upsidePaid, net, "the vault never pays out more than it holds");
        assertGe(floorPaid + upsidePaid, net - 1, "and at most one satoshi is left behind");
        assertEq(floorPaid, (net * expectedW) / ONE);
        assertLe(WBTC.balanceOf(address(series)), 1, "the dust, and nothing else");
        emit log_named_uint("dust left in the vault, sats", WBTC.balanceOf(address(series)));
        emit log_named_uint("floor paid, sats", floorPaid);
        emit log_named_uint("upside paid, sats", upsidePaid);
    }

    /// @notice The economics, stated as the holder would understand them.
    function test_theFloorIsWorthTheStrikeInDollars() public {
        vm.prank(maker);
        uint256 net = series.open(1e8, 200e6, USDC);
        vm.prank(taker);
        series.take(maker, net, type(uint256).max);
        vm.warp(observeAt + 1);
        series.observe(_proofs());
        vm.warp(block.timestamp + series.CHALLENGE_WINDOW());

        uint256 cents = roundPrice / 1e6;
        vm.prank(maker);
        uint256 sats = series.claimSenior(net, maker);

        // the floor leg, valued at the settlement price, is min(S, K) per coin
        uint256 floorValueCents = (sats * cents) / 1e8;
        uint256 expectCents = (net * Math.min(cents, STRIKE_CENTS)) / 1e8;
        assertApproxEqAbs(floorValueCents, expectCents, 2, "the floor is worth min(S,K)");
        emit log_named_uint("floor value, cents", floorValueCents);
    }

    /// @notice If nothing can be observed, the declared fallback runs and nobody loses principal.
    function test_whenNothingCanBeObserved_theFallbackReturnsTheFloor() public {
        vm.prank(maker);
        uint256 net = series.open(1e8, 200e6, USDC);
        vm.prank(taker);
        series.take(maker, net, type(uint256).max);

        vm.warp(uint256(observeAt) + series.fallbackDelay());
        vm.prank(address(0xDEADBEEF));
        series.settleFallback();
        assertEq(series.w(), ONE, "the declared fallback");
        assertTrue(series.isFinal());

        vm.prank(maker);
        assertEq(series.claimSenior(net, maker), net, "the floor keeps everything");
        vm.prank(taker);
        assertEq(series.claimJunior(net, taker), 0, "and the upside is worthless");
        assertEq(WBTC.balanceOf(address(series)), 0);
    }

    /// @notice A broken pin refuses settlement and leaves redeem open. Nobody loses principal.
    function test_aBrokenPinRefusesSettlementAndRedeemStaysOpen() public {
        vm.prank(maker);
        uint256 net = series.mint(1e8, maker);

        vm.etch(processor, hex"6001"); // the processor's code changes under us
        assertFalse(series.pinIntact());

        vm.warp(observeAt + 1);
        vm.expectRevert(StampSeries.PinBroken.selector);
        series.observe(_proofs());

        vm.prank(maker);
        series.redeem(net, maker);
        assertEq(WBTC.balanceOf(address(series)), 0, "principal returned in full");
    }
}

interface IAggregatorV3Full {
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
}

library Math {
    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }
}
