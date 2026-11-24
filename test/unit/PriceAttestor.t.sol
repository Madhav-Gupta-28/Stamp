// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";

import {Observation} from "../../src/Observation.sol";
import {StampPriceAttestor} from "../../src/StampPriceAttestor.sol";
import {Source, SourceKind} from "../../src/Types.sol";

contract ObsHarness {
    function read(Source memory src, bytes memory proof, uint64 observeAt, uint32 window)
        external
        view
        returns (Observation.Reading memory, Observation.Fault)
    {
        return Observation.read(src, proof, observeAt, window);
    }
}

/// @notice What the attestor promises, asserted rather than described.
///
/// @dev The last three tests are the ones that matter. Everything above them checks that the
///      contract refuses what it says it refuses; those three check the only claim that would
///      cost somebody money if it were false -- that `Observation` can actually read it, that
///      an unwritten round is refused rather than settled against, and that the publisher key
///      cannot move.
contract PriceAttestorTest is Test {
    StampPriceAttestor internal att;
    ObsHarness internal obs;

    address internal constant PUBLISHER = address(0xBEEF);
    address internal constant STRANGER = address(0xCAFE);

    /// 155.38 USD at 1e8, the live NVDA price measured on 2026-11-25.
    int256 internal constant P0 = 155_38_000_000;
    uint64 internal constant T0 = 1_795_554_001;

    function setUp() public {
        vm.warp(T0 + 1 days);
        // 500 bps. Wide enough for a real equity gap -- Yahoo and Nasdaq were measured 97 bps
        // apart on NVDA at the same instant, one quoting the regular close and the other an
        // after-hours print -- and narrow enough that a fat finger or a stolen key cannot post
        // a price from a different decade.
        att = new StampPriceAttestor(PUBLISHER, "NVDA / USD", 500);
        obs = new ObsHarness();
    }

    function _push(int256 answer, uint64 ts) internal returns (uint80) {
        vm.prank(PUBLISHER);
        return att.push(answer, ts, keccak256("yahoo+nasdaq"));
    }

    /* ---- what it refuses ----------------------------------------------------------- */

    function test_onlyThePublisherCanAppend() public {
        vm.prank(STRANGER);
        vm.expectRevert(StampPriceAttestor.NotPublisher.selector);
        att.push(P0, T0, bytes32(0));
    }

    function test_aNonPositivePriceIsRefused() public {
        vm.prank(PUBLISHER);
        vm.expectRevert(StampPriceAttestor.NonPositivePrice.selector);
        att.push(0, T0, bytes32(0));

        vm.prank(PUBLISHER);
        vm.expectRevert(StampPriceAttestor.NonPositivePrice.selector);
        att.push(-1, T0, bytes32(0));
    }

    function test_aTimestampInTheFutureIsRefused() public {
        uint64 future = uint64(block.timestamp + 1);
        vm.prank(PUBLISHER);
        vm.expectRevert(abi.encodeWithSelector(StampPriceAttestor.TimestampInFuture.selector, future));
        att.push(P0, future, bytes32(0));
    }

    function test_timestampsMustStrictlyIncrease() public {
        _push(P0, T0);
        // Equal is refused as well as earlier: two rounds at one instant make "closest to the
        // declared instant" ambiguous, and Stamp's challenge rule breaks that tie with nothing.
        vm.prank(PUBLISHER);
        vm.expectRevert(abi.encodeWithSelector(StampPriceAttestor.TimestampNotMonotonic.selector, T0, T0));
        att.push(P0, T0, bytes32(0));
    }

    function test_theDeviationCapHoldsOnBothSides() public {
        _push(P0, T0);
        // +5.00% exactly is allowed; a wei more is not.
        int256 edge = P0 + (P0 * 500) / 10_000;
        _push(edge, T0 + 1);

        int256 tooFar = edge + (edge * 500) / 10_000 + 1;
        vm.prank(PUBLISHER);
        vm.expectRevert(
            abi.encodeWithSelector(StampPriceAttestor.DeviationTooLarge.selector, edge, tooFar, uint32(500))
        );
        att.push(tooFar, T0 + 2, bytes32(0));
    }

    function test_roundsAreAppendOnlyAndNeverMutate() public {
        _push(P0, T0);
        _push(P0 + 1e8, T0 + 60);
        _push(P0 + 2e8, T0 + 120);

        (, int256 a1,, uint256 u1,) = att.getRoundData(1);
        assertEq(a1, P0, "round 1 was rewritten");
        assertEq(u1, T0, "round 1's timestamp moved");
        assertEq(att.latestRound(), 3);
    }

    /* ---- what it tells the world ---------------------------------------------------- */

    function test_itNamesItselfHonestlyOnChain() public view {
        string memory d = att.description();
        assertEq(d, "NVDA / USD (Stamp first-party attestation, NOT a decentralised oracle)");
    }

    function test_theScaleIsTheOneStampAlreadyReads() public view {
        assertEq(att.decimals(), 8);
    }

    /* ---- the three that would cost somebody money ----------------------------------- */

    /// @notice An unwritten round answers with zeros and does not revert, exactly as X Layer's
    ///         live Chainlink BTC/USD feed does (section 16.20). `Observation` is written
    ///         against that, so matching it keeps settlement on the tested path.
    function test_anUnwrittenRoundAnswersZeroAndIsRefusedBySettlement() public {
        _push(P0, T0);

        (uint80 id, int256 answer,, uint256 updatedAt,) = att.getRoundData(99);
        assertEq(id, 0);
        assertEq(answer, 0);
        assertEq(updatedAt, 0, "an empty slot must not look like a price");

        (, Observation.Fault f) = obs.read(_src(), abi.encode(uint256(99)), T0, 60);
        assertEq(uint256(f), uint256(Observation.Fault.NoAnswer), "settlement accepted a phantom round");
    }

    /// @notice The claim this contract exists for: Stamp can read it with no change at all.
    function test_observationReadsItAndScalesIt() public {
        _push(P0, T0);

        (Observation.Reading memory r, Observation.Fault f) = obs.read(_src(), abi.encode(uint256(1)), T0, 60);
        assertEq(uint256(f), uint256(Observation.Fault.None), "Observation refused the attestor");
        // decimals 8 + expo -2 => shift 6 => the value the circuit sees is cents. This is the
        // same exponent the live BTC instrument declares, and it is NOT the obvious one: the
        // first draft of this test wrote -6, which is what "eight decimals, I want two" reads
        // like, and the assertion below caught it.
        assertEq(r.value, 15_538, "155.38 should reach the circuit as 15,538 cents");
        assertEq(r.timestamp, T0);
    }

    /// @notice The failure mode from section 14 item 16, reproduced deliberately.
    ///
    /// @dev This test exists because the draft above had the bug. Declaring `expo = -6` on an
    ///      8-decimal feed asks for a shift of 2, so a 155.38 price arrives as 155,380,000,
    ///      clamps to `cap`, and `Observation` returns **no fault at all**. The instrument would
    ///      then settle at `min(cap, strike) / cap` -- a wholly plausible weight computed from a
    ///      price that was never within three orders of magnitude of the truth.
    ///
    ///      Nothing in the protocol catches this and nothing is supposed to: the lens sweeps the
    ///      already-scaled value, so its curve is identical either way. The only defences are
    ///      that `expo` sits in the terms digest and therefore in the instrument's address, and
    ///      that the site now prints the scaled value beside the live price before anyone trades.
    function test_aMisdeclaredExponentPinsToTheCapAndDoesNotFault() public {
        _push(P0, T0);

        Source memory bad = _src();
        bad.expo = -6; // wrong by four orders of magnitude

        (Observation.Reading memory r, Observation.Fault f) = obs.read(bad, abi.encode(uint256(1)), T0, 60);
        assertEq(uint256(f), uint256(Observation.Fault.None), "it should fail silently, which is the problem");
        assertEq(r.value, 16_777_215, "the price pinned to the cap and nothing said so");
    }

    /// @notice A round outside the declared window is refused, which is what makes the
    ///         publisher's power "which prices exist" rather than "which price settles".
    function test_aBadlyPlacedRoundIsOutsideTheWindow() public {
        _push(P0, T0);
        (, Observation.Fault f) = obs.read(_src(), abi.encode(uint256(1)), T0 + 600, 60);
        assertEq(uint256(f), uint256(Observation.Fault.OutsideWindow));
    }

    /// @notice There is no setter, no owner and no upgrade. This asserts the absence by
    ///         asserting the only mutable thing is the round list.
    function test_thePublisherCannotMove() public {
        assertEq(att.publisher(), PUBLISHER);
        // Any owner-ish selector must simply not exist on this contract.
        (bool okT,) = address(att).call(abi.encodeWithSignature("transferOwnership(address)", STRANGER));
        (bool okS,) = address(att).call(abi.encodeWithSignature("setPublisher(address)", STRANGER));
        (bool okP,) = address(att).call(abi.encodeWithSignature("pause()"));
        assertFalse(okT, "transferOwnership exists");
        assertFalse(okS, "setPublisher exists");
        assertFalse(okP, "pause exists");
        assertEq(att.publisher(), PUBLISHER);
    }

    function _src() internal view returns (Source memory) {
        return Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: address(att),
            bits: 24,
            // -2, not -6. shift = decimals + expo = 8 - 2 = 6, so a 1e8-scaled price lands in
            // cents. The same exponent the live BTC instrument declares.
            expo: -2,
            cap: 16_777_215,
            offset: 0
        });
    }
}
