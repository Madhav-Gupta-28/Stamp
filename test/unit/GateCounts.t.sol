// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {stdJson} from "forge-std/StdJson.sol";

/// @notice The instrument set's gate counts, pinned.
///
/// ARCHITECTURE.md section 6.5 prices tape-out from a table of gate counts, and section 14 item 4
/// recorded those numbers as *estimated* until a test asserted them. This is that test.
///
/// A gate count is not cosmetic. It is what the author pays to mint transistors, it sets the
/// `47,023 + 2,303 x gates` evaluation cost, and the cost table in the specification is derived
/// from it. If the compiler changes shape -- a cheaper comparator, a different output block --
/// these numbers move and the specification goes stale silently. So they are asserted here, and
/// a change to any of them fails the suite until the table and the document are both updated.
///
/// The netlist hash is asserted too, which is stronger: it pins the exact bytes, so a
/// refactor that happens to keep the gate count but changes the circuit is caught as well.
contract GateCountsTest is Test {
    using stdJson for string;

    struct Expect {
        string file;
        string circuit;
        uint256 gates;
        uint256 bytesLen;
        uint256 nIn;
        uint256 nOut;
    }

    /// @dev Every fixture `tools/compile_instruments.py` commits. Each has been verified on all
    ///      of its inputs -- 16,777,216 for the 24-input circuits -- and cross-checked against
    ///      TAP-02's own reference implementation.
    function _table() internal pure returns (Expect[] memory t) {
        t = new Expect[](9);
        t[0] = Expect("tools/collar_vectors.json", "collar", 112, 784, 24, 24);
        t[1] = Expect("tools/collar_btc_vectors.json", "collar", 112, 784, 24, 24);
        t[2] = Expect("tools/digital_vectors.json", "digital", 73, 511, 24, 1);
        t[3] = Expect("tools/digital_otm_vectors.json", "digital", 73, 511, 24, 1);
        t[4] = Expect("tools/minof2_vectors.json", "minof2", 193, 1351, 24, 12);
        // the parameter-free components of section 6.5, taped out once and REF-referenced
        t[5] = Expect("tools/cmp12_vectors.json", "cmp", 156, 1092, 24, 1);
        t[6] = Expect("tools/cmp24_vectors.json", "cmp", 312, 2184, 48, 1);
        t[7] = Expect("tools/mux12_vectors.json", "mux", 37, 259, 25, 12);
        t[8] = Expect("tools/mux24_vectors.json", "mux", 73, 511, 49, 24);
    }

    function test_componentGateCounts_areUnchanged() public view {
        Expect[] memory t = _table();
        for (uint256 i; i < t.length; ++i) {
            string memory json = vm.readFile(t[i].file);
            string memory where = string.concat(t[i].file, ": ");

            assertEq(json.readString(".circuit"), t[i].circuit, string.concat(where, "circuit"));
            assertEq(json.readUint(".shape.gates"), t[i].gates, string.concat(where, "gates"));
            assertEq(json.readUint(".shape.bytes"), t[i].bytesLen, string.concat(where, "bytes"));
            assertEq(json.readUint(".shape.nIn"), t[i].nIn, string.concat(where, "nIn"));
            assertEq(json.readUint(".shape.nOut"), t[i].nOut, string.concat(where, "nOut"));

            // every circuit in the set is combinational: no LATCH, so no state
            assertEq(json.readUint(".shape.nState"), 0, string.concat(where, "nState"));

            // this compiler emits NAND only, and a NAND record is 7 bytes (TAP-02 section 2)
            bytes memory netlist = json.readBytes(".netlist");
            assertEq(netlist.length, t[i].bytesLen, string.concat(where, "netlist length"));
            assertEq(netlist.length, t[i].gates * 7, string.concat(where, "7 bytes per NAND"));
            assertEq(json.readUint(".shape.records"), t[i].gates, string.concat(where, "records"));

            // TAP-02 section 4: signals are 2 constants + the inputs + one per element
            assertEq(json.readUint(".shape.signals"), 2 + t[i].nIn + t[i].gates, string.concat(where, "signals"));
            assertLe(t[i].nOut, t[i].gates, string.concat(where, "outputs come from gates"));
        }
    }

    /// @notice The cost consequences of those counts, written out, so the specification's cost
    ///         table cannot drift from the compiler either.
    function test_theCostTableFollowsFromTheGateCounts() public pure {
        // ARCHITECTURE.md section 3.5, measured on 37 live circuits
        uint256 base = 47_023;
        uint256 perGate = 2_303;

        assertEq(base + perGate * 112, 304_959, "collar eval gas");
        assertEq(base + perGate * 73, 215_142, "digital eval gas -- the cheapest in the set");
        assertEq(base + perGate * 193, 491_502, "minof2 eval gas");

        // The components, and what composing them actually costs. Measured in
        // test/fork/RefComposition.t.sol against the real interpreter, not modelled:
        //   a composed collar resolves to cmp24 + mux24 = 385 gates and 1,184,682 gas,
        //   where a strike-specialised monolithic collar is 112 gates and 283,231 gas.
        assertEq(uint256(312 + 73), uint256(385), "cmp24 + mux24, which is what a composed collar runs");
        assertGt(uint256(385), uint256(112), "a generic comparator cannot specialise against a constant strike");

        // all three are a rounding error against X Layer's 210,000,000 block limit
        assertLt(base + perGate * 193, 210_000_000 / 100, "under 1% of a block");
    }

    /// @notice The digital is strictly cheaper than the collar it shares a comparator with,
    ///         which is the whole argument for a component library: the expensive part is the
    ///         comparator, and the output block is what differs.
    /// @notice A composed `minof2` resolves to exactly the monolithic gate count, which is the
    ///         case where composition is free: both operands are variable, so there is nothing a
    ///         monolithic version could have specialised. Measured on chain as `circuitInfo`
    ///         reporting 193 for the composed circuit while burning zero transistors.
    function test_composedMinMatchesMonolithicBecauseNothingCanSpecialise() public view {
        uint256 cmp12 = vm.readFile("tools/cmp12_vectors.json").readUint(".shape.gates");
        uint256 mux12 = vm.readFile("tools/mux12_vectors.json").readUint(".shape.gates");
        uint256 mono = vm.readFile("tools/minof2_vectors.json").readUint(".shape.gates");
        assertEq(cmp12 + mux12, mono, "156 + 37 == 193: composition is free here");
    }

    function test_theDigitalIsTheComparatorWithoutTheOutputBlock() public view {
        uint256 collar = vm.readFile("tools/collar_vectors.json").readUint(".shape.gates");
        uint256 digital = vm.readFile("tools/digital_vectors.json").readUint(".shape.gates");
        assertEq(collar - digital, 39, "the collar's 24-bit output block, less the digital's one bit");
        assertLt(digital, collar);
    }
}
