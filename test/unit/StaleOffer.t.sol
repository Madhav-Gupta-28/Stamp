// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {ITapeOutFactory} from "../../src/Instrument.sol";
import {PayoffCircuit} from "../../src/PayoffCircuit.sol";
import {IContainerOpener, StampFactory} from "../../src/StampFactory.sol";
import {StampDeploy} from "../../src/StampDeploy.sol";
import {StampSeries} from "../../src/StampSeries.sol";
import {DenomKind, Instrument, Source, SourceKind} from "../../src/Types.sol";
import {MockBeacon, MockFeed, MockInterpreter, MockOpener, MockTapeOutFactory, MockToken, ProxyCode} from "./Mocks.sol";

/// @notice A resting offer must not become a free option once the outcome is knowable.
///
/// The instrument observes at a fixed instant. From that instant the price exists, so the value
/// of each leg is determined -- whether or not anyone has called `observe` yet. An offer left
/// resting past that point can be taken by whoever notices first, at a price the maker set while
/// the outcome was still uncertain. That is not a market risk the maker accepted; it is a
/// window the contract should not leave open.
contract StaleOfferTest is Test {
    uint256 constant ONE = PayoffCircuit.ONE;
    uint256 constant STRIKE = 22_000;
    uint80 constant ROUND = 7;
    uint64 constant OBSERVE_AT = 2_000_000;

    address constant PROCESSOR = address(0xC1C1);
    address maker = address(0xA1);
    address sniper = address(0xBAD);

    MockToken collateral;
    MockToken usdc;
    MockFeed feed;
    StampSeries series;

    function setUp() public {
        collateral = new MockToken("NVIDIA xStock", "NVDAx", 18);
        usdc = new MockToken("USD Coin", "USDC", 6);
        feed = new MockFeed();
        MockTapeOutFactory tapeOut = new MockTapeOutFactory();
        MockOpener opener = new MockOpener();

        MockInterpreter impl = new MockInterpreter(STRIKE, address(0xA07), 24, 24, 0);
        MockBeacon beacon = new MockBeacon(address(impl));
        vm.etch(PROCESSOR, ProxyCode.forBeacon(address(beacon)));
        tapeOut.setCPU(PROCESSOR, true);

        (StampFactory factory,) =
            StampDeploy.deployStamp(ITapeOutFactory(address(tapeOut)), IContainerOpener(address(opener)));

        Source[] memory src = new Source[](1);
        src[0] = Source(SourceKind.AggregatorV3, bytes32(0), address(feed), 24, -2, type(uint24).max, 0);
        series = factory.create(
            IERC20(address(collateral)),
            Instrument({
                processor: PROCESSOR,
                circuitId: 1,
                sources: src,
                denomKind: DenomKind.Source,
                denomConst: 0,
                denomSource: 0,
                observeAt: OBSERVE_AT,
                window: 3600,
                fallbackDelay: 3600 + 2 hours,
                fallbackW: ONE,
                authorFeeBps: 0
            })
        );

        collateral.mint(maker, 1_000e18);
        usdc.mint(sniper, 1_000_000e6);
        vm.prank(maker);
        collateral.approve(address(series), type(uint256).max);
        vm.prank(sniper);
        usdc.approve(address(series), type(uint256).max);

        // The maker offers the upside at 5 USDC a leg, while the outcome is still uncertain.
        vm.prank(maker);
        series.open(100e18, 5e6, IERC20(address(usdc)));
    }

    /// @notice Before the observation instant, taking is the whole point.
    function test_take_worksBeforeTheObservationInstant() public {
        vm.warp(OBSERVE_AT - 1);
        vm.prank(sniper);
        series.take(maker, 100e18, 500e6);
        assertEq(series.junior().balanceOf(sniper), 100e18);
    }

    /// @notice At and after it, taking must be closed. The upside leg is worth 0.12 of the
    ///         collateral at $250 -- about 12 NVDAx, far more than the 500 USDC asked -- and
    ///         the sniper does not need `observe` to have been called to know that.
    function test_take_isClosedFromTheObservationInstant() public {
        feed.setRound(ROUND, int256(25_000 * 1e6), OBSERVE_AT); // $250, so w = 0.88
        vm.warp(OBSERVE_AT);

        vm.prank(sniper);
        vm.expectRevert(StampSeries.TradingClosed.selector);
        series.take(maker, 100e18, 500e6);
    }

    /// @notice And still closed after settlement, when the value is not merely knowable but
    ///         recorded on chain.
    function test_take_isClosedAfterSettlement() public {
        feed.setRound(ROUND, int256(25_000 * 1e6), OBSERVE_AT);
        vm.warp(OBSERVE_AT + 1);
        bytes[] memory p = new bytes[](1);
        p[0] = abi.encode(uint256(ROUND));
        series.observe(p);

        vm.prank(sniper);
        vm.expectRevert(StampSeries.TradingClosed.selector);
        series.take(maker, 100e18, 500e6);
    }

    /// @notice The maker can always retrieve escrowed legs, in every phase, so closing `take`
    ///         never strands them.
    function test_cancel_stillWorksAfterSettlement() public {
        feed.setRound(ROUND, int256(25_000 * 1e6), OBSERVE_AT);
        vm.warp(OBSERVE_AT + 1);
        bytes[] memory p = new bytes[](1);
        p[0] = abi.encode(uint256(ROUND));
        series.observe(p);
        vm.warp(OBSERVE_AT + 1 + series.CHALLENGE_WINDOW());

        vm.prank(maker);
        series.cancel(100e18);
        assertEq(series.junior().balanceOf(maker), 100e18);

        vm.prank(maker);
        uint256 paid = series.claimJunior(100e18, maker);
        assertEq(paid, 100e18 - (100e18 * 88) / 100, "and claim them");
    }

    /// @notice Minting is closed at the same instant and for the same reason.
    function test_mintAndOpen_areClosedFromTheObservationInstant() public {
        vm.warp(OBSERVE_AT);
        vm.startPrank(maker);
        vm.expectRevert(StampSeries.TradingClosed.selector);
        series.mint(1e18, maker);
        vm.expectRevert(StampSeries.TradingClosed.selector);
        series.open(1e18, 5e6, IERC20(address(usdc)));
        vm.stopPrank();
    }

    /// @notice Legs sent to the series outside the offer mechanism are stranded, not stealable.
    function test_donatedLegsCannotBeTakenOrCancelled() public {
        vm.prank(maker);
        series.mint(10e18, maker);
        IERC20 juniorLeg = IERC20(address(series.junior())); // cache: vm.prank covers one call
        vm.prank(maker);
        juniorLeg.transfer(address(series), 10e18); // a mistake, or a griefing attempt

        assertEq(series.junior().balanceOf(address(series)), 110e18);
        (uint256 escrowed,,) = series.offers(maker);
        assertEq(escrowed, 100e18, "the escrow does not count a donation");

        vm.prank(maker);
        vm.expectRevert(StampSeries.NothingToCancel.selector);
        series.cancel(110e18); // cannot cancel more than was escrowed

        vm.warp(OBSERVE_AT - 1);
        vm.prank(sniper);
        vm.expectRevert(StampSeries.NothingToTake.selector);
        series.take(maker, 110e18, type(uint256).max);
    }
}
