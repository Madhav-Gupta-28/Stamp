// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {PayoffCircuit} from "../../src/PayoffCircuit.sol";

/// @notice The conservation envelope is the only thing standing between an arbitrary netlist
///         written by a stranger and the collateral. Everything here is a property over the
///         whole input domain rather than an example, because the circuit's output is chosen
///         by somebody else and "we tested the cases we thought of" is not a security argument.
contract EnvelopeTest is Test {
    uint256 constant ONE = PayoffCircuit.ONE;

    // ---------------------------------------------------------------- the weight is bounded

    /// @notice I-3, over the entire domain a circuit can reach: `nOut <= 64`, so `num` can be
    ///         any uint64, and the denominator any non-zero uint256.
    function testFuzz_weigh_isNeverAboveFullScale(uint64 num, uint256 den) public pure {
        den = bound(den, 1, type(uint256).max);
        (uint256 w, PayoffCircuit.Fault f) = PayoffCircuit.weigh(num, den);
        assertEq(uint256(f), uint256(PayoffCircuit.Fault.None));
        assertLe(w, ONE, "a circuit cannot produce a weight above full scale");
    }

    /// @notice And over a domain wider than a circuit can reach, in case `nOut` is ever raised.
    function testFuzz_weigh_isNeverAboveFullScaleForAnyNumerator(uint256 num, uint256 den) public pure {
        den = bound(den, 1, type(uint256).max);
        (uint256 w,) = PayoffCircuit.weigh(num, den);
        assertLe(w, ONE);
    }

    function test_weigh_hitsTheBoundariesExactly() public pure {
        (uint256 wZero,) = PayoffCircuit.weigh(0, 1);
        assertEq(wZero, 0, "nothing to the senior claim");
        (uint256 wEq,) = PayoffCircuit.weigh(12_345, 12_345);
        assertEq(wEq, ONE, "num == den is full scale, exactly");
        (uint256 wOver,) = PayoffCircuit.weigh(type(uint256).max, 7);
        assertEq(wOver, ONE, "clamped, not wrapped");
        (uint256 wHalf,) = PayoffCircuit.weigh(1, 2);
        assertEq(wHalf, ONE / 2);
    }

    function testFuzz_weigh_equalOperandsAreAlwaysFullScale(uint256 d) public pure {
        d = bound(d, 1, type(uint128).max);
        (uint256 w,) = PayoffCircuit.weigh(d, d);
        assertEq(w, ONE, "a payoff that says 'all of it' must pay all of it");
    }

    function testFuzz_weigh_isMonotonicInTheNumerator(uint64 a, uint64 b, uint256 den) public pure {
        den = bound(den, 1, type(uint64).max);
        if (a > b) (a, b) = (b, a);
        (uint256 wa,) = PayoffCircuit.weigh(a, den);
        (uint256 wb,) = PayoffCircuit.weigh(b, den);
        assertLe(wa, wb, "more numerator can never mean less senior");
    }

    function test_weigh_refusesAZeroDenominator() public pure {
        (uint256 w, PayoffCircuit.Fault f) = PayoffCircuit.weigh(1, 0);
        assertEq(uint256(f), uint256(PayoffCircuit.Fault.ZeroDenominator));
        assertEq(w, 0);
    }

    // ---------------------------------------------------------------- the split conserves

    /// @notice I-2. The property the whole design rests on, over every weight and every size.
    function testFuzz_split_conservesExactly(uint256 collateral, uint256 w) public pure {
        w = bound(w, 0, ONE);
        (uint256 senior, uint256 junior) = PayoffCircuit.split(collateral, w);
        assertEq(senior + junior, collateral, "no dust created or destroyed");
        assertLe(senior, collateral, "the senior claim can never exceed the collateral");
    }

    /// @notice End to end: a numerator a hostile circuit chose, through the weight, into the
    ///         split. This is the composition that actually runs, and it is the one that has to
    ///         hold -- `weigh` and `split` being individually correct is not sufficient.
    function testFuzz_envelope_holdsForEveryCircuitOutput(uint256 collateral, uint64 num, uint64 den) public pure {
        collateral = bound(collateral, 0, type(uint128).max);
        den = uint64(bound(den, 1, type(uint64).max));
        (uint256 w, PayoffCircuit.Fault f) = PayoffCircuit.weigh(num, den);
        assertEq(uint256(f), uint256(PayoffCircuit.Fault.None));
        (uint256 senior, uint256 junior) = PayoffCircuit.split(collateral, w);
        assertEq(senior + junior, collateral);
        assertLe(senior, collateral);
        assertLe(junior, collateral);
    }

    function test_split_hitsTheBoundariesExactly() public pure {
        (uint256 s0, uint256 j0) = PayoffCircuit.split(1e18, 0);
        assertEq(s0, 0);
        assertEq(j0, 1e18);
        (uint256 s1, uint256 j1) = PayoffCircuit.split(1e18, ONE);
        assertEq(s1, 1e18, "full scale pays the whole collateral");
        assertEq(j1, 0);
        (uint256 sz, uint256 jz) = PayoffCircuit.split(0, ONE / 3);
        assertEq(sz, 0);
        assertEq(jz, 0, "an empty series splits into nothing, not a revert");
    }

    /// @notice Rounding has exactly one direction, and it is towards the vault.
    function testFuzz_split_neverRoundsUp(uint256 collateral, uint256 w) public pure {
        collateral = bound(collateral, 0, type(uint128).max);
        w = bound(w, 0, ONE);
        (uint256 senior,) = PayoffCircuit.split(collateral, w);
        // senior is the floor of collateral * w / ONE, so senior * ONE <= collateral * w
        assertLe(senior * ONE, collateral * w, "the senior leg never rounds in its own favour");
    }

    /// @notice The sum over many claims can never exceed the supply, which is the solvency
    ///         proof of ARCHITECTURE.md section 8.2 reduced to a property.
    function testFuzz_solvency_manyClaimsNeverExceedTheBalance(uint256 supply, uint256 w, uint8 parts) public pure {
        supply = bound(supply, 0, type(uint112).max);
        w = bound(w, 0, ONE);
        uint256 n = uint256(parts) % 16 + 1;
        uint256 chunk = supply / n;

        uint256 paid;
        for (uint256 i; i < n; ++i) {
            (uint256 s, uint256 j) = PayoffCircuit.split(chunk, w);
            paid += s + j; // a senior claim and a junior claim of the same size
        }
        // whatever is left over after integer division of the supply into n parts
        paid += supply - chunk * n;
        assertLe(paid, supply, "the vault cannot pay out more than it holds");
    }

    /// @notice A redeemed pair is worth exactly its face, at every weight, which is why `redeem`
    ///         never has to be switched off.
    function testFuzz_redeemIsAlwaysExact(uint256 amount, uint256 w) public pure {
        amount = bound(amount, 0, type(uint128).max);
        w = bound(w, 0, ONE);
        (uint256 senior, uint256 junior) = PayoffCircuit.split(amount, w);
        assertEq(senior + junior, amount, "one of each is always exactly one unit of collateral");
    }

    /// @notice `PayoffCircuit.split` and the vault disagree by design, and that must stay true.
    ///
    /// `split` makes the junior leg the remainder, so the two legs sum to the collateral exactly.
    /// The vault cannot do that: the legs are burned by different people at different times, so
    /// it floors each one independently and the sum can fall one unit short. Section 16.27
    /// retracted the opposite claim, and one unit of dust was then observed on **both** live
    /// mainnet series. This test exists so that nobody reconciles the two by changing the vault.
    function test_theVaultDoesNotSplitTheWayThisLibraryDoes() public pure {
        uint256 amount = 100_000_000;
        uint256 w = 841_392_754_060_224_873; // series #2's live weight

        (uint256 exactSenior, uint256 exactJunior) = PayoffCircuit.split(amount, w);
        assertEq(exactSenior + exactJunior, amount, "split is exact: the junior leg is a remainder");

        // What the vault actually pays: each leg floored on its own.
        uint256 paidSenior = Math.mulDiv(amount, w, ONE);
        uint256 paidJunior = Math.mulDiv(amount, ONE - w, ONE);
        assertEq(paidSenior, 84_139_275, "the floor leg, as paid on chain");
        assertEq(paidJunior, 15_860_724, "the upside leg, as paid on chain");
        assertEq(paidSenior + paidJunior, amount - 1, "one unit short -- the dust that is really there");

        // The senior legs agree; the whole divergence is in the junior leg.
        assertEq(paidSenior, exactSenior, "both floor the senior leg identically");
        assertEq(exactJunior - paidJunior, 1, "and the remainder keeps the unit the vault leaves");
    }
}