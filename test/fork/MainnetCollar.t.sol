// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {PayoffCircuit} from "../../src/PayoffCircuit.sol";
import {StampFactory} from "../../src/StampFactory.sol";
import {StampLens} from "../../src/StampLens.sol";
import {StampSeries} from "../../src/StampSeries.sol";
import {DenomKind, Instrument, Source, SourceKind} from "../../src/Types.sol";

interface IFeed {
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
}

interface ITapeOutFactory {
    function isCPU(address) external view returns (bool);
}

interface IProcessor {
    function ownerOf(uint256 id) external view returns (address);
    function circuitInfo(uint256 id) external view returns (uint256, uint256, uint256, uint256);
}

interface IMintable {
    function mint(address to, uint256 v) external;
}

/// @notice The other half of the live claim: the **deployed** Stamp factory settling against a
///         circuit **we compiled and own**, on a processor **we bought**.
///
/// `MainnetLive.t.sol` rehearses series 1, which settles against Cerebr's circuit 16 -- a
/// stranger's silicon, which is the sharper demonstration of section 4.2 and is left alone. This
/// rehearses series 2, which is the half a reader can follow all the way down:
///
///   * circuit 2 on the Stamp processor (section 3.19) is `min(x, 5,000,000)` over 24 bits,
///     proved on **all 16,777,216 inputs** against TAP-02's reference implementation by
///     `tools/compile_instruments.py`, and re-proved here on X Layer's own interpreter;
///   * with `expo = -6` against an 8-decimal feed, `x` is the BTC price in cents, so the strike
///     is a **$50,000.00 floor** and the weight is `min(price, 50,000) / price`;
///   * because we know the function, the test can compute the weight **independently** and
///     assert the vault agrees exactly -- which the series-1 rehearsal cannot do, since nobody
///     has a closed form for circuit 16.
contract MainnetCollarTest is Test {
    uint256 constant ONE = PayoffCircuit.ONE;

    StampFactory constant FACTORY = StampFactory(0x162942242A8DFED144fD7a756AA8c6c6849f999C);
    ITapeOutFactory constant TAPEOUT = ITapeOutFactory(0x1f09DAeFA827f02CBb40967cc91b259763760761);
    address constant PROCESSOR = 0xCc42b53B967F341534F285010F4ffF67107B958a;
    uint256 constant CIRCUIT = 2;
    address constant BTC_USD = 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4;
    address constant AUTHOR = 0x3Db269371064CE030856778340E2053a2d77e5fa;
    address constant LENS = 0xeC6dD80879aC41aDbC2e3c9d7a6f5DE4Fa669De7;

    uint8 constant BITS = 24;
    uint256 constant STRIKE_CENTS = 5_000_000; // $50,000.00

    address maker = makeAddr("maker");
    address taker = makeAddr("taker");

    function setUp() public {
        vm.createSelectFork("xlayer");
    }

    function test_rehearseTheCollarOnOurOwnProcessor() public {
        // --- the processor and the circuit are ours, and registrable
        assertTrue(TAPEOUT.isCPU(PROCESSOR), "registration rule 1: a real TapeOut processor");
        assertEq(IProcessor(PROCESSOR).ownerOf(CIRCUIT), AUTHOR, "the circuit NFT is ours");
        (uint256 nIn, uint256 nOut, uint256 nState, uint256 nGates) = IProcessor(PROCESSOR).circuitInfo(CIRCUIT);
        assertEq(nIn, BITS);
        assertEq(nOut, BITS);
        assertEq(nState, 0, "combinational");
        assertEq(nGates, 112, "the 112 gates the compiler emitted");

        (uint80 roundId, int256 answer,,,) = IFeed(BTC_USD).latestRoundData();
        uint256 cents = uint256(answer) / 1e6; // expo = -6
        emit log_named_uint("live BTC price, cents", cents);
        assertLt(cents, 1 << BITS, "and it fits in 24 bits without clamping");

        uint64 observeAt = uint64(block.timestamp) + 300;
        IERC20 coll = IERC20(address(new Stand("Stamp test collateral", "sCOLL", 6)));
        IERC20 quote = IERC20(address(new Stand("Stamp test quote", "sQUOTE", 6)));

        StampSeries s = FACTORY.create(coll, _instrument(observeAt));
        emit log_named_address("series", address(s));

        // The beacon behind OUR processor is the same renounced one every other processor on the
        // chain embeds (section 3.3), so owning the processor does not weaken this at all.
        assertTrue(s.interpreterFrozen(), "the interpreter behind our own circuit is ownerless too");
        assertTrue(s.pinIntact());

        // --- a real two-party trade
        IMintable(address(coll)).mint(maker, 1_000e6);
        IMintable(address(quote)).mint(taker, 1_000e6);
        vm.prank(maker);
        coll.approve(address(s), type(uint256).max);
        vm.prank(taker);
        quote.approve(address(s), type(uint256).max);

        vm.prank(maker);
        uint256 net = s.open(100e6, 1e6, quote);
        vm.prank(taker);
        s.take(maker, net, type(uint256).max);

        // --- settle, then check the vault against a weight computed here from first principles
        vm.warp(observeAt + 1);
        bytes[] memory proofs = new bytes[](1);
        proofs[0] = abi.encode(uint256(roundId));
        s.observe(proofs);

        uint256 num = cents < STRIKE_CENTS ? cents : STRIKE_CENTS; // min(price, 50,000)
        uint256 expected = (num < cents ? num : cents) * ONE / cents; // the envelope, then divide
        emit log_named_uint("w (1e18)", s.w());
        emit log_named_uint("expected", expected);
        emit log_named_uint("floor share, basis points", (s.w() * 10_000) / ONE);
        assertEq(s.w(), expected, "the vault's weight is min(price, 50,000) / price exactly");
        assertLe(s.w(), ONE, "I-3");

        vm.warp(block.timestamp + s.CHALLENGE_WINDOW());
        vm.prank(maker);
        uint256 sPaid = s.claimSenior(net, maker);
        vm.prank(taker);
        uint256 jPaid = s.claimJunior(net, taker);
        emit log_named_uint("floor paid ", sPaid);
        emit log_named_uint("upside paid", jPaid);
        assertLe(sPaid + jPaid, net, "I-1: never more than was deposited");
        assertGe(sPaid + jPaid, net - 1, "and at most one unit of dust left behind");
    }

    /// @notice A mis-declared exponent does not announce itself, and -- checked here rather than
    ///         assumed -- **the lens cannot catch it either**. What catches it is the terms.
    ///
    /// This test exists because the author of this instrument got `expo` backwards on the first
    /// attempt. `Observation._scale` computes `shift = decimals() + expo` and divides by
    /// `10 ** shift`, so `expo = -6` against an 8-decimal feed divides by 100 and leaves the BTC
    /// price in hundred-millionths -- past 24 bits, so `cap` clamps it. Clamping deliberately
    /// **never reverts** (the liveness half of section 5.7), so the series still settles, at
    /// `min(cap, strike) / cap` = 0.298. A weight of 0.298 is a perfectly plausible collar
    /// weight, and nothing on the settlement path can tell.
    ///
    /// The first version of this test asserted that the lens would expose it as a flat payoff
    /// curve. That was wrong, and the test failing is what established it: `StampLens._at`
    /// sweeps the **already-scaled** source value and applies only `cap`, never `expo`. So the
    /// curve is a function of the circuit's input domain, not of the feed's price, and it is
    /// byte-for-byte identical whichever exponent is declared. Section 5.9's claim is that the
    /// lens reports the function that will settle -- not that it reports what a price will be
    /// scaled to. Both halves are pinned below.
    ///
    /// The protection is therefore disclosure, not detection: `expo` is in the canonical terms
    /// (`StampTerms.canonical`), so it is in the digest, so it is in the series' address. A
    /// mis-scaled instrument is a *different instrument* that no one can silently re-point, and
    /// `tools/termsheet.py` prints the exponent it was created with. See section 14 item 16.
    function test_theLensCannotCatchAMisdeclaredExponent_butTheTermsDo() public {
        IERC20 coll = IERC20(address(new Stand("Stamp test collateral", "sCOLL", 6)));
        uint64 observeAt = uint64(block.timestamp) + 300;

        Instrument memory bad = _instrument(observeAt);
        bad.sources[0].expo = -6; // the mistake

        StampSeries wrong = FACTORY.create(coll, bad);
        StampSeries right = FACTORY.create(coll, _instrument(observeAt));
        StampLens lens = StampLens(LENS);

        // 1. The lens is blind to it: the two curves agree at every point.
        (, uint256[] memory badW,) = lens.payoffCurve(wrong, 4_000_000, 8_000_000, 5);
        (, uint256[] memory goodW,) = lens.payoffCurve(right, 4_000_000, 8_000_000, 5);
        for (uint256 i; i < badW.length; ++i) {
            assertEq(badW[i], goodW[i], "the payoff curve does not depend on the declared exponent");
        }
        assertEq(goodW[0], ONE, "both are pinned at ONE at or below the floor");
        assertTrue(goodW[4] < ONE, "and both fall away above it");

        // 2. The terms are not blind to it: a different exponent is a different instrument.
        assertTrue(address(wrong) != address(right), "a mis-scaled source is a different address");
        assertTrue(wrong.termsDigest() != right.termsDigest(), "and a different term-sheet digest");
        assertEq(wrong.sourceAt(0).expo, -6, "the declared exponent is readable on chain");
        assertEq(right.sourceAt(0).expo, -2, "and so is the correct one");
    }

    function _instrument(uint64 observeAt) internal pure returns (Instrument memory ins) {
        Source[] memory src = new Source[](1);
        src[0] = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: BTC_USD,
            bits: BITS,
            // `shift = decimals + expo`, so cents from an 8-decimal feed needs `shift = 6`,
            // i.e. expo = -2. (-6 gives shift = 2, which reads the price in hundred-millionths
            // and clamps straight to `cap`.)
            expo: -2,
            cap: type(uint24).max,
            offset: 0
        });
        ins = Instrument({
            processor: PROCESSOR,
            circuitId: CIRCUIT,
            sources: src,
            denomKind: DenomKind.Source, // the observation is its own denominator
            denomConst: 0,
            denomSource: 0,
            observeAt: observeAt,
            window: 1 days, // section 16.29: rounds on this feed are irregular
            fallbackDelay: 1 days + 2 hours,
            fallbackW: ONE,
            authorFeeBps: 0
        });
    }
}

/// @notice A stand-in collateral, openly mintable and labelled as one -- WBTC on X Layer has
///         about $126 of liquidity across every Uniswap v4 pool.
contract Stand is ERC20 {
    uint8 private immutable _d;

    constructor(string memory n, string memory s, uint8 d) ERC20(n, s) {
        _d = d;
    }

    function decimals() public view override returns (uint8) {
        return _d;
    }

    function mint(address to, uint256 v) external {
        _mint(to, v);
    }
}
