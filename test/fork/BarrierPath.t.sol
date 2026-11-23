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
import {DenomKind, Instrument, Source, SourceKind} from "../../src/Types.sol";

interface ITransistors {
    function mint(uint256, uint256) external payable;
}

interface IProcessorFull {
    function tapeout(bytes memory, uint32, uint32) external payable returns (uint256);
    function transistors() external view returns (address);
    function TAPEOUT_FEE() external view returns (uint256);
}

interface IFeed {
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
    function getRoundData(uint80) external view returns (uint80, int256, uint256, uint256, uint80);
}

/// @notice A **barrier knock-out**, settled on a real four-point price path, with no latch and
///         nothing monitoring the price.
///
/// This is the row ARCHITECTURE.md section 6.4 called impossible for a venue with a menu, and it
/// is the one the specification had listed as needing `nLatch = 1`. That framing was the error.
/// A barrier is only stateful if the path is **unbounded** — if the question is "has the price
/// ever touched B at any moment", you need something watching every moment, and that is a keeper,
/// which section 4.5 rejects as a matter of design.
///
/// Over a **declared, finite** schedule the question is a pure function of the readings at those
/// instants. So it is combinational, one settlement transaction answers it, and the instrument's
/// own terms say exactly which moments count. `Source.offset` is what lets the terms say it.
///
/// Both series below read the **same four real Chainlink rounds** and differ only in the barrier
/// level. One survives and pays; the other is knocked out and pays nothing. The path is what
/// separates them, which is the whole point.
contract BarrierPathTest is Test {
    using stdJson for string;

    uint256 constant ONE = PayoffCircuit.ONE;

    IERC20 constant BEM = IERC20(0x60e62Efa9405d6873C5deaBD4E6CC91c25363952);
    address constant WBTC = 0xEA034fb02eB1808C2cc3adbC15f447B93CbE08e1;
    address constant USDC = 0x74b7F16337b8972027F6196A17a631aC6dE26d22;
    IFeed constant BTC_USD = IFeed(0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4);

    uint8 constant BITS = 17; // dollars; 131,071 is the cap, and BTC fits
    uint24 constant CAP = uint24((1 << BITS) - 1);
    uint32 constant POINTS = 4;
    uint32 constant WINDOW = 300;

    /// @dev The largest amount by which any test here moves a declared instant. The live
    ///      schedule is selected with this much slack beyond rule 4c's bound so that such a
    ///      move stays registrable whatever the feed's spacing happens to be.
    uint64 constant PERTURB = 60;
    uint256 constant STRIKE = 50_000;
    uint256 constant B_ALIVE = 45_000; // below every reading, so the floor survives
    uint256 constant B_KO = 62_700; // above the lowest reading, so it is knocked out

    StampFactory factory;
    StampLens lens;
    address processor;

    uint80[4] rounds;
    uint64[4] times;
    uint256[4] prices;
    uint64 observeAt;

    address maker = makeAddr("maker");
    address taker = makeAddr("taker");

    /// @dev The block this file forks at.
    ///
    ///      Pinned, and it has to be. `B_KO` is compiled **into** the netlist fixture -- the
    ///      barrier is a constant in the taped-out circuit, not a parameter -- so the test can
    ///      only demonstrate a knock-out while the live feed is still printing readings below
    ///      62,700. It was, when the fixture was built. On 23 November 2026 BTC/USD read
    ///      $63,838 and both barrier tests began failing: `_pathMin()` came back 62,967, the
    ///      path no longer breached its own barrier, and `./verify.sh` -- the command this
    ///      project tells judges to run -- exited non-zero for a reason that has nothing to do
    ///      with the code.
    ///
    ///      The comment in `setUp` already says "a fork test must not be a bet on mainnet's
    ///      timing (ARCHITECTURE.md section 16.29)". That lesson was applied to the *spacing*
    ///      of the rounds and not to their *level*, which is the same mistake one layer down.
    ///
    ///      Pinning mocks nothing. These are still four real Chainlink rounds read from real
    ///      X Layer state through the real feed; they are simply the same four every time,
    ///      which is what makes the assertion mean something. Everything else in the suite
    ///      still forks at latest, so a change to the chain is still caught.
    ///
    ///      This particular block is not arbitrary. It is the one at which the backward walk
    ///      below selects the path the specification quotes --
    ///      `$62,871 -> $63,210 -> $62,891 -> $62,532`, section 6.6 and the README's instrument
    ///      table -- so the documented numbers are now the numbers the suite actually reads,
    ///      permanently, instead of being true on the afternoon they were written. The path
    ///      straddles `B_KO`: three readings above it and the last one below, which is what
    ///      makes the knock-out a property of the *path* rather than of the final price.
    uint256 constant FORK_BLOCK = 76_348_032;

    function setUp() public {
        vm.createSelectFork("xlayer", FORK_BLOCK);

        // Four real rounds, oldest first, chosen so that consecutive appointed instants are
        // more than `2 * WINDOW` apart. Registration rule 4c requires that: closer together,
        // one reading would satisfy two points and the path would lose a sample
        // (`test_ATTACK_aSingleRoundCannotServeTwoPointsOfAPath`). Real feed rounds are
        // irregularly spaced -- the gaps here run from minutes to hours -- so the path is
        // selected by walking backwards and keeping only rounds that clear the spacing.
        //
        // The spacing demanded is `2 * WINDOW + PERTURB`, not `2 * WINDOW + 1`, because tests
        // below move an instant by up to `PERTURB` seconds to show that the schedule is part of
        // the terms. Requiring only the bare rule-4c margin made those tests depend on how
        // generously the live feed happened to be publishing that hour: with rounds 630s apart
        // the perturbation landed at 570s and registration rejected a schedule the test
        // intended to be valid. A fork test must not be a bet on mainnet's timing
        // (ARCHITECTURE.md section 16.29).
        (uint80 latest,,,,) = BTC_USD.latestRoundData();
        uint256 found;
        uint64 lastKept;
        for (uint80 back; back < 60 && found < 4; ++back) {
            (, int256 answer,, uint256 updatedAt,) = BTC_USD.getRoundData(latest - back);
            if (updatedAt == 0 || answer <= 0) continue;
            if (found != 0 && lastKept - uint64(updatedAt) <= 2 * uint64(WINDOW) + PERTURB) continue;
            // fill newest-first, then reverse
            rounds[3 - found] = latest - back;
            times[3 - found] = uint64(updatedAt);
            prices[3 - found] = uint256(answer) / 1e8;
            lastKept = uint64(updatedAt);
            ++found;
        }
        require(found == 4, "not enough well-spaced rounds on the feed");
        for (uint256 i; i < 4; ++i) {
            emit log_named_uint(string.concat("path[", vm.toString(i), "] $"), prices[i]);
        }
        require(times[0] < times[3], "the path must run forwards");

        // Settlement just after the newest reading, and the clock starts before the oldest one,
        // because registration refuses a schedule that reaches back before the instrument
        // existed -- an author who could observe the past could pick a path they already knew.
        observeAt = times[3] + 60;
        vm.warp(uint256(times[0]) - 1 hours);

        DeployXLayer script = new DeployXLayer();
        deal(address(BEM), DEFAULT_SENDER, 1e12);
        vm.deal(DEFAULT_SENDER, 1 ether);
        (processor,) = script.tapeoutPhase();
        (factory,) = script.stampPhase();
        lens = new StampLens();

        deal(WBTC, maker, 100e8);
        deal(USDC, taker, 10_000_000e6);
    }

    function _tapeout(string memory path) internal returns (uint256 id) {
        string memory json = vm.readFile(path);
        bytes memory netlist = json.readBytes(".netlist");
        vm.startPrank(DEFAULT_SENDER, DEFAULT_SENDER);
        ITransistors tr = ITransistors(IProcessorFull(processor).transistors());
        BEM.approve(address(tr), type(uint256).max);
        tr.mint(0, json.readUint(".shape.gates"));
        id = IProcessorFull(processor).tapeout{value: IProcessorFull(processor).TAPEOUT_FEE()}(
            netlist, uint32(json.readUint(".shape.nIn")), uint32(json.readUint(".shape.nOut"))
        );
        vm.stopPrank();
    }

    /// @dev Four sources on one feed, each appointed at the instant its round was published.
    ///      That is the declared path, and it lives in the instrument's terms.
    function _sources() internal view returns (Source[] memory src) {
        src = new Source[](POINTS);
        for (uint256 i; i < POINTS; ++i) {
            src[i] = Source({
                kind: SourceKind.AggregatorV3,
                feedId: bytes32(0),
                feed: address(BTC_USD),
                bits: BITS,
                expo: 0,
                cap: CAP,
                offset: int32(int256(uint256(times[i])) - int256(uint256(observeAt)))
            });
        }
    }

    function _series(uint256 circuitId) internal returns (StampSeries s) {
        s = factory.create(
            IERC20(WBTC),
            Instrument({
                processor: processor,
                circuitId: circuitId,
                sources: _sources(),
                denomKind: DenomKind.Source,
                denomConst: 0,
                denomSource: uint8(POINTS - 1), // the settlement reading is the denominator
                observeAt: observeAt,
                window: WINDOW,
                fallbackDelay: WINDOW + 2 hours,
                fallbackW: ONE,
                authorFeeBps: 0
            })
        );
        vm.prank(maker);
        IERC20(WBTC).approve(address(s), type(uint256).max);
        vm.prank(taker);
        IERC20(USDC).approve(address(s), type(uint256).max);
    }

    function _proofs() internal view returns (bytes[] memory p) {
        p = new bytes[](POINTS);
        for (uint256 i; i < POINTS; ++i) {
            p[i] = abi.encode(uint256(rounds[i]));
        }
    }

    function _fund(StampSeries s) internal returns (uint256 net) {
        vm.prank(maker);
        net = s.open(1e8, 100e6, IERC20(USDC));
        vm.prank(taker);
        s.take(maker, net, type(uint256).max);
    }

    function _pathMin() internal view returns (uint256 m) {
        m = prices[0];
        for (uint256 i = 1; i < 4; ++i) {
            if (prices[i] < m) m = prices[i];
        }
    }

    // ================================================================== the two outcomes

    /// @notice The barrier survives: the floor pays `min(S_final, K) / S_final`.
    function test_aBarrierThatSurvivesPaysTheCollar() public {
        StampSeries s = _series(_tapeout("tools/barrier_alive_vectors.json"));
        assertEq(s.sourceCount(), 4, "four declared observations");
        assertEq(s.thePin().nIn, 68, "17 bits x 4 points");
        assertGt(_pathMin(), B_ALIVE, "this test needs the path to stay above its barrier");

        uint256 net = _fund(s);
        vm.warp(observeAt + 1);
        s.observe(_proofs());

        uint256 expected = (Math.min(prices[3], STRIKE) * ONE) / prices[3];
        assertEq(s.w(), expected, "min(S_final, K) / S_final, the floor intact");
        assertLt(s.w(), ONE, "and a genuine interior split");
        emit log_named_uint("w, barrier alive (1e18)", s.w());

        vm.warp(block.timestamp + s.CHALLENGE_WINDOW());
        vm.prank(maker);
        uint256 floorPaid = s.claimSenior(net, maker);
        vm.prank(taker);
        uint256 upsidePaid = s.claimJunior(net, taker);
        assertLe(floorPaid + upsidePaid, net);
        assertGe(floorPaid + upsidePaid, net - 1);
    }

    /// @notice The barrier breaks: the floor is knocked out and pays nothing. Same four readings.
    function test_aBarrierThatBreaksPaysNothing() public {
        StampSeries s = _series(_tapeout("tools/barrier_ko_vectors.json"));
        assertLt(_pathMin(), B_KO, "this test needs the path to breach its barrier");

        uint256 net = _fund(s);
        vm.warp(observeAt + 1);
        s.observe(_proofs());

        assertEq(s.w(), 0, "knocked out: the numerator is zero, so the floor is worthless");
        emit log_named_uint("path minimum, $", _pathMin());

        vm.warp(block.timestamp + s.CHALLENGE_WINDOW());
        vm.prank(maker);
        assertEq(s.claimSenior(net, maker), 0);
        vm.prank(taker);
        assertEq(s.claimJunior(net, taker), net, "the upside takes the whole position");
        assertEq(IERC20(WBTC).balanceOf(address(s)), 0);
    }

    /// @notice The two differ **only** in the barrier, and the path decides between them. This is
    ///         the claim: a path-dependent payoff, settled in one transaction, with no monitor.
    function test_thePathIsWhatSeparatesThem() public {
        StampSeries alive = _series(_tapeout("tools/barrier_alive_vectors.json"));
        StampSeries ko = _series(_tapeout("tools/barrier_ko_vectors.json"));
        _fund(alive);
        _fund(ko);

        vm.warp(observeAt + 1);
        alive.observe(_proofs());
        ko.observe(_proofs());

        assertGt(alive.w(), 0, "survived");
        assertEq(ko.w(), 0, "knocked out");
        assertEq(alive.sourceCount(), ko.sourceCount(), "same schedule");
        assertEq(alive.observeAt(), ko.observeAt(), "same settlement instant");
        for (uint256 i; i < 4; ++i) {
            assertEq(alive.sourceAt(i).offset, ko.sourceAt(i).offset, "same declared path");
        }
    }

    /// @notice ATTACK, now refused structurally. A reading inside two appointed instants would
    ///         let a settler answer several points of a declared path with ONE round: every
    ///         reading genuine, `min(path)` collapsed to fewer samples than the terms advertise,
    ///         and a barrier that should have knocked out quietly not knocking out.
    ///
    /// The drift rule would expose it -- a collapsed path is badly placed, so a challenger could
    /// replace it -- but that makes the distinctness of a path depend on somebody watching.
    /// Registration rule 4c makes it structural instead: instants on one feed must be more than
    /// `2 * window` apart, so no round can serve two, and a path of n points is n readings or
    /// the instrument cannot be created at all.
    function test_ATTACK_aSingleRoundCannotServeTwoPointsOfAPath() public {
        // 1. the schedule this series actually has keeps every window disjoint
        for (uint256 i; i < 4; ++i) {
            for (uint256 j = i + 1; j < 4; ++j) {
                uint256 gap = uint256(int256(sourcesOf()[j].offset) - int256(sourcesOf()[i].offset));
                assertGt(gap, 2 * uint256(WINDOW), "rule 4c holds for the live schedule");
            }
        }

        // 2. so a duplicated reading is refused at settlement, not merely out-competed
        StampSeries s = _series(_tapeout("tools/barrier_ko_vectors.json"));
        _fund(s);
        vm.warp(observeAt + 1);

        bytes[] memory collapsed = new bytes[](4);
        collapsed[0] = abi.encode(uint256(rounds[0]));
        collapsed[1] = abi.encode(uint256(rounds[1]));
        collapsed[2] = abi.encode(uint256(rounds[1])); // round 1 offered for point 2 as well
        collapsed[3] = abi.encode(uint256(rounds[3]));
        vm.expectRevert(abi.encodeWithSelector(StampSeries.ObservationFaulted.selector, uint256(2), uint8(5)));
        s.observe(collapsed);
    }

    /// @notice An instrument whose appointed instants overlap cannot be registered at all, so
    ///         the author finds out rather than a holder. Exactly `2 * window` apart is still
    ///         refused: a round at the midpoint would sit on both boundaries.
    function test_registrationRefusesOverlappingInstants() public {
        uint256 cid = _tapeout("tools/barrier_alive_vectors.json");
        Source[] memory tight = _sources();
        tight[1].offset = tight[0].offset + int32(uint32(2 * WINDOW)); // exactly at the bound
        uint256 gap = uint256(int256(tight[1].offset) - int256(tight[0].offset));
        vm.expectRevert(
            abi.encodeWithSignature(
                "OverlappingInstants(uint256,uint256,uint256,uint32)", uint256(0), uint256(1), gap, WINDOW
            )
        );
        factory.create(IERC20(WBTC), _instrumentWith(cid, tight));

        // one second clear of the bound is accepted
        tight[1].offset += 1;
        factory.create(IERC20(WBTC), _instrumentWith(cid, tight));
    }

    /// @notice Two DIFFERENT feeds may share an instant -- that is an ordinary spread, not a
    ///         collapsed path, because one reading cannot answer for two feeds.
    function test_differentFeedsMayShareAnInstant() public {
        uint256 cid = _tapeout("tools/barrier_alive_vectors.json");
        Source[] memory src = _sources();
        src[1].feed = address(new SecondFeed());
        src[1].offset = src[0].offset; // the same moment, a different feed
        factory.create(IERC20(WBTC), _instrumentWith(cid, src));
    }

    function sourcesOf() internal view returns (Source[] memory) {
        return _sources();
    }

    // ================================================================== the rules that make it safe

    /// @notice A schedule reaching before the instrument existed is refused. Without this an
    ///         author could appoint instants whose readings they had already seen, and pick a
    ///         barrier they knew was or was not breached.
    function test_registrationRefusesASchedulePointingIntoThePast() public {
        uint256 cid = _tapeout("tools/barrier_alive_vectors.json");
        Source[] memory src = _sources();
        // reach back one second further than the clock allows
        src[0].offset = int32(int256(block.timestamp) - int256(uint256(observeAt)) - 1);

        vm.expectRevert(abi.encodeWithSignature("BadOffset(uint256,int32)", uint256(0), src[0].offset));
        factory.create(IERC20(WBTC), _instrumentWith(cid, src));
    }

    /// @notice An instant after settlement opens is refused too: the reading could not exist.
    function test_registrationRefusesAPositiveOffset() public {
        uint256 cid = _tapeout("tools/barrier_alive_vectors.json");
        Source[] memory src = _sources();
        src[0].offset = 1;
        vm.expectRevert(abi.encodeWithSignature("BadOffset(uint256,int32)", uint256(0), int32(1)));
        factory.create(IERC20(WBTC), _instrumentWith(cid, src));
    }

    /// @notice The declared path is part of the terms, so changing one instant is a different
    ///         instrument at a different address. Nobody can re-point a live series' schedule.
    function test_theScheduleIsPartOfTheTerms() public {
        uint256 cid = _tapeout("tools/barrier_alive_vectors.json");
        StampSeries a = factory.create(IERC20(WBTC), _instrumentWith(cid, _sources()));

        Source[] memory moved = _sources();
        moved[1].offset -= 60; // one instant, one minute earlier
        StampSeries b = factory.create(IERC20(WBTC), _instrumentWith(cid, moved));

        assertTrue(address(a) != address(b), "a different schedule is a different instrument");
        assertTrue(a.termsDigest() != b.termsDigest(), "and a different term-sheet digest");
    }

    /// @notice Each reading is judged against its **own** appointed instant, so a challenge
    ///         improves whichever point of the path is furthest from where it should have been.
    function test_theWorstPlacedPointOfThePathIsTheOneRecorded() public {
        StampSeries s = _series(_tapeout("tools/barrier_alive_vectors.json"));
        _fund(s);
        vm.warp(observeAt + 1);
        s.observe(_proofs());

        // Every source is appointed exactly at its round's timestamp, so every reading is
        // perfectly placed and the recorded drift is zero. That is the best attainable, which
        // is why no challenge can beat it.
        assertEq(s.observedDrift(), 0, "every point of the path landed on its appointed instant");
        assertEq(s.observedTs(), times[3], "ties keep the last, as the single-source rule did");

        vm.expectRevert(abi.encodeWithSelector(StampSeries.NotAnImprovement.selector, times[3], times[3]));
        s.challenge(_proofs());
    }

    /// @notice A badly-placed path can be challenged by a better-placed one, and the comparison
    ///         is per-source. This is the rule that would have been silently wrong if `challenge`
    ///         had kept measuring every reading against the global settlement instant: a reading
    ///         appointed 1.8 hours before settlement is 1.8 hours from `observeAt` and may still
    ///         be perfectly placed.
    function test_aBetterPlacedPathReplacesAWorseOne() public {
        // Appoint the oldest point slightly off its round, so a drift exists to improve on.
        uint256 cid = _tapeout("tools/barrier_alive_vectors.json");
        Source[] memory src = _sources();
        // Shift the oldest instant 120s EARLIER, so its own round is 120s late relative to it.
        // Earlier rather than later, because moving it towards its neighbour would breach the
        // disjointness rule 4c requires.
        src[0].offset -= 120;
        StampSeries s = factory.create(IERC20(WBTC), _instrumentWith(cid, src));
        vm.prank(maker);
        IERC20(WBTC).approve(address(s), type(uint256).max);
        vm.prank(maker);
        s.mint(1e8, maker);

        vm.warp(observeAt + 1);
        s.observe(_proofs());
        assertEq(s.observedDrift(), 120, "the oldest point is 120s from where it was appointed");
        assertEq(s.observedTs(), times[0], "and it is the worst-placed one, so it is recorded");

        // Replaying the identical path cannot improve on itself.
        vm.expectRevert(abi.encodeWithSelector(StampSeries.NotAnImprovement.selector, times[0], times[0]));
        s.challenge(_proofs());

        // But the round AFTER the oldest one is nearer to that appointed instant, if it is.
        (, int256 a2,, uint256 t2,) = BTC_USD.getRoundData(rounds[0] + 1);
        uint64 appointed = uint64(uint256(int256(uint256(observeAt)) + src[0].offset));
        uint64 dOld = appointed > times[0] ? appointed - times[0] : times[0] - appointed;
        uint64 dNew = appointed > uint64(t2) ? appointed - uint64(t2) : uint64(t2) - appointed;
        emit log_named_uint("appointed instant drift of the recorded path", dOld);
        if (a2 > 0 && t2 != 0 && dNew < dOld) {
            bytes[] memory better = _proofs();
            better[0] = abi.encode(uint256(rounds[0] + 1));
            s.challenge(better);
            assertEq(s.observedDrift(), dNew, "the drift strictly fell");
            assertLt(s.observedDrift(), 120);
            emit log_named_uint("drift improved to", s.observedDrift());
        } else {
            emit log_string("no nearer round exists on this feed; the refusal above is the test");
        }
    }

    /// @notice A proof for the wrong instant is refused: each source's reading must land inside
    ///         the window around its own appointed moment, not merely somewhere on the feed.
    function test_aReadingFromTheWrongInstantIsRefused() public {
        StampSeries s = _series(_tapeout("tools/barrier_alive_vectors.json"));
        _fund(s);
        vm.warp(observeAt + 1);

        bytes[] memory p = _proofs();
        p[0] = p[3]; // the newest reading offered for the oldest appointed instant
        // Fault.OutsideWindow == 5: the reading is real, the feed answered, and it is still
        // refused because it is not from the moment this source was appointed to.
        vm.expectRevert(abi.encodeWithSelector(StampSeries.ObservationFaulted.selector, uint256(0), uint8(5)));
        s.observe(p);
    }

    function _instrumentWith(uint256 cid, Source[] memory src) internal view returns (Instrument memory) {
        return Instrument({
            processor: processor,
            circuitId: cid,
            sources: src,
            denomKind: DenomKind.Source,
            denomConst: 0,
            denomSource: uint8(POINTS - 1),
            observeAt: observeAt,
            window: WINDOW,
            fallbackDelay: WINDOW + 2 hours,
            fallbackW: ONE,
            authorFeeBps: 0
        });
    }
}

/// @dev A second AggregatorV3, so a spread can be registered without two Chainlink feeds --
///      X Layer has only one usable push feed today (see the note at the top of this file).
contract SecondFeed {
    function decimals() external pure returns (uint8) {
        return 8;
    }

    function getRoundData(uint80 id) external view returns (uint80, int256, uint256, uint256, uint80) {
        return (id, 60_000e8, block.timestamp, block.timestamp, id);
    }
}

library Math {
    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }
}
