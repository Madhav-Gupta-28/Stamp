// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {ITapeOutProcessor, IBeacon} from "../../src/ITapeOut.sol";
import {CircuitPin, Pin} from "../../src/CircuitPin.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

import {PayoffCircuit} from "../../src/PayoffCircuit.sol";

/// @notice Every assertion here runs against real X Layer mainnet state at a pinned block.
///         Nothing is mocked except the tamper cases, which exist to prove the pins fire.
contract CircuitPinForkTest is Test {
    // Cerebr, a TapeOut processor on X Layer mainnet (chain 196).
    ITapeOutProcessor constant PROCESSOR = ITapeOutProcessor(0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF);
    // The ERC-1967 beacon behind it, read from storage slot
    // 0xa3f0ad74e5423aebfd80d3ef4346578335a9a72aeaee59ff6cb3582b35133d50.
    IBeacon constant BEACON = IBeacon(0xf70d1ed4f62CF3780157B0b421b7E2F45bD0991C);

    uint256 constant FORK_BLOCK = 76_239_082;

    // Circuit #14 — integrate-and-fire neuron, 17 NAND + 2 LATCH, 2 in / 1 out.
    uint256 constant SEQ = 14;
    // Circuit #16 — tic-tac-toe network, 590 flat NAND, 18 in / 9 out, no state.
    uint256 constant COMB = 16;

    function setUp() public {
        vm.createSelectFork("xlayer", FORK_BLOCK);
    }

    // ------------------------------------------------------------------ the pins

    function test_pin_recordsRealCombinationalCircuit() public view {
        Pin memory p = CircuitPin.take(PROCESSOR, BEACON, COMB);
        assertEq(p.implementation, 0x977f217887E085D298Cb3819cDAD5A0ee35F29B2, "implementation");
        assertEq(p.netlistHash, 0x2cf4c7d16fd9779e424d6027341be628fb2ffc84259f3afe722dfa456ab58e34, "netlistHash");
        assertEq(p.nIn, 18);
        assertEq(p.nOut, 9);
        assertEq(p.nLatch, 0);
        assertEq(p.nGates, 590);
    }

    function test_pin_recordsRealSequentialCircuit() public view {
        Pin memory p = CircuitPin.take(PROCESSOR, BEACON, SEQ);
        assertEq(p.netlistHash, 0x87b6ca44e85864992a777628b58eb481d0493adfd9c3caf99e24ec28bbac6720, "netlistHash");
        assertEq(p.nLatch, 2, "two latches");
        assertEq(p.nGates, 19, "17 NAND + 2 LATCH");
    }

    /// @notice The pin is five hashes, not one, because they fail independently.
    function test_pin_recordsTheWholeTrustChain() public view {
        Pin memory p = CircuitPin.take(PROCESSOR, BEACON, COMB);
        assertEq(p.processorHash, address(PROCESSOR).codehash, "processor code");
        assertEq(p.beaconHash, address(BEACON).codehash, "beacon code");
        assertEq(p.implHash, p.implementation.codehash, "interpreter code");
        assertTrue(p.processorHash != p.beaconHash && p.beaconHash != p.implHash, "three distinct hashes");
    }

    /// @notice A processor whose own code changed is refused even if it still answers correctly.
    function test_intact_falseWhenProcessorCodeChanges() public view {
        Pin memory p = CircuitPin.take(PROCESSOR, BEACON, COMB);
        assertTrue(CircuitPin.intact(p, PROCESSOR, BEACON, COMB), "sanity");
        p.processorHash = keccak256("something else");
        assertFalse(CircuitPin.intact(p, PROCESSOR, BEACON, COMB), "processor code hash is not checked");
    }

    /// @notice And so is an interpreter whose code changed at a fixed address.
    function test_intact_falseWhenInterpreterCodeChanges() public view {
        Pin memory p = CircuitPin.take(PROCESSOR, BEACON, COMB);
        p.implHash = keccak256("something else");
        assertFalse(CircuitPin.intact(p, PROCESSOR, BEACON, COMB), "interpreter code hash is not checked");
    }

    function test_intact_trueWhenNothingChanged() public view {
        Pin memory p = CircuitPin.take(PROCESSOR, BEACON, COMB);
        assertTrue(CircuitPin.intact(p, PROCESSOR, BEACON, COMB));
    }

    function test_intact_falseWhenInterpreterUpgraded() public {
        Pin memory p = CircuitPin.take(PROCESSOR, BEACON, COMB);
        vm.mockCall(address(BEACON), abi.encodeCall(IBeacon.implementation, ()), abi.encode(address(0xBAD)));
        assertFalse(CircuitPin.intact(p, PROCESSOR, BEACON, COMB), "beacon pin must fire");
    }

    function test_intact_falseWhenNetlistMutated() public {
        Pin memory p = CircuitPin.take(PROCESSOR, BEACON, COMB);
        vm.mockCall(
            address(PROCESSOR),
            abi.encodeCall(ITapeOutProcessor.netlist, (COMB)),
            abi.encode(bytes(hex"00000000000000"))
        );
        assertFalse(CircuitPin.intact(p, PROCESSOR, BEACON, COMB), "netlist pin must fire");
    }

    function test_intact_falseWhenPinoutChanged() public {
        Pin memory p = CircuitPin.take(PROCESSOR, BEACON, COMB);
        vm.mockCall(
            address(PROCESSOR),
            abi.encodeCall(ITapeOutProcessor.circuitInfo, (COMB)),
            abi.encode(uint256(18), uint256(9), uint256(0), uint256(591))
        );
        assertFalse(CircuitPin.intact(p, PROCESSOR, BEACON, COMB), "pinout pin must fire");
    }

    /// @dev The two pins catch different things. This is the direction that can be tested in
    ///      isolation: mutate the netlist and the interpreter is still the pinned one, so only the
    ///      netlist pin can possibly fire.
    function test_netlistPin_catchesWhatBeaconPinCannot() public {
        Pin memory p = CircuitPin.take(PROCESSOR, BEACON, COMB);
        vm.mockCall(
            address(PROCESSOR),
            abi.encodeCall(ITapeOutProcessor.netlist, (COMB)),
            abi.encode(bytes(hex"00000000000000"))
        );
        assertEq(BEACON.implementation(), p.implementation, "interpreter is unchanged");
        assertFalse(CircuitPin.intact(p, PROCESSOR, BEACON, COMB), "netlist pin fires alone");
    }

    /// @notice The other direction cannot be mocked, and what happens instead is worth recording.
    ///         The processor IS the beacon proxy. Pointing the beacon at a codeless address does
    ///         not revert: DELEGATECALL to an address with no code SUCCEEDS and returns empty
    ///         data. So a bad upgrade makes every call quietly return nothing.
    function test_beaconUpgradeToCodelessImplementationReturnsEmptyData() public {
        vm.mockCall(address(BEACON), abi.encodeCall(IBeacon.implementation, ()), abi.encode(address(0xBAD)));
        (bool ok, bytes memory ret) = address(PROCESSOR).staticcall(abi.encodeCall(ITapeOutProcessor.netlist, (COMB)));
        assertTrue(ok, "the call succeeds -- this is the trap");
        assertEq(ret.length, 0, "but there is no answer in it");
    }

    /// @notice Why the reader checks the exact return length instead of trusting the success flag.
    ///         A naive `(bool ok, ) = ...` would read `ok == true` here and settle on garbage.
    function test_strictDecoding_catchesAnEmptyReturn() public {
        Pin memory p = CircuitPin.take(PROCESSOR, BEACON, COMB);
        vm.mockCall(address(BEACON), abi.encodeCall(IBeacon.implementation, ()), abi.encode(address(0xBAD)));
        (uint256 num, PayoffCircuit.Fault fault) = PayoffCircuit.readNumerator(PROCESSOR, COMB, p, hex"000000");
        assertEq(uint256(fault), uint256(PayoffCircuit.Fault.BadEncoding), "degrades, never guesses");
        assertEq(num, 0, "a fault never yields a usable numerator");
    }

    /// @notice And the pin still refuses to settle, by both checks at once.
    function test_intact_falseWhenProcessorAnswersNothing() public {
        Pin memory p = CircuitPin.take(PROCESSOR, BEACON, COMB);
        vm.mockCall(address(BEACON), abi.encodeCall(IBeacon.implementation, ()), abi.encode(address(0xBAD)));
        assertFalse(CircuitPin.intact(p, PROCESSOR, BEACON, COMB));
    }

    // ------------------------------------------------------------------ step() carries state

    /// @notice The claim Parts 4 and 6 of the design rest on: a contract can run a latched circuit
    ///         inside a transaction and carry its state, because `step` is pure.
    function test_step_carriesStateOnMainnet() public view {
        bytes memory spike = hex"01";
        bytes memory quiet = hex"00";

        (bytes memory s1, bytes memory o1) = PROCESSOR.step(SEQ, hex"00", spike);
        assertEq(uint8(s1[0]), 1, "first spike -> state 1");
        assertEq(uint8(o1[0]), 0, "no fire yet");

        (bytes memory s2, bytes memory o2) = PROCESSOR.step(SEQ, s1, spike);
        assertEq(uint8(s2[0]), 2, "second spike -> state 2");
        assertEq(uint8(o2[0]), 0, "no fire yet");

        (bytes memory s3, bytes memory o3) = PROCESSOR.step(SEQ, s2, spike);
        assertEq(uint8(o3[0]), 1, "third spike fires");
        assertEq(uint8(s3[0]), 0, "and resets");

        (bytes memory held,) = PROCESSOR.step(SEQ, hex"02", quiet);
        assertEq(uint8(held[0]), 2, "state persists with no input");
    }

    // ------------------------------------------------------------------ the reader

    function test_readNumerator_onRealCircuit() public view {
        Pin memory p = CircuitPin.take(PROCESSOR, BEACON, COMB);
        (uint256 num, PayoffCircuit.Fault fault) = PayoffCircuit.readNumerator(PROCESSOR, COMB, p, hex"000000");
        assertEq(uint256(fault), uint256(PayoffCircuit.Fault.None), "no fault");
        // #16 is tic-tac-toe: on an empty board it plays the centre, bit 4 of a 9-bit one-hot.
        assertEq(num, 16, "LSB-first one-hot move");
    }

    /// @notice The chain reads a short observation leniently and answers anyway, so the reader
    ///         has to assert the width itself. Invariant I-6.
    function test_readNumerator_refusesAMissizedObservation() public view {
        Pin memory p = CircuitPin.take(PROCESSOR, BEACON, COMB); // nIn = 18, so 3 bytes
        for (uint256 i = 0; i < 3; ++i) {
            bytes memory wrong = new bytes(i == 2 ? 4 : i);
            (uint256 num, PayoffCircuit.Fault fault) = PayoffCircuit.readNumerator(PROCESSOR, COMB, p, wrong);
            assertEq(uint256(fault), uint256(PayoffCircuit.Fault.BadObservation), "must refuse");
            assertEq(num, 0);
        }
    }

    function test_readNumeratorSequential_onRealLatchedCircuit() public view {
        Pin memory p = CircuitPin.take(PROCESSOR, BEACON, SEQ);
        (uint256 num, bytes memory next, PayoffCircuit.Fault fault) =
            PayoffCircuit.readNumeratorSequential(PROCESSOR, SEQ, p, hex"00", hex"01");
        assertEq(uint256(fault), uint256(PayoffCircuit.Fault.None), "no fault");
        assertEq(next.length, 1, "state width follows nLatch");
        assertEq(uint8(next[0]), 1, "state advanced");
        assertEq(num, 0, "no fire on the first spike");
    }

    function test_readNumerator_rejectsWrongStateWidth() public view {
        Pin memory p = CircuitPin.take(PROCESSOR, BEACON, SEQ);
        (,, PayoffCircuit.Fault fault) = PayoffCircuit.readNumeratorSequential(PROCESSOR, SEQ, p, hex"0000", hex"01");
        assertEq(uint256(fault), uint256(PayoffCircuit.Fault.BadWidth), "must refuse a mis-sized state");
    }

    function test_readNumerator_faultsWhenProcessorReverts() public {
        Pin memory p = CircuitPin.take(PROCESSOR, BEACON, COMB);
        vm.mockCallRevert(address(PROCESSOR), abi.encodeCall(ITapeOutProcessor.eval, (COMB, hex"000000")), "boom");
        (uint256 num, PayoffCircuit.Fault fault) = PayoffCircuit.readNumerator(PROCESSOR, COMB, p, hex"000000");
        assertEq(uint256(fault), uint256(PayoffCircuit.Fault.CallFailed));
        assertEq(num, 0, "a fault never yields a usable numerator");
    }

    /// @notice A circuit returning more than its denominator cannot over-pay the senior claim:
    ///         `min` caps the weight at full scale instead of reverting, so a broken instrument
    ///         still settles inside the envelope rather than stranding the series.
    function test_weigh_clampsANumeratorAboveTheDenominator() public {
        Pin memory p = CircuitPin.take(PROCESSOR, BEACON, COMB);
        p.nOut = 16;
        vm.mockCall(
            address(PROCESSOR),
            abi.encodeCall(ITapeOutProcessor.eval, (COMB, hex"000000")),
            abi.encode(bytes(hex"ffff"))
        );
        (uint256 num, PayoffCircuit.Fault fault) = PayoffCircuit.readNumerator(PROCESSOR, COMB, p, hex"000000");
        assertEq(uint256(fault), uint256(PayoffCircuit.Fault.None));
        assertEq(num, 65_535, "the circuit is free to return anything it likes");

        uint256 w;
        (w, fault) = PayoffCircuit.weigh(num, 25_000);
        assertEq(uint256(fault), uint256(PayoffCircuit.Fault.None));
        assertEq(w, PayoffCircuit.ONE, "clamped to full scale, never beyond it");
    }

    function test_weigh_refusesAZeroDenominator() public pure {
        (uint256 w, PayoffCircuit.Fault fault) = PayoffCircuit.weigh(1, 0);
        assertEq(uint256(fault), uint256(PayoffCircuit.Fault.ZeroDenominator));
        assertEq(w, 0);
    }

    /// @notice The collar, exactly as ARCHITECTURE.md section 6.3 works it: min(S,K)/S.
    function test_weigh_reproducesTheCollar() public pure {
        uint256 strike = 22_000; // $220.00 in cents
        (uint256 w,) = PayoffCircuit.weigh(Math.min(25_000, strike), 25_000);
        assertEq(w, 0.88e18, "S above the strike: the floor keeps K/S");
        (w,) = PayoffCircuit.weigh(Math.min(19_000, strike), 19_000);
        assertEq(w, PayoffCircuit.ONE, "S below the strike: the floor keeps everything");
    }

    function test_readNumerator_decodesLsbFirst() public {
        Pin memory p = CircuitPin.take(PROCESSOR, BEACON, COMB);
        p.nOut = 16;
        // 2,500 = 0x09C4, little-endian on the wire.
        vm.mockCall(
            address(PROCESSOR),
            abi.encodeCall(ITapeOutProcessor.eval, (COMB, hex"000000")),
            abi.encode(bytes(hex"c409"))
        );
        (uint256 num, PayoffCircuit.Fault fault) = PayoffCircuit.readNumerator(PROCESSOR, COMB, p, hex"000000");
        assertEq(uint256(fault), uint256(PayoffCircuit.Fault.None));
        assertEq(num, 2500, "bit-packed LSB-first");
    }

    // ------------------------------------------------------------------ conservation

    /// @notice Conservation holds for EVERY numerator a circuit could return, not only for
    ///         weights we chose. This is the envelope, fuzzed end to end.
    function testFuzz_envelope_conservesExactly(uint256 collateral, uint64 num, uint256 den) public pure {
        collateral = bound(collateral, 0, type(uint128).max);
        den = bound(den, 1, type(uint64).max);
        (uint256 w, PayoffCircuit.Fault fault) = PayoffCircuit.weigh(num, den);
        assertEq(uint256(fault), uint256(PayoffCircuit.Fault.None));
        assertLe(w, PayoffCircuit.ONE, "the weight can never exceed full scale");
        (uint256 senior, uint256 junior) = PayoffCircuit.split(collateral, w);
        assertEq(senior + junior, collateral, "no dust created or destroyed");
        assertLe(senior, collateral);
    }

    function test_split_boundaries() public pure {
        (uint256 s, uint256 j) = PayoffCircuit.split(1e18, 0);
        assertEq(s, 0);
        assertEq(j, 1e18, "w=0 sends everything to the junior claim");
        (s, j) = PayoffCircuit.split(1e18, PayoffCircuit.ONE);
        assertEq(s, 1e18, "w=ONE sends everything to the senior claim");
        assertEq(j, 0);
    }
}
