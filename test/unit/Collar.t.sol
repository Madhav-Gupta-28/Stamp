// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {stdJson} from "forge-std/StdJson.sol";

import {PayoffCircuit} from "../../src/PayoffCircuit.sol";

/// @notice Ties the compiled collar netlist to the payoff the protocol claims it settles.
///
/// `tools/compile_instruments.py` proves the netlist computes `min(x, K)` on all 16,777,216 inputs.
/// That is a statement about the circuit alone. This is the other half: that `min(x, K)` fed
/// through the vault's own arithmetic is Aarka's floor payoff, `min(S,K)/S`, at the exact
/// values the compiler produced -- so the circuit, the envelope and the economics are checked
/// against each other rather than each against its own idea of the answer.
contract CollarTest is Test {
    using stdJson for string;

    uint256 constant ONE = PayoffCircuit.ONE;
    string json;
    uint256 strike;

    function setUp() public {
        json = vm.readFile("tools/collar_vectors.json");
        assertEq(json.readString(".format"), "stamp-instrument-vectors/1", "unexpected fixture");
        strike = json.readUint(".strike");
    }

    /// @notice The fixture's own numbers, not numbers written here: for every probe the compiler
    ///         recorded, the circuit's output is `min(x, K)` and the weight is `min(x,K)/x`.
    function test_everyProbeIsTheCollarPayoff() public view {
        uint256 n = json.readUint(".shape.nIn");
        assertEq(n, 24, "the fixture should be the 24-bit collar");

        for (uint256 i; i < 9; ++i) {
            string memory k = string.concat(".probes[", vm.toString(i), "]");
            if (!vm.keyExistsJson(json, k)) break;
            uint256 x = json.readUint(string.concat(k, ".x"));
            uint256 expected = json.readUint(string.concat(k, ".expected"));
            uint256 fromCircuit = json.readUint(string.concat(k, ".circuit"));

            assertEq(fromCircuit, expected, "the circuit disagrees with min(x, K)");
            assertEq(expected, x < strike ? x : strike, "and min(x, K) is not what it says");

            if (x == 0) continue; // the denominator is the observation; zero takes the fallback
            (uint256 w, PayoffCircuit.Fault f) = PayoffCircuit.weigh(fromCircuit, x);
            assertEq(uint256(f), uint256(PayoffCircuit.Fault.None));
            assertLe(w, ONE, "I-3 holds at every probe");
            // Aarka's floor payoff, computed independently of the circuit
            assertEq(w, (Math_min(x, strike) * ONE) / x, "not min(S,K)/S");
        }
    }

    /// @notice Below the strike the floor keeps everything; above it, exactly K/S. Written out
    ///         so the two regimes are named rather than inferred from a loop.
    function test_theTwoRegimes() public view {
        (uint256 below,) = PayoffCircuit.weigh(strike - 1, strike - 1);
        assertEq(below, ONE, "at or below the strike the floor keeps the whole share");

        (uint256 above,) = PayoffCircuit.weigh(strike, 25_000);
        assertEq(above, (strike * ONE) / 25_000, "above it, exactly K/S");
        assertEq(above, 0.88e18, "which at K = 22,000 and S = 25,000 is 0.88");
    }

    /// @notice The upside leg is the remainder, and the two always sum to the deposit -- which
    ///         is why `redeem` never has to be switched off.
    function testFuzz_theTwoLegsAlwaysSumToTheShare(uint24 price) public view {
        uint256 x = uint256(price);
        if (x == 0) return;
        uint256 num = x < strike ? x : strike;
        (uint256 w,) = PayoffCircuit.weigh(num, x);
        (uint256 senior, uint256 junior) = PayoffCircuit.split(1e18, w);
        assertEq(senior + junior, 1e18, "conservation at every price the circuit can see");
    }

    function Math_min(uint256 a, uint256 b) private pure returns (uint256) {
        return a < b ? a : b;
    }
}
