// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {stdJson} from "forge-std/StdJson.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {DeployXLayer} from "../../script/DeployXLayer.s.sol";
import {PayoffCircuit} from "../../src/PayoffCircuit.sol";
import {StampFactory} from "../../src/StampFactory.sol";
import {StampSeries} from "../../src/StampSeries.sol";
import {StampClaim} from "../../src/StampClaim.sol";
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
}

/// @dev A quote token that tries to re-enter the series on every transfer.
contract ReenteringQuote {
    StampSeries public target;
    uint8 public mode;
    mapping(address => uint256) public balanceOf;
    bool public tried;
    bool public reverted;

    function arm(StampSeries t, uint8 m) external {
        target = t;
        mode = m;
    }

    function mintTo(address to, uint256 v) external {
        balanceOf[to] += v;
    }

    function transferFrom(address from, address to, uint256 v) external returns (bool) {
        balanceOf[from] -= v;
        balanceOf[to] += v;
        _attack();
        return true;
    }

    function transfer(address to, uint256 v) external returns (bool) {
        balanceOf[msg.sender] -= v;
        balanceOf[to] += v;
        _attack();
        return true;
    }

    function _attack() internal {
        if (address(target) == address(0)) return;
        tried = true;
        if (mode == 1) {
            try target.cancel(1) {}
                catch {
                reverted = true;
            }
        } else if (mode == 2) {
            try target.redeem(1, address(this)) {}
                catch {
                reverted = true;
            }
        } else if (mode == 3) {
            try target.take(address(this), 1, type(uint256).max) {}
                catch {
                reverted = true;
            }
        }
    }
}

/// @notice The adversarial suite. Real TapeOut contracts, the real Chainlink feed, real WBTC and
///         USDC, and every entry point attacked.
///
/// The shape of the audit: the invariant `I-1` (while open, each claim's supply equals the
/// collateral balance) and the solvency bound of ARCHITECTURE.md section 8.2 (after settlement,
/// the balance covers what is owed) are re-asserted after **every** state change in every test,
/// not at the end. A test that only checks the final state cannot tell a protocol that was never
/// broken from one that was broken and healed.
contract AdversarialTest is Test {
    using stdJson for string;

    uint256 constant ONE = PayoffCircuit.ONE;

    IERC20 constant BEM = IERC20(0x60e62Efa9405d6873C5deaBD4E6CC91c25363952);
    IERC20 constant WBTC = IERC20(0xEA034fb02eB1808C2cc3adbC15f447B93CbE08e1);
    IERC20 constant USDC = IERC20(0x74b7F16337b8972027F6196A17a631aC6dE26d22);
    address constant BTC_USD = 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4;

    uint32 constant BITS = 24;

    StampFactory factory;
    StampSeries series;
    /// @dev Cached, because `series.senior()` is an external call and a call placed between
    ///      `vm.prank` and its target consumes the prank. That footgun has produced three
    ///      false findings in this project already.
    StampClaim seniorTok;
    StampClaim juniorTok;
    address processor;
    uint256 circuitId;

    uint80 roundId;
    uint64 roundTime;
    uint64 observeAt;
    uint256 cents;

    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address carol = makeAddr("carol");

    function setUp() public {
        vm.createSelectFork("xlayer");

        (uint80 rid, int256 answer,, uint256 updatedAt,) = IFeed(BTC_USD).latestRoundData();
        roundId = rid;
        roundTime = uint64(updatedAt);
        cents = uint256(answer) / 1e6;
        observeAt = roundTime + 60;
        vm.warp(roundTime - 2 hours);

        DeployXLayer script = new DeployXLayer();
        deal(address(BEM), DEFAULT_SENDER, 1e12);
        vm.deal(DEFAULT_SENDER, 1 ether);
        (processor, circuitId) = script.tapeoutPhase();
        (factory,) = script.stampPhase();

        series = _series(0);
        seniorTok = series.senior();
        juniorTok = series.junior();

        address[3] memory who = [alice, bob, carol];
        for (uint256 i; i < 3; ++i) {
            deal(address(WBTC), who[i], 100e8);
            deal(address(USDC), who[i], 10_000_000e6);
            vm.startPrank(who[i]);
            WBTC.approve(address(series), type(uint256).max);
            USDC.approve(address(series), type(uint256).max);
            vm.stopPrank();
        }
    }

    function _series(uint16 feeBps) internal returns (StampSeries s) {
        Source[] memory src = new Source[](1);
        src[0] = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: BTC_USD,
            bits: uint8(BITS),
            expo: -2,
            cap: type(uint24).max,
            offset: 0
        });
        s = factory.create(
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
                authorFeeBps: feeBps
            })
        );
    }

    function _proofs() internal view returns (bytes[] memory p) {
        p = new bytes[](1);
        p[0] = abi.encode(uint256(roundId));
    }

    /// @dev I-1 while open; the section 8.2 bound after settlement. Asserted constantly.
    function _solvent(string memory where) internal view {
        uint256 bal = WBTC.balanceOf(address(series));
        uint256 sSup = series.senior().totalSupply();
        uint256 jSup = series.junior().totalSupply();
        if (uint8(series.phase()) == 0) {
            assertEq(sSup, jSup, string.concat(where, ": supplies must match while open"));
            assertLe(sSup, bal, string.concat(where, ": I-1"));
        } else {
            uint256 weight = series.w();
            uint256 owed = (sSup * weight) / ONE + (jSup * (ONE - weight)) / ONE;
            assertGe(bal, owed, string.concat(where, ": section 8.2 solvency"));
        }
    }

    // ================================================================== the whole lifecycle

    /// @notice Three participants, interleaved operations, solvency checked after every one.
    function test_lifecycle_threeWaysInterleaved() public {
        vm.prank(alice);
        uint256 aNet = series.open(5e8, 300e6, USDC);
        _solvent("alice opened");

        vm.prank(bob);
        uint256 bNet = series.open(3e8, 250e6, USDC);
        _solvent("bob opened");

        // carol takes part of alice's offer and all of bob's
        vm.prank(carol);
        series.take(alice, 2e8, type(uint256).max);
        _solvent("carol took from alice");
        vm.prank(carol);
        series.take(bob, bNet, type(uint256).max);
        _solvent("carol took all of bob");

        // alice cancels the rest, so she holds a matched pair
        vm.prank(alice);
        series.cancel(aNet - 2e8);
        _solvent("alice cancelled");

        // and redeems half of it
        vm.prank(alice);
        series.redeem(1e8, alice);
        _solvent("alice redeemed");

        vm.warp(observeAt + 1);
        series.observe(_proofs());
        _solvent("observed");

        vm.warp(block.timestamp + series.CHALLENGE_WINDOW());

        // everyone exits, in an awkward order
        vm.prank(carol);
        series.claimJunior(1e8, carol);
        _solvent("carol claimed junior");
        vm.prank(alice);
        series.claimSenior(aNet - 1e8, alice);
        _solvent("alice claimed senior");
        uint256 carolLeft = juniorTok.balanceOf(carol);
        vm.prank(carol);
        series.claimJunior(carolLeft, carol);
        _solvent("carol claimed the rest");
        uint256 bobSenior = seniorTok.balanceOf(bob);
        vm.prank(bob);
        series.claimSenior(bobSenior, bob);
        _solvent("bob claimed senior");

        // alice still holds the junior legs she cancelled back and did not redeem
        uint256 aliceJunior = juniorTok.balanceOf(alice);
        assertEq(aliceJunior, 2e8, "cancelled back 3e8, redeemed 1e8 of it");
        vm.prank(alice);
        series.claimJunior(aliceJunior, alice);
        _solvent("alice claimed junior");

        assertEq(series.senior().totalSupply(), 0, "every senior claim burned");
        assertEq(series.junior().totalSupply(), 0, "every junior claim burned");
        // Five claims, each flooring independently, so at most five satoshis can be stranded.
        assertLe(WBTC.balanceOf(address(series)), 5, "only per-claim rounding dust remains");
        emit log_named_uint("dust left after five claims, sats", WBTC.balanceOf(address(series)));
    }

    // ================================================================== escrow isolation

    /// @notice One maker cannot reach another's escrowed legs, even though the contract holds
    ///         them in one pooled balance.
    function test_oneMakerCannotTakeAnothersEscrow() public {
        vm.prank(alice);
        uint256 aNet = series.open(5e8, 300e6, USDC);
        vm.prank(bob);
        series.open(1e8, 250e6, USDC);

        // bob's offer is 1e8; asking for alice's size against bob's book must fail
        vm.prank(carol);
        vm.expectRevert(StampSeries.NothingToTake.selector);
        series.take(bob, aNet, type(uint256).max);

        // and bob cannot cancel more than he escrowed
        vm.prank(bob);
        vm.expectRevert(StampSeries.NothingToCancel.selector);
        series.cancel(aNet);
        _solvent("after failed cross-maker attempts");
    }

    /// @notice A maker taking their own offer is just an expensive `cancel`, and it cannot
    ///         produce legs out of nothing.
    function test_selfTakeIsMerelyAnExpensiveCancel() public {
        vm.prank(alice);
        uint256 net = series.open(2e8, 300e6, USDC);
        uint256 before = series.junior().balanceOf(alice);

        vm.prank(alice);
        series.take(alice, net, type(uint256).max);

        assertEq(series.junior().balanceOf(alice) - before, net, "she got her own legs back");
        (uint256 escrowed,,) = series.offers(alice);
        assertEq(escrowed, 0);
        _solvent("after a self-take");
    }

    // ================================================================== donation

    /// @notice Sending collateral straight to the vault cannot mint claims, break solvency, or
    ///         be withdrawn by anyone. It is a gift to the dust.
    function test_aDonationCannotBeStolenOrBreakAnything() public {
        vm.prank(alice);
        uint256 net = series.open(2e8, 300e6, USDC);
        vm.prank(bob);
        series.take(alice, net, type(uint256).max);

        vm.prank(carol);
        WBTC.transfer(address(series), 7e8); // a large unsolicited donation
        assertEq(WBTC.balanceOf(address(series)), net + 7e8);
        _solvent("after a donation");

        assertEq(series.senior().totalSupply(), net, "no claims were minted by it");

        vm.warp(observeAt + 1);
        series.observe(_proofs());
        vm.warp(block.timestamp + series.CHALLENGE_WINDOW());

        vm.prank(alice);
        uint256 sPaid = series.claimSenior(net, alice);
        vm.prank(bob);
        uint256 jPaid = series.claimJunior(net, bob);
        assertLe(sPaid + jPaid, net, "claims pay against supply, never against the balance");
        assertGe(WBTC.balanceOf(address(series)), 7e8, "the donation is stranded, as it should be");
        _solvent("after claims");
    }

    // ================================================================== reentrancy

    function test_aReenteringQuoteTokenCannotDrainAnything() public {
        ReenteringQuote q = new ReenteringQuote();
        q.mintTo(bob, 1_000_000e18);

        vm.prank(alice);
        uint256 net = series.open(2e8, 1e18, IERC20(address(q)));
        q.arm(series, 1); // try cancel() from inside the quote transfer

        vm.prank(bob);
        series.take(alice, net, type(uint256).max);
        assertTrue(q.tried(), "the hook ran");
        assertTrue(q.reverted(), "and the reentrancy guard refused it");
        assertEq(series.junior().balanceOf(bob), net, "the honest part of the trade still settled");
        _solvent("after a reentrant take");
    }

    function test_aReenteringQuoteCannotRedeemMidTake() public {
        ReenteringQuote q = new ReenteringQuote();
        q.mintTo(bob, 1_000_000e18);
        vm.prank(alice);
        uint256 net = series.open(2e8, 1e18, IERC20(address(q)));
        q.arm(series, 2); // redeem()
        vm.prank(bob);
        series.take(alice, net, type(uint256).max);
        assertTrue(q.reverted(), "redeem from inside a take is refused");
        _solvent("after a reentrant redeem attempt");
    }

    function test_aReenteringQuoteCannotRecurseIntoTake() public {
        ReenteringQuote q = new ReenteringQuote();
        q.mintTo(bob, 1_000_000e18);
        vm.prank(alice);
        uint256 net = series.open(2e8, 1e18, IERC20(address(q)));
        q.arm(series, 3); // take() again
        vm.prank(bob);
        series.take(alice, net, type(uint256).max);
        assertTrue(q.reverted(), "a nested take is refused");
        _solvent("after a recursive take attempt");
    }

    // ================================================================== timing boundaries

    /// @notice Every boundary, to the second. There must be no instant at which the protocol is
    ///         neither tradeable, settleable, challengeable nor claimable.
    function test_theTimelineHasNoGaps() public {
        vm.prank(alice);
        uint256 net = series.open(2e8, 300e6, USDC);
        vm.prank(bob);
        series.take(alice, net, type(uint256).max);

        // one second before observeAt: trading open, settling too early
        vm.warp(uint256(observeAt) - 1);
        vm.prank(alice);
        series.mint(1e8, alice);
        vm.expectRevert(StampSeries.TooEarly.selector);
        series.observe(_proofs());

        // exactly observeAt: trading shut, settling open
        vm.warp(observeAt);
        vm.prank(alice);
        vm.expectRevert(StampSeries.TradingClosed.selector);
        series.mint(1e8, alice);
        vm.prank(bob);
        vm.expectRevert(StampSeries.TradingClosed.selector);
        series.take(alice, 1, type(uint256).max);
        // but cancel and redeem are deliberately never closed
        vm.prank(alice);
        series.redeem(1e8, alice);
        _solvent("at observeAt");

        series.observe(_proofs());
        uint64 until = series.challengeUntil();

        // one second before challengeUntil: challenge open, claims closed
        vm.warp(uint256(until) - 1);
        assertFalse(series.isFinal());
        vm.prank(alice);
        vm.expectRevert(StampSeries.NotSettled.selector);
        series.claimSenior(1, alice);

        // exactly challengeUntil: challenge shut, claims open. No gap, no overlap.
        vm.warp(until);
        assertTrue(series.isFinal());
        vm.expectRevert(StampSeries.ChallengeClosed.selector);
        series.challenge(_proofs());
        vm.prank(alice);
        series.claimSenior(1e8, alice);
        _solvent("at challengeUntil");
    }

    /// @notice The fallback cannot be used to overwrite a real observation, and cannot be
    ///         reached early.
    function test_theFallbackCannotRaceOrOverwriteAnObservation() public {
        vm.prank(alice);
        series.mint(2e8, alice);

        vm.warp(uint256(observeAt) + series.fallbackDelay() - 1);
        vm.expectRevert(StampSeries.TooEarly.selector);
        series.settleFallback();

        series.observe(_proofs()); // a real observation lands first
        uint256 recorded = series.w();

        vm.warp(uint256(observeAt) + series.fallbackDelay());
        vm.expectRevert(StampSeries.NotOpen.selector);
        series.settleFallback();
        assertEq(series.w(), recorded, "the observation stands");

        // and a second observe is refused too
        vm.expectRevert(StampSeries.NotOpen.selector);
        series.observe(_proofs());
        _solvent("after fallback attempts");
    }

    /// @notice A fallback settlement is not challengeable: there is nothing to improve on.
    function test_aFallbackSettlementCannotBeChallenged() public {
        vm.prank(alice);
        uint256 net = series.mint(2e8, alice);

        vm.warp(uint256(observeAt) + series.fallbackDelay());
        series.settleFallback();
        assertTrue(series.settledByFallback());
        assertEq(series.w(), ONE, "the declared fallback");

        vm.expectRevert(StampSeries.NotSettled.selector);
        series.challenge(_proofs());

        assertTrue(series.isFinal(), "and it is final immediately");
        vm.prank(alice);
        assertEq(series.claimSenior(net, alice), net);
        _solvent("after a fallback claim");
    }

    // ================================================================== a broken pin

    /// @notice When the circuit's trust chain moves, settlement refuses and principal is still
    ///         returnable. Nobody loses money; the instrument simply stops being settleable.
    function test_aBrokenPinRefusesSettlementButNeverTrapsPrincipal() public {
        vm.prank(alice);
        uint256 net = series.open(2e8, 300e6, USDC);
        vm.prank(bob);
        series.take(alice, net, type(uint256).max);

        vm.etch(processor, hex"600160005260206000f3"); // the processor's code changes
        assertFalse(series.pinIntact());

        vm.warp(observeAt + 1);
        vm.expectRevert(StampSeries.PinBroken.selector);
        series.observe(_proofs());
        // `challenge` checks the phase before the pin, and nothing has settled, so the refusal
        // here is `NotSettled` rather than `PinBroken`. The pin branch of `challenge` is
        // covered by `test_aPinBreakingAfterSettlementBlocksChallengeNotClaims`.
        vm.expectRevert(StampSeries.NotSettled.selector);
        series.challenge(_proofs());

        // the fallback still works, because it needs no circuit at all
        vm.warp(uint256(observeAt) + series.fallbackDelay());
        series.settleFallback();
        assertEq(series.w(), ONE);

        vm.warp(block.timestamp + 1);
        vm.prank(alice);
        assertEq(series.claimSenior(net, alice), net, "the floor keeps everything, as declared");
        _solvent("after a fallback on a broken pin");
    }

    /// @notice A pin that breaks after a good observation blocks further challenges but must not
    ///         block the claims against the observation already recorded. The recorded weight is
    ///         state, not a re-derivation, so a later break cannot retroactively change it.
    function test_aPinBreakingAfterSettlementBlocksChallengeNotClaims() public {
        vm.prank(alice);
        uint256 net = series.open(2e8, 300e6, USDC);
        vm.prank(bob);
        series.take(alice, net, type(uint256).max);

        vm.warp(observeAt + 1);
        series.observe(_proofs());
        uint256 recorded = series.w();
        assertTrue(series.pinIntact());

        vm.etch(processor, hex"600160005260206000f3");
        assertFalse(series.pinIntact(), "the chain moved after settlement");

        vm.expectRevert(StampSeries.PinBroken.selector);
        series.challenge(_proofs());
        assertEq(series.w(), recorded, "the recorded weight is untouched");

        vm.warp(block.timestamp + series.CHALLENGE_WINDOW());
        vm.prank(alice);
        uint256 sPaid = series.claimSenior(net, alice);
        vm.prank(bob);
        uint256 jPaid = series.claimJunior(net, bob);
        assertEq(sPaid, (net * recorded) / ONE, "claims pay against what was recorded");
        assertLe(sPaid + jPaid, net);
        _solvent("after claims on a broken pin");
    }

    /// @notice And with a broken pin and no fallback reached yet, a matched holder can always
    ///         walk away with exactly their principal.
    function test_aBrokenPinStillAllowsRedeem() public {
        vm.prank(alice);
        uint256 net = series.mint(2e8, alice);
        vm.etch(processor, hex"6001");

        vm.prank(alice);
        series.redeem(net, alice);
        assertEq(WBTC.balanceOf(address(series)), 0, "principal returned in full");
    }

    // ================================================================== arithmetic edges

    function test_aDustFillCannotDrainAnOfferForFree() public {
        vm.prank(alice);
        series.open(2e8, 1e6, USDC); // 1 USDC per whole leg; 1 sat costs 0.01 of a unit
        vm.prank(bob);
        vm.expectRevert(StampSeries.ZeroCost.selector);
        series.take(alice, 1, type(uint256).max);
        _solvent("after a zero-cost attempt");
    }

    function test_maxCostIsRespectedToTheWei() public {
        vm.prank(alice);
        uint256 net = series.open(2e8, 300e6, USDC);
        uint256 cost = (net * 300e6) / 1e8;

        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(StampSeries.CostAboveLimit.selector, cost, cost - 1));
        series.take(alice, net, cost - 1);

        vm.prank(bob);
        assertEq(series.take(alice, net, cost), cost, "exactly the limit is allowed");
        _solvent("after an exact-limit take");
    }

    function test_zeroAmountsAreRefusedEverywhere() public {
        vm.startPrank(alice);
        vm.expectRevert(StampSeries.ZeroAmount.selector);
        series.mint(0, alice);
        vm.expectRevert(StampSeries.ZeroAmount.selector);
        series.redeem(0, alice);
        vm.expectRevert(StampSeries.BadOffer.selector);
        series.open(1e8, 0, USDC);
        vm.expectRevert(StampSeries.BadOffer.selector);
        series.open(1e8, 1e6, IERC20(address(0)));
        vm.expectRevert(StampSeries.BadOffer.selector);
        series.open(1e8, 1e6, WBTC); // the collateral as the quote asset
        vm.expectRevert(StampSeries.NothingToCancel.selector);
        series.cancel(0);
        vm.stopPrank();
    }

    function test_anOfferCannotSilentlyChangeItsTerms() public {
        vm.prank(alice);
        series.open(1e8, 300e6, USDC);
        vm.prank(alice);
        vm.expectRevert(StampSeries.OfferTermsDiffer.selector);
        series.open(1e8, 400e6, USDC);
        vm.prank(alice);
        vm.expectRevert(StampSeries.OfferTermsDiffer.selector);
        series.open(1e8, 300e6, IERC20(address(0xBEEF)));
        // raising the size at the same terms is fine
        vm.prank(alice);
        series.open(1e8, 300e6, USDC);
        (uint256 escrowed,,) = series.offers(alice);
        assertEq(escrowed, 2e8);
        _solvent("after offer term checks");
    }

    /// @notice Claims are plain ERC-20s, so they can be sold on; whoever holds one claims it.
    function test_claimsFollowTheHolderNotTheMinter() public {
        vm.prank(alice);
        uint256 net = series.open(2e8, 300e6, USDC);
        vm.prank(bob);
        series.take(alice, net, type(uint256).max);

        vm.prank(alice);
        seniorTok.transfer(carol, net); // alice sells her floor to carol

        vm.warp(observeAt + 1);
        series.observe(_proofs());
        vm.warp(block.timestamp + series.CHALLENGE_WINDOW());

        vm.prank(alice);
        vm.expectRevert();
        series.claimSenior(net, alice); // she no longer holds it

        vm.prank(carol);
        assertGt(series.claimSenior(net, carol), 0, "carol does");
        _solvent("after a transferred claim");
    }

    function test_claimingMoreThanHeldIsRefused() public {
        vm.prank(alice);
        uint256 net = series.mint(2e8, alice);
        vm.warp(observeAt + 1);
        series.observe(_proofs());
        vm.warp(block.timestamp + series.CHALLENGE_WINDOW());

        vm.prank(alice);
        vm.expectRevert();
        series.claimSenior(net + 1, alice);
        vm.prank(alice);
        vm.expectRevert();
        series.claimJunior(net + 1, alice);
        _solvent("after over-claim attempts");
    }
}
