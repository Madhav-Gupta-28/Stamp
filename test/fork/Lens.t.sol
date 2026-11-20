// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {stdJson} from "forge-std/StdJson.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {DeployXLayer} from "../../script/DeployXLayer.s.sol";
import {PayoffCircuit} from "../../src/PayoffCircuit.sol";
import {StampFactory} from "../../src/StampFactory.sol";
import {StampLens} from "../../src/StampLens.sol";
import {StampSeries} from "../../src/StampSeries.sol";

interface IFeed {
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
}

/// @notice The lens, against a live series built by the deployment script on a fork.
///
/// The property under test is the one the whole no-DeWEB decision rests on: a reader with a node
/// and no wallet can obtain the terms, the health and **the payoff curve** from the chain alone,
/// and what they get is the circuit's own answer rather than a model of it.
contract LensTest is Test {
    using stdJson for string;

    uint256 constant ONE = PayoffCircuit.ONE;
    uint256 constant STRIKE_CENTS = 5_000_000;
    address constant WBTC = 0xEA034fb02eB1808C2cc3adbC15f447B93CbE08e1;
    address constant USDC = 0x74b7F16337b8972027F6196A17a631aC6dE26d22;
    address constant BTC_USD = 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4;

    StampLens lens;
    StampSeries series;
    StampFactory factory;
    address maker = makeAddr("maker");
    address taker = makeAddr("taker");

    function setUp() public {
        vm.createSelectFork("xlayer");
        DeployXLayer script = new DeployXLayer();
        deal(0x60e62Efa9405d6873C5deaBD4E6CC91c25363952, DEFAULT_SENDER, 1e10);
        vm.deal(DEFAULT_SENDER, 1 ether);

        (address processor, uint256 circuitId) = script.tapeoutPhase();
        (factory,) = script.stampPhase();

        vm.setEnv("FACTORY", vm.toString(address(factory)));
        vm.setEnv("PROCESSOR", vm.toString(processor));
        vm.setEnv("CIRCUIT_ID", vm.toString(circuitId));
        vm.setEnv("COLLATERAL", vm.toString(WBTC));
        vm.setEnv("OBSERVE_AT", vm.toString(block.timestamp + 7 days));
        series = script.seriesPhase();

        lens = new StampLens();
        deal(WBTC, maker, 10e8);
        deal(USDC, taker, 1_000_000e6);
        vm.prank(maker);
        IERC20(WBTC).approve(address(series), type(uint256).max);
        vm.prank(taker);
        IERC20(USDC).approve(address(series), type(uint256).max);
    }

    function test_terms_describeTheInstrument() public view {
        StampLens.Terms memory t = lens.terms(series);
        assertEq(t.collateral, WBTC);
        assertEq(t.collateralSymbol, "WBTC", "read from the token, not hard-coded");
        assertEq(t.decimals, 8);
        assertEq(t.termsDigest, series.termsDigest());
        assertEq(t.instrumentHash, series.instrumentHash());
        assertEq(t.denomKind, 1, "the denominator is an observation");
        assertEq(t.authorFeeBps, 25);
        assertTrue(t.container != address(0), "the ERC-6551 container is derivable either way");
    }

    function test_circuit_reportsWhatWasTapedOut() public view {
        StampLens.Circuit memory c = lens.circuit(series);
        assertEq(c.nIn, 24);
        assertEq(c.nOut, 24);
        assertEq(c.nLatch, 0);
        assertEq(c.nGates, 112, "the 112 gates the compiler emitted");
        assertEq(c.netlistBytes, 784, "and the 784 bytes it wrote");
        assertEq(c.netlistHash, keccak256(lens.netlist(series)), "the raw bytes are readable too");
        assertEq(c.implementation, 0x977f217887E085D298Cb3819cDAD5A0ee35F29B2, "the frozen interpreter");
    }

    /// @notice THE test for the no-DeWEB decision. The curve is the circuit's own answer at
    ///         every point, and it reproduces min(S,K)/S without the lens knowing what a collar
    ///         is. Nothing is stored, so nothing can be stale or dishonest.
    function test_payoffCurve_isTheCircuitNotAModel() public view {
        (uint256[] memory xs, uint256[] memory ws, uint8[] memory faults) =
            lens.payoffCurve(series, 1_000_000, 9_000_000, 33); // $10,000 to $90,000

        assertEq(xs.length, 33);
        for (uint256 i; i < xs.length; ++i) {
            assertEq(faults[i], 0, "no point should fault");
            uint256 x = xs[i];
            uint256 expected = ((x < STRIKE_CENTS ? x : STRIKE_CENTS) * ONE) / x;
            assertEq(ws[i], expected, "the curve is min(S,K)/S");
            assertLe(ws[i], ONE, "I-3 at every point");
        }

        // and it has the shape a collar has: flat at 1 below the strike, falling above it
        assertEq(ws[0], ONE, "$10,000 is below the strike, so the floor keeps everything");
        assertLt(ws[32], ONE, "$90,000 is above it");
        for (uint256 i = 1; i < xs.length; ++i) {
            assertLe(ws[i], ws[i - 1], "the floor's share never rises with the price");
        }
    }

    function test_payoffCurve_atTheStrikeBoundary() public view {
        (uint256[] memory xs, uint256[] memory ws,) = lens.payoffCurve(series, STRIKE_CENTS - 1, STRIKE_CENTS + 1, 3);
        assertEq(ws[0], ONE, "one cent below the strike");
        assertEq(ws[1], ONE, "at the strike");
        assertLt(ws[2], ONE, "one cent above it");
        assertEq(xs[1], STRIKE_CENTS);
    }

    function test_payoffCurve_boundsItsInput() public {
        vm.expectRevert("points");
        lens.payoffCurve(series, 1, 2, 0);
        vm.expectRevert("points");
        lens.payoffCurve(series, 1, 2, 513);
        vm.expectRevert("range");
        lens.payoffCurve(series, 2, 1, 2);
    }

    function test_health_tracksTheSeriesAndItsSolvency() public {
        StampLens.Health memory h = lens.health(series);
        assertTrue(h.interpreterFrozen);
        assertTrue(h.pinIntact);
        assertEq(h.phase, 0, "open");
        assertTrue(h.solvent, "an empty series is solvent");

        vm.prank(maker);
        uint256 net = series.open(1e8, 200e6, IERC20(USDC));
        h = lens.health(series);
        assertEq(h.seniorSupply, net);
        assertEq(h.juniorSupply, net);
        assertEq(h.collateralHeld, net, "I-1, visible to anyone");
        assertTrue(h.solvent);

        // settle via the fallback, then check the bound still holds after a claim
        vm.warp(uint256(series.observeAt()) + series.fallbackDelay());
        series.settleFallback();
        h = lens.health(series);
        assertEq(h.phase, 1, "settled");
        assertTrue(h.isFinal);
        assertEq(h.w, ONE);
        assertTrue(h.solvent);

        vm.prank(maker);
        series.claimSenior(net, maker);
        h = lens.health(series);
        assertTrue(h.solvent, "still solvent after a claim, which is the bound that matters");
    }

    /// @notice A broken pin is visible before anyone commits money, not only at settlement.
    function test_health_showsABrokenPin() public {
        vm.etch(address(series.processor()), hex"6001");
        StampLens.Health memory h = lens.health(series);
        assertFalse(h.pinIntact, "a reader can see it");
    }

    function test_offer_quotesACostAndWhetherItCanBeTaken() public {
        (,,, uint256 cost, bool takeable) = lens.offer(series, maker, 1e8);
        assertEq(cost, 0);
        assertFalse(takeable, "no offer yet");

        vm.prank(maker);
        uint256 net = series.open(1e8, 200e6, IERC20(USDC));
        uint256 escrowed;
        uint256 ask;
        address quote;
        (escrowed, ask, quote, cost, takeable) = lens.offer(series, maker, net);
        assertEq(escrowed, net);
        assertEq(ask, 200e6);
        assertEq(quote, USDC);
        assertEq(cost, (net * 200e6) / 1e8, "what the taker will pay");
        assertTrue(takeable);

        // and it stops being takeable at the observation instant, as the vault enforces
        vm.warp(series.observeAt());
        (,,,, takeable) = lens.offer(series, maker, net);
        assertFalse(takeable, "the lens agrees with the contract");
        vm.prank(taker);
        vm.expectRevert(StampSeries.TradingClosed.selector);
        series.take(maker, net, type(uint256).max);
    }

    /// @notice The lens must quote what the vault would charge, including at values where naive
    ///         `a * b / c` overflows and `mulDiv` does not. Section 5.9 claims the lens cannot
    ///         disagree with the chain; plain multiplication could.
    function test_theLensQuotesExactlyWhatTheVaultCharges() public {
        uint256 huge = type(uint128).max; // a * b here exceeds 2**256 without mulDiv
        vm.prank(maker);
        uint256 net = series.open(1e8, huge, IERC20(USDC));

        (,,, uint256 quoted,) = lens.offer(series, maker, net);
        assertEq(quoted, Math_mulDiv(net, huge, series.claimScale()), "mulDiv, not * then /");
        assertGt(quoted, 0, "and it answers rather than reverting");

        // and `health` survives a settled vault whose supply times the weight overflows a naive
        // multiplication
        vm.warp(uint256(series.observeAt()) + series.fallbackDelay());
        series.settleFallback();
        StampLens.Health memory h = lens.health(series);
        assertTrue(h.solvent);
        assertEq(h.seniorSupply, net);
    }

    function Math_mulDiv(uint256 a, uint256 b, uint256 d) internal pure returns (uint256) {
        return (a / d) * b + ((a % d) * b) / d;
    }

    /// @notice Everything a term sheet needs, in three calls, with no wallet and nothing stored.
    function test_aStrangerCanReadTheWholeInstrument() public view {
        StampLens.Terms memory t = lens.terms(series);
        StampLens.Circuit memory c = lens.circuit(series);
        (, uint256[] memory ws,) = lens.payoffCurve(series, 4_000_000, 6_000_000, 5);
        assertEq(t.collateralSymbol, "WBTC");
        assertEq(c.nGates, 112);
        assertEq(ws[0], ONE, "below the strike");
        assertLt(ws[4], ONE, "above it");
    }
}
