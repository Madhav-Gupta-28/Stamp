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

/// @notice How long can someone keep claims shut by challenging?
///
/// `challenge` refuses anything that does not **strictly** reduce `observedDrift`, which is what
/// stops the sideways walk (section 16.26). It then sets `challengeUntil = block.timestamp +
/// CHALLENGE_WINDOW`, and nothing caps how many times that may happen. So the question this file
/// answers with arithmetic rather than argument: given a feed with many rounds, how far can a
/// griefer push the moment claims open, and what does it cost them?
contract ChallengeGriefTest is Test {
    uint256 constant ONE = PayoffCircuit.ONE;
    uint64 constant OBSERVE_AT = 1_800_000_000;
    uint32 constant WINDOW = 600;
    uint32 constant FALLBACK_DELAY = WINDOW + 2 hours;
    uint24 constant CAP24 = uint24((1 << 24) - 1);
    address constant PROCESSOR = address(0xC0FFEE);

    StampFactory factory;
    StampSeries series;
    MockFeed feed;
    MockToken collateral;
    address maker = makeAddr("maker");
    address griefer = makeAddr("griefer");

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

        // One round per second of lateness, from `WINDOW` down to 1. Every one is a legitimate
        // reading inside the declared window, and each is strictly better placed than the last.
        for (uint80 k = 1; k <= WINDOW; ++k) {
            feed.setRound(k, 1_000e8, uint256(OBSERVE_AT) - k);
        }

        series = factory.create(IERC20(address(collateral)), _instrument());
        collateral.mint(maker, 1_000e18);
        vm.startPrank(maker);
        collateral.approve(address(series), type(uint256).max);
        series.mint(100e18, maker);
        vm.stopPrank();
    }

    function _instrument() internal view returns (Instrument memory ins) {
        Source[] memory src = new Source[](1);
        src[0] = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: address(feed),
            bits: 24,
            expo: -2,
            cap: CAP24,
            offset: 0
        });
        ins = Instrument({
            processor: PROCESSOR,
            circuitId: 1,
            sources: src,
            denomKind: DenomKind.Constant,
            denomConst: CAP24,
            denomSource: 0,
            observeAt: OBSERVE_AT,
            window: WINDOW,
            fallbackDelay: FALLBACK_DELAY,
            fallbackW: ONE,
            authorFeeBps: 0
        });
    }

    function _p(uint80 id) internal pure returns (bytes[] memory p) {
        p = new bytes[](1);
        p[0] = abi.encode(uint256(id));
    }

    /// @notice THE question. One challenge per hour, each one legitimate, each one strictly
    ///         better — how long are claims held shut?
    function test_GRIEF_oneChallengePerHourHoldsClaimsShut() public {
        vm.warp(OBSERVE_AT + 1);
        series.observe(_p(uint80(WINDOW))); // the worst legitimate reading: WINDOW seconds out
        assertEq(series.observedDrift(), WINDOW);

        uint256 opensAt = series.challengeUntil();
        uint256 n;
        // Walk the drift down one second at a time, waiting until just before the window shuts
        // each time, which is the cheapest way to buy the most delay per transaction.
        for (uint80 k = uint80(WINDOW) - 1; k >= 1; --k) {
            vm.warp(series.challengeUntil() - 1);
            vm.prank(griefer);
            series.challenge(_p(k));
            ++n;
            assertEq(series.observedDrift(), k, "each challenge is a real improvement");
        }

        uint256 heldFor = series.challengeUntil() - opensAt;
        emit log_named_uint("successful challenges", n);
        emit log_named_uint("hours claims were held shut beyond the first window", heldFor / 1 hours);
        assertFalse(series.isFinal(), "claims are still shut");

        // The bound, stated: one hour per distinct improving reading the feed can supply.
        assertEq(n, WINDOW - 1);
        assertApproxEqAbs(heldFor, (WINDOW - 1) * 1 hours, 1 hours);
    }

    /// @notice And the cheap version: the extension is measured from `block.timestamp`, not from
    ///         the existing deadline, so challenges inside one block buy no extra delay at all.
    function test_challengesInOneBlockDoNotCompound() public {
        vm.warp(OBSERVE_AT + 1);
        series.observe(_p(uint80(WINDOW)));
        uint256 first = series.challengeUntil();

        for (uint80 k = uint80(WINDOW) - 1; k >= uint80(WINDOW) - 20; --k) {
            vm.prank(griefer);
            series.challenge(_p(k));
        }
        assertEq(series.challengeUntil(), first, "twenty challenges in one block move nothing");
    }

    /// @notice The griefing has a floor it cannot pass: a reading exactly on the instant cannot
    ///         be improved on, so whoever wants the delay to stop can end it in one transaction.
    function test_anyoneCanEndItByPostingThePerfectReading() public {
        vm.warp(OBSERVE_AT + 1);
        series.observe(_p(uint80(WINDOW)));

        feed.setRound(9999, 1_000e8, uint256(OBSERVE_AT)); // exactly on the appointed instant
        series.challenge(_p(9999));
        assertEq(series.observedDrift(), 0, "zero drift");

        vm.expectRevert(abi.encodeWithSelector(StampSeries.NotAnImprovement.selector, OBSERVE_AT, OBSERVE_AT));
        series.challenge(_p(9999));

        vm.warp(series.challengeUntil());
        assertTrue(series.isFinal(), "and one hour later claims open, for good");
    }
}
