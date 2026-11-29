// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {Instruments, ITapeOutFactory} from "../../src/Instrument.sol";
import {Observation} from "../../src/Observation.sol";
import {PayoffCircuit} from "../../src/PayoffCircuit.sol";
import {StampFactory, IContainerOpener} from "../../src/StampFactory.sol";
import {SeriesDeployer} from "../../src/SeriesDeployer.sol";
import {StampDeploy} from "../../src/StampDeploy.sol";
import {StampSeries} from "../../src/StampSeries.sol";
import {StampClaim} from "../../src/StampClaim.sol";
import {DenomKind, Instrument, Source, SourceKind} from "../../src/Types.sol";
import {MockBeacon, MockFeed, MockInterpreter, MockOpener, MockTapeOutFactory, MockToken, ProxyCode} from "./Mocks.sol";

/// @notice The vault, end to end, against the real proxy -> beacon -> interpreter path and a
///         real collar payoff. Everything that moves collateral is here.
contract SeriesTest is Test {
    uint256 constant ONE = PayoffCircuit.ONE;
    uint256 constant STRIKE = 22_000; // $220.00 in cents
    uint24 constant CAP24 = type(uint24).max;
    uint80 constant ROUND = 7;
    uint64 constant OBSERVE_AT = 2_000_000;
    uint32 constant WINDOW = 3600;
    uint32 constant FALLBACK_DELAY = 3600 + 2 hours;

    address constant PROCESSOR = address(0xC1C1);
    address maker = address(0xA1);
    address taker = address(0xB2);
    address author = address(0xA07);

    MockToken collateral;
    MockToken usdc;
    MockFeed feed;
    MockTapeOutFactory tapeOut;
    MockOpener opener;
    StampFactory factory;
    StampSeries series;

    function setUp() public {
        collateral = new MockToken("NVIDIA xStock", "NVDAx", 18);
        usdc = new MockToken("USD Coin", "USDC", 6);
        feed = new MockFeed();
        tapeOut = new MockTapeOutFactory();
        opener = new MockOpener();

        // The genuine beacon proxy, pointing at a beacon that points at a collar interpreter.
        MockInterpreter impl = new MockInterpreter(STRIKE, author, 24, 24, 0);
        MockBeacon beacon = new MockBeacon(address(impl));
        vm.etch(PROCESSOR, ProxyCode.forBeacon(address(beacon)));
        tapeOut.setCPU(PROCESSOR, true);

        (factory,) = StampDeploy.deployStamp(ITapeOutFactory(address(tapeOut)), IContainerOpener(address(opener)));

        feed.setRound(ROUND, 25_000_00, OBSERVE_AT); // $250.00 at 8 decimals... see _price
        series = factory.create(IERC20(address(collateral)), _instrument(0));

        collateral.mint(maker, 1_000e18);
        usdc.mint(taker, 1_000_000e6);
        vm.prank(maker);
        collateral.approve(address(series), type(uint256).max);
        vm.prank(taker);
        usdc.approve(address(series), type(uint256).max);
    }

    /// @dev The feed has 8 decimals and the source declares expo -2, so the observation is the
    ///      price in whole cents: answer / 10^6.
    function _setPrice(uint256 dollars, uint256 cents, uint256 at) internal {
        int256 answer = int256((dollars * 100 + cents) * 1e6);
        feed.setRound(ROUND, answer, at);
    }

    function _instrument(uint16 feeBps) internal view returns (Instrument memory ins) {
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
            denomKind: DenomKind.Source, // the observation is the denominator: min(S,K)/S
            denomConst: 0,
            denomSource: 0,
            observeAt: OBSERVE_AT,
            window: WINDOW,
            fallbackDelay: FALLBACK_DELAY,
            fallbackW: ONE, // the floor keeps everything if nothing can be observed
            authorFeeBps: feeBps
        });
    }

    function _proofs(uint80 round) internal pure returns (bytes[] memory p) {
        p = new bytes[](1);
        p[0] = abi.encode(uint256(round));
    }

    /// @dev I-1, asserted after every operation that touches the balance.
    function _assertSolvent() internal view {
        uint256 bal = collateral.balanceOf(address(series));
        assertEq(series.senior().totalSupply(), bal, "I-1 senior");
        assertEq(series.junior().totalSupply(), bal, "I-1 junior");
    }

    // ================================================================== creation

    function test_create_isDeterministicAndRecorded() public view {
        assertEq(factory.seriesCount(), 1);
        assertEq(factory.seriesAt(0), address(series));
        assertEq(factory.predict(address(collateral), _instrument(0)), address(series), "CREATE2 is predictable");
        assertEq(series.instrumentHash(), Instruments.hash(_instrument(0)));
        assertEq(series.container(), opener.accountOf(PROCESSOR, 1), "the DeWEB container is recorded");
        assertTrue(series.termsDigest() != bytes32(0), "the terms are digested");
    }

    function test_create_namesTheClaimsAfterTheCollateral() public view {
        assertEq(series.senior().decimals(), 18, "one claim unit is one collateral unit");
        assertEq(series.junior().decimals(), 18);
        assertEq(series.senior().symbol(), string.concat("fNVDAx-", _tag(series.instrumentHash())), "floor symbol");
    }

    function test_create_refusesADuplicate() public {
        vm.expectRevert(abi.encodeWithSelector(StampFactory.AlreadyExists.selector, address(series)));
        factory.create(IERC20(address(collateral)), _instrument(0));
    }

    function test_create_refusesASequentialCircuitForNow() public {
        MockInterpreter seq = new MockInterpreter(STRIKE, author, 24, 24, 2);
        MockBeacon b = new MockBeacon(address(seq));
        address p2 = address(0xC2C2);
        vm.etch(p2, ProxyCode.forBeacon(address(b)));
        tapeOut.setCPU(p2, true);
        Instrument memory ins = _instrument(0);
        ins.processor = p2;
        vm.expectRevert(abi.encodeWithSelector(StampFactory.SequentialNotYetSupported.selector, uint32(2)));
        factory.create(IERC20(address(collateral)), ins);
    }

    function test_create_refusesCollateralThatIsNotAToken() public {
        Instrument memory ins = _instrument(0);
        ins.observeAt = OBSERVE_AT + 1; // a different instrument, so not a duplicate
        vm.expectRevert(abi.encodeWithSelector(StampFactory.CollateralNotAToken.selector, address(0xDEAD)));
        factory.create(IERC20(address(0xDEAD)), ins);
    }

    /// @notice I-10: nothing here is owner-gated, because nothing here has an owner.
    function test_noContractHasAnOwner() public view {
        (bool a,) = address(series).staticcall(abi.encodeWithSignature("owner()"));
        (bool b,) = address(factory).staticcall(abi.encodeWithSignature("owner()"));
        (bool c,) = address(series.senior()).staticcall(abi.encodeWithSignature("owner()"));
        assertFalse(a || b || c, "no owner() anywhere");
    }

    // ================================================================== the offer

    function test_open_mintsSeniorToMakerAndEscrowsJunior() public {
        vm.prank(maker);
        series.open(100e18, 5e6, IERC20(address(usdc)));

        assertEq(series.senior().balanceOf(maker), 100e18, "the maker keeps the floor");
        assertEq(series.junior().balanceOf(maker), 0, "and none of the upside");
        assertEq(series.junior().balanceOf(address(series)), 100e18, "which is escrowed");
        (uint256 escrowed, uint256 ask, address quote) = series.offers(maker);
        assertEq(escrowed, 100e18);
        assertEq(ask, 5e6);
        assertEq(quote, address(usdc));
        _assertSolvent();
    }

    /// @notice The whole trade, and the property that matters: the series never holds the quote.
    function test_take_paysTheMakerDirectly() public {
        vm.prank(maker);
        series.open(100e18, 5e6, IERC20(address(usdc)));

        vm.prank(taker);
        uint256 cost = series.take(maker, 40e18, 200e6);

        assertEq(cost, 200e6, "40 legs at 5 USDC");
        assertEq(usdc.balanceOf(maker), 200e6, "paid straight to the maker");
        assertEq(usdc.balanceOf(address(series)), 0, "I-15: the vault never holds the quote");
        assertEq(series.junior().balanceOf(taker), 40e18);
        (uint256 escrowed,,) = series.offers(maker);
        assertEq(escrowed, 60e18);
        _assertSolvent();
    }

    function test_take_partialFillsAccumulateToZero() public {
        vm.prank(maker);
        series.open(100e18, 1e6, IERC20(address(usdc)));
        address t2 = address(0xB3);
        usdc.mint(t2, 1_000e6);
        vm.prank(t2);
        usdc.approve(address(series), type(uint256).max);

        vm.prank(taker);
        series.take(maker, 40e18, 40e6);
        vm.prank(t2);
        series.take(maker, 40e18, 40e6);
        vm.prank(taker);
        series.take(maker, 20e18, 20e6);

        (uint256 escrowed,,) = series.offers(maker);
        assertEq(escrowed, 0, "the offer is exhausted exactly");
        vm.prank(taker);
        vm.expectRevert(StampSeries.NothingToTake.selector);
        series.take(maker, 1, 1e6);
    }

    function test_take_respectsMaxCost() public {
        vm.prank(maker);
        series.open(100e18, 5e6, IERC20(address(usdc)));
        vm.prank(taker);
        vm.expectRevert(abi.encodeWithSelector(StampSeries.CostAboveLimit.selector, 200e6, 199e6));
        series.take(maker, 40e18, 199e6);
    }

    function test_take_revertsOnZeroCost() public {
        vm.prank(maker);
        series.open(100e18, 1, IERC20(address(usdc))); // 1 wei of USDC per whole leg
        vm.prank(taker);
        vm.expectRevert(StampSeries.ZeroCost.selector);
        series.take(maker, 1e17, type(uint256).max); // 0.1 leg -> cost floors to 0
    }

    /// @notice `open` then `cancel` is exactly `mint`. The old design is this branch.
    function test_cancel_leavesTheMakerAbleToRedeem() public {
        vm.prank(maker);
        series.open(100e18, 5e6, IERC20(address(usdc)));
        vm.prank(maker);
        series.cancel(100e18);

        assertEq(series.junior().balanceOf(maker), 100e18);
        vm.prank(maker);
        series.redeem(100e18, maker);
        assertEq(collateral.balanceOf(maker), 1_000e18, "every token back");
        _assertSolvent();
    }

    function test_open_rejectsTheCollateralAsQuote() public {
        vm.prank(maker);
        vm.expectRevert(StampSeries.BadOffer.selector);
        series.open(100e18, 5e6, IERC20(address(collateral)));
    }

    function test_open_rejectsChangedTermsWhileEscrowed() public {
        vm.prank(maker);
        series.open(10e18, 5e6, IERC20(address(usdc)));
        vm.prank(maker);
        vm.expectRevert(StampSeries.OfferTermsDiffer.selector);
        series.open(10e18, 6e6, IERC20(address(usdc)));
        vm.prank(maker);
        series.open(10e18, 5e6, IERC20(address(usdc))); // same terms: adds to the escrow
        (uint256 escrowed,,) = series.offers(maker);
        assertEq(escrowed, 20e18);
    }

    /// @notice I-14: escrowed legs belong to the series and nobody can burn them.
    function test_escrowedLegs_cannotBeRedeemedByAnyone() public {
        vm.prank(maker);
        series.open(100e18, 5e6, IERC20(address(usdc)));
        vm.prank(maker);
        vm.expectRevert(); // the maker holds no junior legs
        series.redeem(100e18, maker);
    }

    // ================================================================== settlement

    function _settleAt(uint256 dollars, uint256 cents) internal {
        _setPrice(dollars, cents, OBSERVE_AT);
        vm.warp(OBSERVE_AT + 1);
        series.observe(_proofs(ROUND));
        vm.warp(OBSERVE_AT + 1 + series.CHALLENGE_WINDOW());
    }

    /// @notice The collar, above the strike: the floor keeps K/S and the upside keeps the rest.
    function test_settle_aboveTheStrike() public {
        vm.prank(maker);
        series.open(100e18, 5e6, IERC20(address(usdc)));
        vm.prank(taker);
        series.take(maker, 100e18, 500e6);

        _settleAt(250, 0); // S = $250, K = $220
        assertEq(series.w(), (22_000 * ONE) / 25_000, "w = min(S,K)/S = 0.88");

        vm.prank(maker);
        uint256 floorPaid = series.claimSenior(100e18, maker);
        vm.prank(taker);
        uint256 upsidePaid = series.claimJunior(100e18, taker);

        assertEq(floorPaid, (100e18 * 88) / 100, "the floor is worth min(S,K) = $220 a share");
        assertEq(upsidePaid, 100e18 - floorPaid, "and the upside is the remainder");
        assertEq(floorPaid + upsidePaid, 100e18, "I-2: conservation through the real path");
        assertEq(collateral.balanceOf(address(series)), 0, "nothing stranded");
    }

    /// @notice Below the strike, the floor keeps everything and the upside expires worthless.
    function test_settle_belowTheStrike() public {
        vm.prank(maker);
        series.mint(100e18, maker);
        _settleAt(190, 0);
        assertEq(series.w(), ONE, "w = 1");
        vm.prank(maker);
        assertEq(series.claimSenior(100e18, maker), 100e18);
        vm.prank(maker);
        assertEq(series.claimJunior(100e18, maker), 0, "worthless, but claimable");
    }

    function test_observe_isPermissionlessButNotEarly() public {
        _setPrice(250, 0, OBSERVE_AT);
        vm.expectRevert(StampSeries.TooEarly.selector);
        series.observe(_proofs(ROUND));

        vm.warp(OBSERVE_AT);
        vm.prank(address(0xDEADBEEF)); // a stranger
        series.observe(_proofs(ROUND));
        assertTrue(series.w() > 0);
    }

    function test_observe_refusesAnObservationOutsideTheWindow() public {
        _setPrice(250, 0, OBSERVE_AT + WINDOW + 1);
        vm.warp(OBSERVE_AT + 1);
        vm.expectRevert(
            abi.encodeWithSelector(StampSeries.ObservationFaulted.selector, 0, uint8(Observation.Fault.OutsideWindow))
        );
        series.observe(_proofs(ROUND));
    }

    function test_observe_cannotHappenTwice() public {
        _settleAt(250, 0);
        vm.expectRevert(StampSeries.NotOpen.selector);
        series.observe(_proofs(ROUND));
    }

    /// @notice I-9: a challenge must move the reading strictly closer to the appointed instant.
    function test_challenge_onlyAcceptsAStrictImprovement() public {
        _setPrice(250, 0, OBSERVE_AT + 600); // 600s late
        vm.warp(OBSERVE_AT + 1);
        series.observe(_proofs(ROUND));
        uint256 wBefore = series.w();

        // An equally-distant reading is refused.
        feed.setRound(8, int256(240_00 * 1e6), OBSERVE_AT - 600);
        bytes[] memory p8 = new bytes[](1);
        p8[0] = abi.encode(uint256(8));
        vm.expectRevert(
            abi.encodeWithSelector(StampSeries.NotAnImprovement.selector, OBSERVE_AT - 600, OBSERVE_AT + 600)
        );
        series.challenge(p8);

        // A closer one is accepted, and changes the recorded weight.
        feed.setRound(9, int256(240_00 * 1e6), OBSERVE_AT + 10);
        bytes[] memory p9 = new bytes[](1);
        p9[0] = abi.encode(uint256(9));
        series.challenge(p9);
        assertEq(series.observedTs(), OBSERVE_AT + 10);
        assertTrue(series.w() != wBefore, "a better reading changes the split");
    }

    /// @notice `observedProof` commits to the exact bytes the split was computed from.
    ///
    /// It is a public field that nothing read: not a test, not the front end. A settlement
    /// records which reading it used (`observedTs`) and what came out (`w`), but the only
    /// on-chain evidence of the *input* is this hash, and an unverified commitment is not a
    /// commitment. Pinned here so that a change to how proofs are hashed has to break a test.
    function test_observedProof_commitsToTheProofsAndMovesWithAChallenge() public {
        _setPrice(250, 0, OBSERVE_AT + 600); // 600s late, so there is room to improve on it
        vm.warp(OBSERVE_AT + 1);
        bytes[] memory first = _proofs(ROUND);
        series.observe(first);

        assertEq(series.observedProof(), keccak256(abi.encode(first)), "commits to the input");
        assertTrue(series.observedProof() != bytes32(0), "and is not the empty default");

        // A strictly better-placed reading replaces the weight, and must replace the
        // commitment with it -- otherwise the series would advertise a hash of bytes it no
        // longer settled on.
        feed.setRound(9, int256(240_00 * 1e6), OBSERVE_AT + 10);
        bytes[] memory better = new bytes[](1);
        better[0] = abi.encode(uint256(9));
        series.challenge(better);

        assertEq(series.observedProof(), keccak256(abi.encode(better)), "follows the challenge");
        assertTrue(
            series.observedProof() != keccak256(abi.encode(first)), "and is no longer the first"
        );
    }

    /// @notice The fallback settles without an observation, so it commits to nothing.
    function test_observedProof_staysEmptyWhenTheFallbackSettles() public {
        vm.warp(OBSERVE_AT + FALLBACK_DELAY);
        series.settleFallback();
        assertEq(series.w(), series.fallbackW(), "settled by the declared weight");
        assertEq(series.observedProof(), bytes32(0), "no proof was used, so none is claimed");
    }

    function test_challenge_closesAfterTheWindow() public {
        _settleAt(250, 0); // warps past the window
        feed.setRound(9, int256(240_00 * 1e6), OBSERVE_AT);
        bytes[] memory p9 = new bytes[](1);
        p9[0] = abi.encode(uint256(9));
        vm.expectRevert(StampSeries.ChallengeClosed.selector);
        series.challenge(p9);
    }

    function test_claims_areClosedUntilTheChallengeWindowExpires() public {
        vm.prank(maker);
        series.mint(100e18, maker);
        _setPrice(250, 0, OBSERVE_AT);
        vm.warp(OBSERVE_AT + 1);
        series.observe(_proofs(ROUND));

        vm.prank(maker);
        vm.expectRevert(StampSeries.NotSettled.selector);
        series.claimSenior(1e18, maker);

        vm.warp(OBSERVE_AT + 1 + series.CHALLENGE_WINDOW());
        vm.prank(maker);
        series.claimSenior(1e18, maker);
    }

    // ================================================================== the fallback

    function test_settleFallback_opensOnlyAfterTheDelay() public {
        vm.warp(OBSERVE_AT + FALLBACK_DELAY - 1);
        vm.expectRevert(StampSeries.TooEarly.selector);
        series.settleFallback();

        vm.warp(OBSERVE_AT + FALLBACK_DELAY);
        vm.prank(address(0xDEADBEEF));
        series.settleFallback();
        assertEq(series.w(), ONE, "the declared fallback");
        assertTrue(series.settledByFallback());
        assertTrue(series.isFinal(), "nothing to challenge, so immediately final");
    }

    /// @notice I-8: exactly one of the two settlement paths can ever be recorded.
    function test_fallbackAndObserveAreMutuallyExclusive() public {
        vm.warp(OBSERVE_AT + FALLBACK_DELAY);
        series.settleFallback();
        vm.expectRevert(StampSeries.NotOpen.selector);
        series.observe(_proofs(ROUND));
        vm.expectRevert(StampSeries.NotOpen.selector);
        series.settleFallback();
    }

    /// @notice A broken pin means settlement is refused forever and the fallback takes over.
    ///         Nobody loses principal; only the structured payoff voids.
    function test_brokenPin_refusesSettlementAndFallsBack() public {
        vm.prank(maker);
        series.mint(100e18, maker);

        vm.etch(PROCESSOR, hex"00"); // the processor's code changes
        assertFalse(series.pinIntact(), "detected");

        _setPrice(250, 0, OBSERVE_AT);
        vm.warp(OBSERVE_AT + 1);
        vm.expectRevert(StampSeries.PinBroken.selector);
        series.observe(_proofs(ROUND));

        // redeem still works, which is the point
        vm.prank(maker);
        series.redeem(100e18, maker);
        assertEq(collateral.balanceOf(maker), 1_000e18, "principal returned");
    }

    // ================================================================== redeem, and the fee

    /// @notice I-4: redeem is open in every phase.
    function test_redeem_worksBeforeAndAfterSettlement() public {
        vm.prank(maker);
        series.mint(100e18, maker);
        vm.prank(maker);
        series.redeem(10e18, maker);

        _settleAt(250, 0);
        vm.prank(maker);
        series.redeem(10e18, maker);
        assertEq(series.senior().totalSupply(), 80e18);
        _assertSolvent();
    }

    function test_authorFee_goesToTheCircuitHolder() public {
        Instrument memory ins = _instrument(50); // 0.50%, the cap
        StampSeries s2 = factory.create(IERC20(address(collateral)), ins);
        collateral.mint(maker, 100e18);
        vm.prank(maker);
        collateral.approve(address(s2), type(uint256).max);
        vm.prank(maker);
        uint256 net = s2.mint(100e18, maker);

        assertEq(collateral.balanceOf(author), 0.5e18, "0.50% of the deposit");
        assertEq(net, 99.5e18);
        assertEq(s2.senior().totalSupply(), net);
        assertEq(collateral.balanceOf(address(s2)), net, "I-1 holds after the fee");
    }

    /// @notice The balance-delta pattern: a fee-on-transfer collateral must not over-mint.
    function test_mint_mintsTheMeasuredDelta() public {
        collateral.setFeeBps(100); // 1% burned on transfer
        vm.prank(maker);
        uint256 net = series.mint(100e18, maker);
        assertEq(net, 99e18, "only what arrived");
        _assertSolvent();
    }

    function test_mint_refusesZero() public {
        vm.prank(maker);
        vm.expectRevert(StampSeries.ZeroAmount.selector);
        series.mint(0, maker);
    }

    function test_mint_isClosedAfterSettlement() public {
        _settleAt(250, 0);
        vm.prank(maker);
        vm.expectRevert(StampSeries.TradingClosed.selector);
        series.mint(1e18, maker);
    }

    // ================================================================== the invariant

    /// @notice Random sequences of every operation, with I-1, I-14 and I-15 checked after each.
    function testFuzz_operationsPreserveTheInvariants(uint8[16] calldata ops, uint96[16] calldata amts) public {
        for (uint256 i; i < 16; ++i) {
            uint256 amt = uint256(amts[i]) % 50e18 + 1e15;
            uint8 op = ops[i] % 5;
            if (op == 0) {
                collateral.mint(maker, amt);
                vm.prank(maker);
                try series.mint(amt, maker) {} catch {}
            } else if (op == 1) {
                collateral.mint(maker, amt);
                vm.prank(maker);
                try series.open(amt, 1e6, IERC20(address(usdc))) {} catch {}
            } else if (op == 2) {
                vm.prank(taker);
                try series.take(maker, amt, type(uint256).max) {} catch {}
            } else if (op == 3) {
                vm.prank(maker);
                try series.cancel(amt) {} catch {}
            } else {
                vm.prank(maker);
                try series.redeem(amt, maker) {} catch {}
            }
            _assertSolvent();
            (uint256 escrowed,,) = series.offers(maker);
            assertLe(escrowed, series.junior().balanceOf(address(series)), "I-14");
            assertEq(usdc.balanceOf(address(series)), 0, "I-15");
        }
    }

    function _tag(bytes32 ih) private pure returns (string memory) {
        bytes memory hexd = "0123456789abcdef";
        bytes memory out = new bytes(8);
        for (uint256 i; i < 4; ++i) {
            out[i * 2] = hexd[uint8(ih[i]) >> 4];
            out[i * 2 + 1] = hexd[uint8(ih[i]) & 0x0f];
        }
        return string(out);
    }

    // ================================================================== guards and views

    /// @notice The claim tokens are mintable and burnable only by their series. Without this a
    ///         claim could be created against no collateral, which is the one thing that would
    ///         break the solvency proof.
    function test_claims_areMintableOnlyByTheirSeries() public {
        StampClaim s = series.senior();
        vm.expectRevert(StampClaim.OnlySeries.selector);
        s.mint(address(this), 1e18);
        vm.expectRevert(StampClaim.OnlySeries.selector);
        s.burn(maker, 1e18);
        assertEq(s.series(), address(series));
    }

    function test_views_reportTheInstrument() public view {
        (uint256 sw, uint256 jw) = series.payouts();
        assertEq(sw, 0);
        assertEq(jw, ONE, "before settlement the weights are the identity");
        assertEq(series.sourceCount(), 1);
        assertEq(series.sourceAt(0).feed, address(feed));
        assertEq(series.sourceAt(0).bits, 24);
        assertEq(series.thePin().nIn, 24);
        assertEq(series.thePin().nOut, 24);
        assertEq(series.thePin().nLatch, 0);
        assertFalse(series.interpreterFrozen(), "a mock beacon is not the audited one");
        assertFalse(series.isFinal());
        assertTrue(series.pinIntact());
    }

    function test_payouts_afterSettlement() public {
        _settleAt(250, 0);
        (uint256 sw, uint256 jw) = series.payouts();
        assertEq(sw + jw, ONE, "the two weights always sum to full scale");
    }

    function test_cancel_andTake_refuseZeroAndOversize() public {
        vm.prank(maker);
        series.open(10e18, 1e6, IERC20(address(usdc)));
        vm.prank(maker);
        vm.expectRevert(StampSeries.NothingToCancel.selector);
        series.cancel(0);
        vm.prank(maker);
        vm.expectRevert(StampSeries.NothingToCancel.selector);
        series.cancel(11e18);
        vm.prank(taker);
        vm.expectRevert(StampSeries.NothingToTake.selector);
        series.take(maker, 0, type(uint256).max);
    }

    function test_open_refusesAZeroAskOrQuote() public {
        vm.startPrank(maker);
        vm.expectRevert(StampSeries.BadOffer.selector);
        series.open(1e18, 0, IERC20(address(usdc)));
        vm.expectRevert(StampSeries.BadOffer.selector);
        series.open(1e18, 1e6, IERC20(address(0)));
        vm.stopPrank();
    }

    function test_observe_refusesTheWrongNumberOfProofs() public {
        _setPrice(250, 0, OBSERVE_AT);
        vm.warp(OBSERVE_AT + 1);
        bytes[] memory none = new bytes[](0);
        vm.expectRevert(StampSeries.ProofCountMismatch.selector);
        series.observe(none);
    }

    function test_challenge_refusedBeforeAnyObservation() public {
        vm.expectRevert(StampSeries.NotSettled.selector);
        series.challenge(_proofs(ROUND));
    }

    /// @notice A fallback settlement cannot be challenged, because there is nothing to compare.
    function test_challenge_refusedAfterAFallback() public {
        vm.warp(OBSERVE_AT + FALLBACK_DELAY);
        series.settleFallback();
        vm.expectRevert(StampSeries.NotSettled.selector);
        series.challenge(_proofs(ROUND));
    }

    function test_initParams_revertsOutsideADeployment() public {
        SeriesDeployer d = factory.deployer(); // cache: vm.expectRevert covers one call
        vm.expectRevert(SeriesDeployer.NotDeploying.selector);
        d.initParams();
    }

    /// @notice Only the factory that created the deployer can use it, so nobody can place a
    ///         series with terms of their own at an address the lens would trust.
    function test_deployer_refusesEveryoneButItsFactory() public {
        SeriesDeployer d = factory.deployer();
        assertEq(d.factory(), address(factory));
        vm.expectRevert(SeriesDeployer.OnlyFactory.selector);
        d.deploy(bytes32(0), hex"00");
    }

    /// @notice A series deployed from the factory is the only thing that can read its init, so
    ///         the callback cannot be used to mint a rogue series at a chosen address.
    function test_claims_refuseZeroAmountClaims() public {
        _settleAt(250, 0);
        vm.prank(maker);
        vm.expectRevert(StampSeries.ZeroAmount.selector);
        series.claimSenior(0, maker);
        vm.prank(maker);
        vm.expectRevert(StampSeries.ZeroAmount.selector);
        series.claimJunior(0, maker);
    }

    function test_redeem_refusesZero() public {
        vm.prank(maker);
        vm.expectRevert(StampSeries.ZeroAmount.selector);
        series.redeem(0, maker);
    }
}
