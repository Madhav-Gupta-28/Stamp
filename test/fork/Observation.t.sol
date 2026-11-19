// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";

import {Observation, IAggregatorV3} from "../../src/Observation.sol";
import {Source, SourceKind} from "../../src/Types.sol";

/// @dev `Observation` is a library, so a revert inside it happens at the test's own call depth
///      and `vm.expectRevert` cannot see it. One external frame fixes that.
contract ObservationHarness {
    function read(Source calldata src, bytes calldata proof, uint64 observeAt, uint32 window)
        external
        view
        returns (Observation.Reading memory, Observation.Fault)
    {
        return Observation.read(src, proof, observeAt, window);
    }

    function pack(Source[] calldata srcs, uint256[] calldata values, uint32 nIn) external pure returns (bytes memory) {
        return Observation.pack(srcs, values, nIn);
    }
}

/// @notice Every assertion runs against the real Chainlink BTC/USD feed on X Layer mainnet at a
///         pinned block, with the round ids and answers that are actually stored there.
contract ObservationForkTest is Test {
    /// @dev Pinned so the round data below is stable.
    uint256 constant FORK_BLOCK = 76_307_305;

    address constant BTC_USD = 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4;

    // Read from the live feed at FORK_BLOCK. Round ids are phase-encoded: phase 1, round 16139.
    uint80 constant ROUND_LATEST = 18_446_744_073_709_567_755;
    int256 constant ANSWER_LATEST = 6_376_277_000_000; // $63,762.77 at 8 decimals
    uint64 constant TS_LATEST = 1_795_071_693;

    uint80 constant ROUND_PREV = 18_446_744_073_709_567_754;
    int256 constant ANSWER_PREV = 6_342_075_200_000; // $63,420.75
    uint64 constant TS_PREV = 1_795_061_067;

    uint256 constant CAP24 = (1 << 24) - 1; // 16,777,215

    // The same two answers as unsigned, so the tests never cast a signed literal.
    uint256 constant ANSWER_LATEST_ABS = 6_376_277_000_000;
    uint256 constant ANSWER_PREV_ABS = 6_342_075_200_000;

    ObservationHarness h;

    function setUp() public {
        vm.createSelectFork("xlayer", FORK_BLOCK);
        h = new ObservationHarness();
    }

    function _src(int8 expo, uint8 bits, uint256 cap) internal pure returns (Source memory) {
        return Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: BTC_USD,
            bits: bits,
            expo: expo,
            cap: cap,
            offset: 0
        });
    }

    function _proof(uint80 roundId) internal pure returns (bytes memory) {
        return abi.encode(uint256(roundId));
    }

    // ------------------------------------------------------------------ the happy path

    /// @notice The real round, scaled to whole cents, is the observation a collar would see.
    function test_read_realRoundOnMainnet() public view {
        (Observation.Reading memory r, Observation.Fault f) =
            h.read(_src(-2, 24, CAP24), _proof(ROUND_LATEST), TS_LATEST, 3600);
        assertEq(uint256(f), uint256(Observation.Fault.None), "no fault");
        assertEq(r.value, 6_376_277, "BTC in whole cents");
        assertEq(r.timestamp, TS_LATEST, "the reading speaks for its own round");
        // and the scaling really is the feed's answer, not a constant
        assertEq(r.value, ANSWER_LATEST_ABS / 1e6);
    }

    function test_read_scalesByTheDeclaredExponent() public view {
        (Observation.Reading memory whole,) = h.read(_src(0, 24, CAP24), _proof(ROUND_LATEST), TS_LATEST, 3600);
        assertEq(whole.value, 63_762, "whole dollars");
        (Observation.Reading memory cents,) = h.read(_src(-2, 24, CAP24), _proof(ROUND_LATEST), TS_LATEST, 3600);
        assertEq(cents.value, 6_376_277, "cents");
    }

    /// @notice A scale too fine for the declared width clamps instead of reverting, so a series
    ///         still settles rather than stranding. The author chose the width.
    function test_read_clampsAtTheDeclaredCap() public view {
        // expo -4 gives 637,627,700, far above a 24-bit cap.
        (Observation.Reading memory r, Observation.Fault f) =
            h.read(_src(-4, 24, CAP24), _proof(ROUND_LATEST), TS_LATEST, 3600);
        assertEq(uint256(f), uint256(Observation.Fault.None), "clamps, never faults");
        assertEq(r.value, CAP24, "clamped to the cap");
    }

    function test_read_acceptsAnEarlierRoundInsideTheWindow() public view {
        // ROUND_PREV is 10,626 s before TS_LATEST, so a 3-hour window reaches it.
        (Observation.Reading memory r, Observation.Fault f) =
            h.read(_src(-2, 24, CAP24), _proof(ROUND_PREV), TS_LATEST, 3 hours);
        assertEq(uint256(f), uint256(Observation.Fault.None));
        assertEq(r.value, ANSWER_PREV_ABS / 1e6, "the earlier price");
        assertEq(r.timestamp, TS_PREV);
    }

    /// @notice The window is two-sided, and the challenge rule is "strictly closer to observeAt".
    ///         These two real rounds are what a challenge would choose between.
    function test_distance_picksTheCloserOfTwoRealRounds() public pure {
        uint64 observeAt = TS_LATEST - 600; // ten minutes before the latest round
        uint64 dLatest = Observation.distance(TS_LATEST, observeAt);
        uint64 dPrev = Observation.distance(TS_PREV, observeAt);
        assertEq(dLatest, 600);
        assertEq(dPrev, 10_026);
        assertLt(dLatest, dPrev, "the later round is closer, so it wins a challenge");
    }

    function testFuzz_distance_isSymmetric(uint64 a, uint64 b) public pure {
        assertEq(Observation.distance(a, b), Observation.distance(b, a));
    }

    // ------------------------------------------------------------------ the refusals

    /// @notice THE test. A round that does not exist returns 160 bytes of zero and does NOT
    ///         revert, so a caller that only checks for a revert settles against a price of 0.
    function test_read_refusesANonexistentRound() public view {
        uint80 ghost = ROUND_LATEST + 5;

        // First, prove the feed really answers rather than reverting.
        (bool ok, bytes memory ret) = BTC_USD.staticcall(abi.encodeCall(IAggregatorV3.getRoundData, (ghost)));
        assertTrue(ok, "the call succeeds -- this is the trap");
        assertEq(ret.length, 160, "with a full, well-formed, all-zero answer");
        (, int256 answer,, uint256 updatedAt,) = abi.decode(ret, (uint80, int256, uint256, uint256, uint80));
        assertEq(answer, 0);
        assertEq(updatedAt, 0);

        // Then, that we refuse it.
        (Observation.Reading memory r, Observation.Fault f) =
            h.read(_src(-2, 24, CAP24), _proof(ghost), TS_LATEST, 3600);
        assertEq(uint256(f), uint256(Observation.Fault.NoAnswer), "refused");
        assertEq(r.value, 0, "a fault never yields a usable value");
    }

    function test_read_refusesARoundOutsideTheWindow() public view {
        (, Observation.Fault f) = h.read(_src(-2, 24, CAP24), _proof(ROUND_PREV), TS_LATEST, 3600);
        assertEq(uint256(f), uint256(Observation.Fault.OutsideWindow), "10,626s away, window 3,600s");
    }

    /// @notice A negative price must never be cast to a huge unsigned number.
    function test_read_refusesANonPositiveAnswer() public {
        vm.mockCall(
            BTC_USD,
            abi.encodeCall(IAggregatorV3.getRoundData, (ROUND_LATEST)),
            abi.encode(ROUND_LATEST, int256(-1), uint256(TS_LATEST), uint256(TS_LATEST), ROUND_LATEST)
        );
        (Observation.Reading memory r, Observation.Fault f) =
            h.read(_src(-2, 24, CAP24), _proof(ROUND_LATEST), TS_LATEST, 3600);
        assertEq(uint256(f), uint256(Observation.Fault.NotPositive));
        assertEq(r.value, 0, "and emphatically not 2**256 - 1 scaled");

        vm.mockCall(
            BTC_USD,
            abi.encodeCall(IAggregatorV3.getRoundData, (ROUND_LATEST)),
            abi.encode(ROUND_LATEST, int256(0), uint256(TS_LATEST), uint256(TS_LATEST), ROUND_LATEST)
        );
        (, f) = h.read(_src(-2, 24, CAP24), _proof(ROUND_LATEST), TS_LATEST, 3600);
        assertEq(uint256(f), uint256(Observation.Fault.NotPositive), "zero is not a price either");
    }

    function test_read_refusesAMalformedProof() public view {
        (, Observation.Fault f1) = h.read(_src(-2, 24, CAP24), hex"00", TS_LATEST, 3600);
        assertEq(uint256(f1), uint256(Observation.Fault.BadProof), "wrong length");

        (, Observation.Fault f2) =
            h.read(_src(-2, 24, CAP24), abi.encode(uint256(type(uint80).max) + 1), TS_LATEST, 3600);
        assertEq(uint256(f2), uint256(Observation.Fault.BadProof), "above uint80, refused not truncated");
    }

    function test_read_faultsWhenTheFeedReverts() public {
        vm.mockCallRevert(BTC_USD, abi.encodeCall(IAggregatorV3.getRoundData, (ROUND_LATEST)), "boom");
        (, Observation.Fault f) = h.read(_src(-2, 24, CAP24), _proof(ROUND_LATEST), TS_LATEST, 3600);
        assertEq(uint256(f), uint256(Observation.Fault.CallFailed));
    }

    function test_read_faultsOnAShortReturn() public {
        vm.mockCall(BTC_USD, abi.encodeCall(IAggregatorV3.getRoundData, (ROUND_LATEST)), abi.encode(uint256(1)));
        (, Observation.Fault f) = h.read(_src(-2, 24, CAP24), _proof(ROUND_LATEST), TS_LATEST, 3600);
        assertEq(uint256(f), uint256(Observation.Fault.CallFailed), "160 bytes or nothing");
    }

    /// @notice An exponent finer than the feed's own decimals would make the scaling a
    ///         multiplication. Registration refuses it; this is the second line of defence.
    function test_read_refusesAnImpossibleExponent() public view {
        (, Observation.Fault f) = h.read(_src(-18, 24, CAP24), _proof(ROUND_LATEST), TS_LATEST, 3600);
        assertEq(uint256(f), uint256(Observation.Fault.BadDecimals), "8 decimals - 18 < 0");
    }

    /// @notice The library must never revert, whatever a settler hands it, so that settlement can
    ///         always fall back rather than being blocked.
    function testFuzz_read_neverReverts(bytes calldata proof, uint64 observeAt, uint32 window) public view {
        h.read(_src(-2, 24, CAP24), proof, observeAt, window);
    }

    // ------------------------------------------------------------------ packing

    function test_pack_isLsbFirstAndExactlyCeilNIn() public view {
        Source[] memory srcs = new Source[](1);
        srcs[0] = _src(-2, 24, CAP24);
        uint256[] memory vals = new uint256[](1);
        vals[0] = 6_376_277; // 0x614B55  ->  LSB-first on the wire: 55 4B 61

        bytes memory obs = h.pack(srcs, vals, 24);
        assertEq(obs.length, 3, "ceil(24/8)");
        assertEq(obs, hex"554b61", "little-endian, which is what LSB-first packing produces");
        // and it round-trips: the circuit reads this back as the same integer
        uint256 back;
        for (uint256 i = obs.length; i > 0; --i) {
            back = (back << 8) | uint256(uint8(obs[i - 1]));
        }
        assertEq(back, 6_376_277, "LSB-first packing is a little-endian integer");
    }

    function test_pack_twoSourcesInDeclarationOrder() public view {
        Source[] memory srcs = new Source[](2);
        srcs[0] = _src(-2, 8, 255);
        srcs[1] = _src(-2, 8, 255);
        uint256[] memory vals = new uint256[](2);
        vals[0] = 0xAB;
        vals[1] = 0xCD;
        bytes memory obs = h.pack(srcs, vals, 16);
        assertEq(obs, hex"abcd", "source 0 fills the low bits");
    }

    /// @notice An unused high bit of the last byte stays zero, as TAP-02 section 5 requires.
    function test_pack_leavesPaddingBitsZero() public view {
        Source[] memory srcs = new Source[](1);
        srcs[0] = _src(-2, 12, 4095);
        uint256[] memory vals = new uint256[](1);
        vals[0] = 0xFFF;
        bytes memory obs = h.pack(srcs, vals, 12);
        assertEq(obs.length, 2);
        assertEq(obs, hex"ff0f", "bits 12..15 are not set");
    }

    function test_pack_refusesAWidthThatIsNotTheCircuitsInput() public {
        Source[] memory srcs = new Source[](1);
        srcs[0] = _src(-2, 8, 255);
        uint256[] memory vals = new uint256[](1);
        vals[0] = 1;
        vm.expectRevert("observation width");
        h.pack(srcs, vals, 24);
    }

    /// @notice Only `bits` bits of a value are ever read, so a value above the cap -- which
    ///         cannot happen after `read`, but could from a future caller -- cannot bleed into
    ///         the next source's bits.
    function test_pack_ignoresBitsAboveTheDeclaredWidth() public view {
        Source[] memory srcs = new Source[](2);
        srcs[0] = _src(-2, 8, 255);
        srcs[1] = _src(-2, 8, 255);
        uint256[] memory vals = new uint256[](2);
        vals[0] = 0xFFFF; // twice as wide as declared
        vals[1] = 0x01;
        bytes memory obs = h.pack(srcs, vals, 16);
        assertEq(obs, hex"ff01", "the overflow is dropped, not carried");
    }
}
