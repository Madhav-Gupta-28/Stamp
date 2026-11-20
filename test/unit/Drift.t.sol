// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {ITapeOutFactory} from "../../src/Instrument.sol";
import {PayoffCircuit} from "../../src/PayoffCircuit.sol";
import {StampDeploy} from "../../src/StampDeploy.sol";
import {IContainerOpener, StampFactory} from "../../src/StampFactory.sol";
import {StampSeries} from "../../src/StampSeries.sol";
import {DenomKind, Instrument, Source, SourceKind} from "../../src/Types.sol";
import {MockBeacon, MockFeed, MockInterpreter, MockOpener, MockTapeOutFactory, MockToken, ProxyCode} from "./Mocks.sol";

/// @notice The challenge rule, once observations have **their own** appointed instants.
///
/// With a single observation the rule was "the reading closest to `observeAt` wins". With a
/// declared path that rule stops meaning anything, because a reading appointed hours before
/// settlement is hours from `observeAt` and may still be perfectly placed. The rule is therefore
/// stated on **drift**: the distance from each reading to the instant *it* was appointed to,
/// maximised over the path, and a challenge must strictly reduce that maximum.
///
/// This file pins the max-rule, because it is the part with a sharp edge: a challenge that
/// improves one point of the path while making another worse must be refused, or a settler could
/// walk the observation around in circles and reset the challenge window forever.
///
/// Every timestamp here is chosen rather than observed, which is the point — the fork tests
/// settle real paths, and this one tests the arithmetic that decides between them.
contract DriftTest is Test {
    uint256 constant ONE = PayoffCircuit.ONE;
    uint64 constant OBSERVE_AT = 1_800_000_000;
    /// @dev 600s, so the two instants 1,800s apart keep disjoint windows -- registration rule
    ///      4c refuses anything closer than `2 * window`.
    uint32 constant WINDOW = 600;
    uint32 constant FALLBACK_DELAY = WINDOW + 2 hours;
    uint24 constant CAP12 = uint24((1 << 12) - 1);
    int32 constant EARLY = -1800; // the first point, half an hour before settlement
    address constant PROCESSOR = address(0xC0FFEE);

    StampFactory factory;
    StampSeries series;
    MockFeed feed;
    MockToken collateral;
    address maker = makeAddr("maker");

    function setUp() public {
        vm.warp(OBSERVE_AT - 1 days);

        feed = new MockFeed();
        collateral = new MockToken("Collateral", "COLL", 18);
        MockInterpreter interp = new MockInterpreter(4000, address(this), 24, 24, 0);
        MockBeacon beacon = new MockBeacon(address(interp));
        MockTapeOutFactory tapeOut = new MockTapeOutFactory();
        tapeOut.setCPU(PROCESSOR, true);
        vm.etch(PROCESSOR, ProxyCode.forBeacon(address(beacon)));
        vm.mockCall(PROCESSOR, abi.encodeWithSignature("circuitInfo(uint256)"), abi.encode(24, 24, 0, 171));
        vm.mockCall(PROCESSOR, abi.encodeWithSignature("netlist(uint256)"), abi.encode(hex"00"));
        vm.mockCall(PROCESSOR, abi.encodeWithSignature("ownerOf(uint256)"), abi.encode(address(this)));

        (factory,) =
            StampDeploy.deployStamp(ITapeOutFactory(address(tapeOut)), IContainerOpener(address(new MockOpener())));

        // one feed, read at two different appointed instants
        uint256 early = uint256(uint64(uint256(int256(uint256(OBSERVE_AT)) + EARLY)));
        feed.setRound(1, 1_000e8, early + 300); //            300s late, for the early instant
        feed.setRound(2, 1_000e8, uint256(OBSERVE_AT) - 100); // 100s early, for the late instant
        feed.setRound(3, 1_000e8, early + 50); //              50s late, for the early instant
        feed.setRound(4, 1_000e8, uint256(OBSERVE_AT) - 500); // 500s early, for the late instant
        feed.setRound(5, 1_000e8, uint256(OBSERVE_AT)); //     exactly on the late instant
        feed.setRound(6, 1_000e8, early); //                   exactly on the early instant

        series = factory.create(IERC20(address(collateral)), _instrument());
        collateral.mint(maker, 1_000e18);
        vm.startPrank(maker);
        collateral.approve(address(series), type(uint256).max);
        series.mint(100e18, maker);
        vm.stopPrank();
    }

    function _instrument() internal view returns (Instrument memory ins) {
        Source[] memory src = new Source[](2);
        src[0] = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: address(feed),
            bits: 12,
            expo: -2,
            cap: CAP12,
            offset: EARLY
        });
        src[1] = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: address(feed),
            bits: 12,
            expo: -2,
            cap: CAP12,
            offset: 0
        });
        ins = Instrument({
            processor: PROCESSOR,
            circuitId: 1,
            sources: src,
            denomKind: DenomKind.Constant,
            denomConst: 4095,
            denomSource: 0,
            observeAt: OBSERVE_AT,
            window: WINDOW,
            fallbackDelay: FALLBACK_DELAY,
            fallbackW: ONE,
            authorFeeBps: 0
        });
    }

    function _p(uint80 a, uint80 b) internal pure returns (bytes[] memory p) {
        p = new bytes[](2);
        p[0] = abi.encode(uint256(a));
        p[1] = abi.encode(uint256(b));
    }

    // ==================================================================

    /// @notice Drift is the **maximum** over the path, not a sum and not the final reading's.
    function test_driftIsTheWorstPlacedReading() public {
        vm.warp(OBSERVE_AT + 1);
        series.observe(_p(1, 2)); // 300s late, 100s early
        assertEq(series.observedDrift(), 300, "the worse of 300 and 100");
    }

    /// @notice Reducing the maximum is an improvement, even though the other point is untouched.
    function test_reducingTheMaximumIsAccepted() public {
        vm.warp(OBSERVE_AT + 1);
        series.observe(_p(1, 2));
        assertEq(series.observedDrift(), 300);

        series.challenge(_p(3, 2)); // the early point moves from 300s late to 50s late
        assertEq(series.observedDrift(), 100, "the other point is now the worst-placed one");
    }

    /// @notice And the floor is reachable: both readings exactly on their instants.
    function test_theBestAttainableDriftIsZero() public {
        vm.warp(OBSERVE_AT + 1);
        series.observe(_p(1, 2));
        series.challenge(_p(6, 5));
        assertEq(series.observedDrift(), 0, "both readings landed on their appointed instants");

        vm.expectRevert(abi.encodeWithSelector(StampSeries.NotAnImprovement.selector, OBSERVE_AT, OBSERVE_AT));
        series.challenge(_p(6, 5));
    }

    /// @notice THE sharp edge. Improving one point while worsening another is refused, because
    ///         the maximum did not fall. Without the max rule a settler could walk the
    ///         observation sideways forever, resetting the challenge window each time and
    ///         keeping the claims frozen.
    function test_improvingOnePointWhileWorseningAnotherIsRefused() public {
        vm.warp(OBSERVE_AT + 1);
        series.observe(_p(3, 2)); // drift 50 and 100 -> max 100
        assertEq(series.observedDrift(), 100);

        // round 1 is worse for the early point (300s) and round 5 is perfect for the late one.
        // One point improves to zero, the other degrades to 300. The maximum rises, so: refused.
        vm.expectRevert();
        series.challenge(_p(1, 5));
        assertEq(series.observedDrift(), 100, "the recorded observation is untouched");
        assertEq(series.challengeUntil(), uint64(block.timestamp) + uint64(series.CHALLENGE_WINDOW()));
    }

    /// @notice An equal maximum is not an improvement either, so there is no sideways move at all.
    function test_anEqualMaximumIsRefused() public {
        vm.warp(OBSERVE_AT + 1);
        series.observe(_p(1, 2)); // max 300
        // round 4 is 500s early for the late point -- worse than 300 -- and round 1 unchanged.
        vm.expectRevert();
        series.challenge(_p(1, 4));
        assertEq(series.observedDrift(), 300);
    }

    /// @notice A reading near `observeAt` cannot stand in for an earlier appointed instant. It
    ///         is refused outright, not merely out-competed -- which is registration rule 4c
    ///         doing its job, since disjoint windows mean one round serves exactly one point.
    function test_aReadingNearSettlementCannotStandInForAnEarlierInstant() public {
        vm.warp(OBSERVE_AT + 1);
        // round 5 sits exactly at observeAt, 1,800s from the early point's instant and far
        // outside its 600s window. Fault.OutsideWindow == 5.
        vm.expectRevert(abi.encodeWithSelector(StampSeries.ObservationFaulted.selector, uint256(0), uint8(5)));
        series.observe(_p(5, 5));

        // the properly-placed path settles
        series.observe(_p(3, 5));
        assertEq(series.observedDrift(), 50);
    }

    /// @notice With one source and a zero offset, drift is exactly the old rule. The
    ///         generalisation must not have changed the single-observation behaviour.
    function test_theSingleSourceRuleIsUnchanged() public {
        Instrument memory ins = _instrument();
        Source[] memory one = new Source[](1);
        one[0] = ins.sources[1];
        one[0].bits = 24;
        one[0].cap = (1 << 24) - 1;
        ins.sources = one;
        StampSeries s = factory.create(IERC20(address(collateral)), ins);

        vm.warp(OBSERVE_AT + 1);
        bytes[] memory p = new bytes[](1);
        p[0] = abi.encode(uint256(2)); // 100s early
        s.observe(p);
        assertEq(s.observedDrift(), 100, "|updatedAt - observeAt|, as it always was");

        p[0] = abi.encode(uint256(5)); // exact
        s.challenge(p);
        assertEq(s.observedDrift(), 0);
    }
}
