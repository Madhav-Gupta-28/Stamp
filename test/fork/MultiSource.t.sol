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
import {MockFeed} from "../unit/Mocks.sol";

interface ITapeOutFull {
    function cpuCount() external view returns (uint256);
    function cpuAt(uint256) external view returns (address);
}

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
}

/// @notice The **multi-source** settlement path, end to end, with the real interpreter.
///
/// Why this exists: `Observation.pack` was unit-tested with two sources, but no test had ever
/// *created and settled* a two-source series. So the whole chain after packing -- registration's
/// width arithmetic, `observe` with two proofs, the worst-timed-reading attribution in
/// `StampSeries._evaluate`, and `denomSource` actually selecting between observations -- ran
/// only ever with `n == 1`. Spread and basket (ARCHITECTURE.md section 6.4) rested on it.
///
/// The circuit is `minof2`: `num = min(a, b)` over two 12-bit observations, compiled and
/// verified on all 16,777,216 inputs and taped out onto a real TapeOut processor.
///
/// **On the second feed.** X Layer has exactly one usable Chainlink push feed today -- BTC/USD.
/// The feed registry at `0xfe32…5150` answers `getFeed` for no base this test could find, and
/// the only other aggregator in hand is the L2 sequencer uptime feed, which has 0 decimals and
/// would be refused at registration. So source 0 is the **real** Chainlink BTC/USD feed and
/// source 1 is a real `AggregatorV3` contract deployed here with a chosen price. Everything the
/// test is actually about -- two sources, the packing order, two proofs, the timestamp
/// attribution, the denominator selection -- is exercised against genuinely different values,
/// which `min(S, S)` on one feed repeated could not do: it would hide a transposition.
contract MultiSourceTest is Test {
    using stdJson for string;

    uint256 constant ONE = PayoffCircuit.ONE;

    ITapeOutFull constant TAPEOUT = ITapeOutFull(0x1f09DAeFA827f02CBb40967cc91b259763760761);
    IERC20 constant BEM = IERC20(0x60e62Efa9405d6873C5deaBD4E6CC91c25363952);
    address constant WBTC = 0xEA034fb02eB1808C2cc3adbC15f447B93CbE08e1;
    address constant USDC = 0x74b7F16337b8972027F6196A17a631aC6dE26d22;
    address constant BTC_USD = 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4;

    uint8 constant HALF = 12;
    uint24 constant CAP = uint24((1 << HALF) - 1); // 4,095
    uint256 constant MOCK_PRICE = 3_000; // the second observation, in whole dollars

    StampFactory factory;
    StampLens lens;
    address processor;
    uint256 circuitId;
    MockFeed second;

    uint80 roundId;
    uint64 roundTime;
    uint64 observeAt;
    uint80 constant MOCK_ROUND = 42;

    address maker = makeAddr("maker");
    address taker = makeAddr("taker");

    function setUp() public {
        vm.createSelectFork("xlayer");

        (uint80 rid,,, uint256 updatedAt,) = IFeed(BTC_USD).latestRoundData();
        roundId = rid;
        roundTime = uint64(updatedAt);
        observeAt = roundTime + 60;
        vm.warp(roundTime - 1 hours);

        DeployXLayer script = new DeployXLayer();
        deal(address(BEM), DEFAULT_SENDER, 1e10);
        vm.deal(DEFAULT_SENDER, 1 ether);
        (processor,) = script.tapeoutPhase();
        (factory,) = script.stampPhase();
        lens = new StampLens();
        circuitId = _tapeout("tools/minof2_vectors.json");

        // a real AggregatorV3 contract, with a round 30s before the appointed instant
        second = new MockFeed();
        second.setRound(MOCK_ROUND, int256(MOCK_PRICE * 1e8), uint256(observeAt) - 30);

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

    /// @dev Both sources read whole dollars (`expo = 0` against 8-decimal feeds) and both are
    ///      capped at 4,095. BTC is far above that, so source 0 clamps to the cap -- which is
    ///      itself a declared term of the instrument, and the only path in the suite that
    ///      exercises `Observation`'s clamp on real data.
    function _sources(bool realFirst) internal view returns (Source[] memory src) {
        src = new Source[](2);
        address a = realFirst ? BTC_USD : address(second);
        address b = realFirst ? address(second) : BTC_USD;
        src[0] = Source({
            kind: SourceKind.AggregatorV3, feedId: bytes32(0), feed: a, bits: HALF, expo: 0, cap: CAP, offset: 0
        });
        src[1] = Source({
            kind: SourceKind.AggregatorV3, feedId: bytes32(0), feed: b, bits: HALF, expo: 0, cap: CAP, offset: 0
        });
    }

    function _series(bool realFirst, uint8 denomSource) internal returns (StampSeries s) {
        s = factory.create(
            IERC20(WBTC),
            Instrument({
                processor: processor,
                circuitId: circuitId,
                sources: _sources(realFirst),
                denomKind: DenomKind.Source,
                denomConst: 0,
                denomSource: denomSource,
                observeAt: observeAt,
                window: 3600,
                fallbackDelay: 3600 + 2 hours,
                fallbackW: ONE,
                authorFeeBps: 0
            })
        );
        vm.prank(maker);
        IERC20(WBTC).approve(address(s), type(uint256).max);
        vm.prank(taker);
        IERC20(USDC).approve(address(s), type(uint256).max);
    }

    function _proofs(bool realFirst) internal view returns (bytes[] memory p) {
        p = new bytes[](2);
        p[0] = abi.encode(uint256(realFirst ? roundId : MOCK_ROUND));
        p[1] = abi.encode(uint256(realFirst ? MOCK_ROUND : roundId));
    }

    function _fund(StampSeries s) internal returns (uint256 net) {
        vm.prank(maker);
        net = s.open(1e8, 100e6, IERC20(USDC));
        vm.prank(taker);
        s.take(maker, net, type(uint256).max);
    }

    // ================================================================== the path under test

    /// @notice Two sources, two proofs, one settlement. `w = min(A,B)/A` with A the clamped BTC
    ///         reading and B the second feed, so the answer is neither endpoint.
    function test_twoSources_settleAndClaim() public {
        StampSeries s = _series(true, 0); // denominator is source 0
        assertEq(s.sourceCount(), 2);
        uint256 net = _fund(s);

        vm.warp(observeAt + 1);
        s.observe(_proofs(true));

        // A clamps to the cap, B is the second feed, and min picks B
        uint256 expected = (MOCK_PRICE * ONE) / CAP;
        assertEq(s.w(), expected, "min(A,B) / A");
        assertLt(s.w(), ONE, "and it is a genuine interior split, not an endpoint");
        emit log_named_uint("w (1e18)", s.w());

        vm.warp(block.timestamp + s.CHALLENGE_WINDOW());
        vm.prank(maker);
        uint256 floorPaid = s.claimSenior(net, maker);
        vm.prank(taker);
        uint256 upsidePaid = s.claimJunior(net, taker);
        assertLe(floorPaid + upsidePaid, net);
        assertGe(floorPaid + upsidePaid, net - 1);
        assertEq(floorPaid, (net * expected) / ONE);
    }

    /// @notice `denomSource` genuinely selects. The same circuit and the same observations give a
    ///         different weight depending only on which observation the instrument named.
    function test_denomSourceSelectsBetweenObservations() public {
        // both series must exist before the clock passes `observeAt`: registration refuses an
        // observation instant in the past, which is rule 7 doing its job.
        StampSeries a = _series(true, 0);
        StampSeries b = _series(true, 1);
        _fund(a);
        _fund(b);

        vm.warp(observeAt + 1);
        a.observe(_proofs(true));
        b.observe(_proofs(true));
        uint256 w0 = a.w();
        uint256 w1 = b.w();

        assertEq(w0, (MOCK_PRICE * ONE) / CAP, "denominator = the clamped BTC reading");
        assertEq(w1, ONE, "denominator = the second feed, which is also the minimum, so min/B == 1");
        assertTrue(w0 != w1, "the choice of denominator is load-bearing");
    }

    /// @notice Transposing the sources changes the answer, which is what proves the packing order
    ///         is real. `min(a,b)` is symmetric, so only the **denominator** can tell them apart
    ///         -- and it does: source 0 is BTC in one series and the second feed in the other.
    function test_transposingTheSourcesChangesTheOutcome() public {
        StampSeries realFirst = _series(true, 0);
        StampSeries mockFirst = _series(false, 0);
        assertTrue(address(realFirst) != address(mockFirst), "different terms, different address");

        _fund(realFirst);
        _fund(mockFirst);
        vm.warp(observeAt + 1);
        realFirst.observe(_proofs(true));
        mockFirst.observe(_proofs(false));

        assertEq(realFirst.w(), (MOCK_PRICE * ONE) / CAP, "min / clamped BTC");
        assertEq(mockFirst.w(), ONE, "min / the second feed");
        assertTrue(realFirst.w() != mockFirst.w(), "a transposition could not hide here");
    }

    /// @notice The observation is attributed to its **worst**-timed reading, so a challenge
    ///         improves the one furthest from the appointed instant. With one source this was
    ///         vacuous; with two it is the actual rule.
    function test_theWorstTimedOfTheTwoReadingsIsRecorded() public {
        StampSeries s = _series(true, 0);
        _fund(s);
        vm.warp(observeAt + 1);
        s.observe(_proofs(true));

        uint64 mockTs = uint64(observeAt) - 30;
        uint64 dReal = observeAt > roundTime ? observeAt - roundTime : roundTime - observeAt;
        uint64 dMock = observeAt - mockTs;
        assertEq(s.observedTs(), dReal >= dMock ? roundTime : mockTs, "the further of the two");
        assertEq(s.observedTs(), roundTime, "BTC's round is 60s away, the second feed's is 30s");
    }

    /// @notice A challenge must bring the worst reading closer, and is refused otherwise.
    function test_aChallengeMustImproveTheWorstReading() public {
        StampSeries s = _series(true, 0);
        _fund(s);
        vm.warp(observeAt + 1);
        s.observe(_proofs(true));
        uint64 before = s.observedTs();

        // the same proofs again are not an improvement
        vm.expectRevert(abi.encodeWithSelector(StampSeries.NotAnImprovement.selector, before, before));
        s.challenge(_proofs(true));

        // a second-feed round exactly at the appointed instant does not help either: the worst
        // reading is still BTC's, and it has not moved.
        second.setRound(99, int256(MOCK_PRICE * 1e8), observeAt);
        bytes[] memory better = new bytes[](2);
        better[0] = abi.encode(uint256(roundId));
        better[1] = abi.encode(uint256(99));
        vm.expectRevert(abi.encodeWithSelector(StampSeries.NotAnImprovement.selector, before, before));
        s.challenge(better);
    }

    function test_theProofCountMustMatchTheSourceCount() public {
        StampSeries s = _series(true, 0);
        _fund(s);
        vm.warp(observeAt + 1);

        bytes[] memory one = new bytes[](1);
        one[0] = abi.encode(uint256(roundId));
        vm.expectRevert(StampSeries.ProofCountMismatch.selector);
        s.observe(one);

        bytes[] memory three = new bytes[](3);
        vm.expectRevert(StampSeries.ProofCountMismatch.selector);
        s.observe(three);
    }

    /// @notice Registration refuses sources that do not fill the circuit's inputs exactly.
    function test_registrationRequiresTheSourcesToFillTheInputs() public {
        Source[] memory one = new Source[](1);
        one[0] = Source({
            kind: SourceKind.AggregatorV3, feedId: bytes32(0), feed: BTC_USD, bits: HALF, expo: 0, cap: CAP, offset: 0
        });
        Instrument memory ins = Instrument({
            processor: processor,
            circuitId: circuitId,
            sources: one,
            denomKind: DenomKind.Source,
            denomConst: 0,
            denomSource: 0,
            observeAt: observeAt,
            window: 3600,
            fallbackDelay: 3600 + 2 hours,
            fallbackW: ONE,
            authorFeeBps: 0
        });
        // 12 declared bits against a 24-input circuit
        vm.expectRevert(abi.encodeWithSignature("ObservationWidthMismatch(uint256,uint256)", 12, 24));
        factory.create(IERC20(WBTC), ins);

        // and a denominator that names a source which does not exist
        ins.sources = _sources(true);
        ins.denomSource = 2;
        vm.expectRevert(abi.encodeWithSignature("BadDenominator()"));
        factory.create(IERC20(WBTC), ins);
    }

    // ================================================================== the lens

    /// @notice The diagonal curve is flat at ONE on `minof2`, because `min(x,x)/x` is 1
    ///         everywhere. Asserted so nobody mistakes it for the payoff.
    function test_theDiagonalCurveIsFlatAndThatIsWhyPayoffCurveWithExists() public {
        StampSeries s = _series(true, 0);
        (, uint256[] memory ws, uint8[] memory faults) = lens.payoffCurve(s, 100, 4000, 9);
        for (uint256 i; i < ws.length; ++i) {
            assertEq(faults[i], 0);
            assertEq(ws[i], ONE, "min(x,x)/x == 1: one slice, and not the interesting one");
        }
    }

    /// @notice Holding the second observation still and varying the first gives the real shape:
    ///         `min(a, B)/a`, which rises to 1 at `a == B` and falls as `B/a` beyond it.
    function test_payoffCurveWith_showsTheActualShape() public {
        StampSeries s = _series(true, 0);
        uint256[] memory held = new uint256[](2);
        held[1] = MOCK_PRICE; // B fixed; the entry at `vary` is ignored

        (uint256[] memory xs, uint256[] memory ws, uint8[] memory faults) =
            lens.payoffCurveWith(s, held, StampLens.Sweep({vary: 0, from: 1000, to: 4000, points: 7}));

        for (uint256 i; i < xs.length; ++i) {
            assertEq(faults[i], 0);
            uint256 a = xs[i];
            uint256 want = ((a < MOCK_PRICE ? a : MOCK_PRICE) * ONE) / a;
            assertEq(ws[i], want, "min(a,B)/a, from the circuit");
        }
        assertEq(ws[0], ONE, "a = 1,000 is below B, so the floor keeps everything");
        assertLt(ws[6], ONE, "a = 4,000 is above it");
        for (uint256 i = 1; i < ws.length; ++i) {
            assertLe(ws[i], ws[i - 1], "non-increasing in the varied source");
        }
    }

    function test_payoffCurveWith_boundsItsInput() public {
        StampSeries s = _series(true, 0);
        uint256[] memory two = new uint256[](2);
        uint256[] memory one = new uint256[](1);

        vm.expectRevert("values");
        lens.payoffCurveWith(s, one, StampLens.Sweep({vary: 0, from: 1, to: 2, points: 2}));
        vm.expectRevert(bytes("vary"));
        lens.payoffCurveWith(s, two, StampLens.Sweep({vary: 2, from: 1, to: 2, points: 2}));
        vm.expectRevert("points");
        lens.payoffCurveWith(s, two, StampLens.Sweep({vary: 0, from: 1, to: 2, points: 513}));
        vm.expectRevert("range");
        lens.payoffCurveWith(s, two, StampLens.Sweep({vary: 0, from: 2, to: 1, points: 2}));
    }
}
