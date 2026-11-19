// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";

import {ITapeOutProcessor, IBeacon} from "../../src/ITapeOut.sol";
import {Pin} from "../../src/CircuitPin.sol";
import {PayoffCircuit} from "../../src/PayoffCircuit.sol";
import {Instruments, ITapeOutFactory} from "../../src/Instrument.sol";
import {DenomKind, Instrument, Source, SourceKind} from "../../src/Types.sol";

/// @dev `Instruments` is a library, so its reverts happen at the test's own call depth and
///      `vm.expectRevert` cannot see them. This harness puts one external frame in the way.
///      It adds nothing and asserts nothing; it exists only so the revert tests are real.
contract InstrumentHarness {
    function validate(Instrument calldata ins, ITapeOutFactory factory)
        external
        view
        returns (Pin memory pin, IBeacon beacon, bool frozen)
    {
        return Instruments.validate(ins, factory);
    }

    function beaconFromCode(address processor) external view returns (IBeacon) {
        return Instruments.beaconFromCode(processor);
    }

    function interpreterIsFrozen(IBeacon beacon) external view returns (bool) {
        return Instruments.interpreterIsFrozen(beacon);
    }
}

/// @notice Registration is the only place an instrument is checked, so every rule gets a test
///         that proves it reverts. Run against real X Layer state: the processor, the factory,
///         the beacon and the circuits are all live.
contract InstrumentForkTest is Test {
    uint256 constant FORK_BLOCK = 76_251_727;

    ITapeOutFactory constant FACTORY = ITapeOutFactory(0x1f09DAeFA827f02CBb40967cc91b259763760761);
    address constant PROCESSOR = 0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF;
    address constant BEACON = 0xf70d1ed4f62CF3780157B0b421b7E2F45bD0991C;

    uint256 constant COMB = 16; // 18 in, 9 out, no state
    uint256 constant SEQ = 14; // 2 in, 1 out, 2 latches

    InstrumentHarness harness;

    function setUp() public {
        vm.createSelectFork("xlayer", FORK_BLOCK);
        harness = new InstrumentHarness();
    }

    // ------------------------------------------------------------------ fixtures

    /// @dev A well-formed instrument over circuit #16: one 18-bit observation, constant
    ///      denominator, observed a week out.
    function _valid() internal view returns (Instrument memory ins) {
        Source[] memory src = new Source[](1);
        src[0] = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4, // the live BTC/USD feed
            bits: 18,
            expo: -2,
            cap: (1 << 18) - 1,
            offset: 0
        });
        ins = Instrument({
            processor: PROCESSOR,
            circuitId: COMB,
            sources: src,
            denomKind: DenomKind.Constant,
            denomConst: 511, // 9 output bits
            denomSource: 0,
            observeAt: uint64(block.timestamp + 7 days),
            window: 3600,
            fallbackDelay: 3600 + 2 hours,
            fallbackW: PayoffCircuit.ONE,
            authorFeeBps: 25
        });
    }

    // ------------------------------------------------------------------ the happy path

    function test_validate_acceptsAWellFormedInstrument() public view {
        (Pin memory pin, IBeacon beacon, bool frozen) = harness.validate(_valid(), FACTORY);
        assertEq(address(beacon), BEACON, "beacon derived from the processor's own code");
        assertTrue(frozen, "the X Layer interpreter is frozen");
        assertEq(pin.nIn, 18);
        assertEq(pin.nOut, 9);
        assertEq(pin.nGates, 590);
    }

    /// @notice The claim the design rests on, asserted through the path a series will use.
    function test_interpreterIsFrozen_requiresBothConditions() public {
        assertTrue(harness.interpreterIsFrozen(IBeacon(BEACON)), "live beacon is frozen");

        // An owner reappearing is enough to withdraw the claim, without rejecting anything.
        vm.mockCall(BEACON, abi.encodeWithSignature("owner()"), abi.encode(address(0xA11CE)));
        assertFalse(harness.interpreterIsFrozen(IBeacon(BEACON)), "an owned beacon is not frozen");
    }

    /// @notice An instrument on a beacon that still has an owner is still accepted. It just
    ///         cannot claim the stronger property. Safety comes from the Pin, not from this.
    function test_validate_acceptsAnUnfrozenBeacon() public {
        vm.mockCall(BEACON, abi.encodeWithSignature("owner()"), abi.encode(address(0xA11CE)));
        (,, bool frozen) = harness.validate(_valid(), FACTORY);
        assertFalse(frozen, "recorded, not enforced");
    }

    function test_hash_dependsOnEveryTerm() public view {
        Instrument memory a = _valid();
        bytes32 h = Instruments.hash(a);
        a.denomConst = 512;
        assertTrue(Instruments.hash(a) != h, "the denominator is part of the identity");
        a = _valid();
        a.observeAt += 1;
        assertTrue(Instruments.hash(a) != h, "the schedule is part of the identity");
    }

    // ------------------------------------------------------------------ the beacon derivation

    function test_beaconFromCode_rejectsAnAddressWithNoCode() public {
        vm.expectRevert(abi.encodeWithSelector(Instruments.NotABeaconProxy.selector, address(0x1234)));
        harness.beaconFromCode(address(0x1234));
    }

    /// @notice And a contract that has code but is not a beacon proxy: byte 23 is not PUSH32.
    function test_beaconFromCode_rejectsAContractThatIsNotAProxy() public {
        vm.expectRevert(abi.encodeWithSelector(Instruments.NotABeaconProxy.selector, address(harness)));
        harness.beaconFromCode(address(harness));
    }

    /// @notice A lookalike with a plausible address at the right offset but no PUSH32 is refused,
    ///         and `isCPU` refuses it independently.
    function test_validate_rejectsAProcessorTheFactoryDoesNotKnow() public {
        Instrument memory ins = _valid();
        ins.processor = address(0xDEAD);
        vm.expectRevert(abi.encodeWithSelector(Instruments.NotATapeOutProcessor.selector, address(0xDEAD)));
        harness.validate(ins, FACTORY);
    }

    // ------------------------------------------------------------------ every other rule

    function test_rule_observationWidthMustFillTheCircuit() public {
        Instrument memory ins = _valid();
        ins.sources[0].bits = 17; // circuit #16 has 18 inputs
        ins.sources[0].cap = (1 << 17) - 1;
        vm.expectRevert(abi.encodeWithSelector(Instruments.ObservationWidthMismatch.selector, 17, 18));
        harness.validate(ins, FACTORY);
    }

    function test_rule_sourceCountIsBounded() public {
        Instrument memory ins = _valid();
        ins.sources = new Source[](0);
        vm.expectRevert(abi.encodeWithSelector(Instruments.BadSourceCount.selector, 0));
        harness.validate(ins, FACTORY);
    }

    function test_rule_capMustFitTheDeclaredBits() public {
        Instrument memory ins = _valid();
        ins.sources[0].cap = 1 << 18; // one above 18 bits
        vm.expectRevert(abi.encodeWithSelector(Instruments.BadSource.selector, 0));
        harness.validate(ins, FACTORY);
    }

    /// @notice A positive exponent would make the scaling a multiplication and so an overflow
    ///         risk. Only divisions are allowed.
    function test_rule_exponentMustNotBePositive() public {
        Instrument memory ins = _valid();
        ins.sources[0].expo = 1;
        vm.expectRevert(abi.encodeWithSelector(Instruments.BadSource.selector, 0));
        harness.validate(ins, FACTORY);
    }

    function test_rule_aggregatorSourceNeedsALiveFeed() public {
        Instrument memory ins = _valid();
        ins.sources[0].feed = address(0xBEEF); // no code
        vm.expectRevert(abi.encodeWithSelector(Instruments.BadSource.selector, 0));
        harness.validate(ins, FACTORY);
    }

    function test_rule_dataStreamsSourceNeedsAFeedId() public {
        Instrument memory ins = _valid();
        ins.sources[0].kind = SourceKind.DataStreamsV3;
        ins.sources[0].feedId = bytes32(0);
        vm.expectRevert(abi.encodeWithSelector(Instruments.BadSource.selector, 0));
        harness.validate(ins, FACTORY);
    }

    /// @notice Temporary, and removed by build-order step 11. `Observation` cannot verify a Data
    ///         Streams report yet, so a series declaring one could never settle normally and
    ///         would always take its fallback. Refusing registration beats accepting a trap.
    function test_rule_dataStreamsIsRefusedUntilItIsImplemented() public {
        Instrument memory ins = _valid();
        ins.sources[0].kind = SourceKind.DataStreamsV3;
        ins.sources[0].feedId = keccak256("NVDA/USD");
        ins.sources[0].feed = address(0);
        vm.expectRevert(abi.encodeWithSelector(Instruments.DataStreamsNotYetSupported.selector, 0));
        harness.validate(ins, FACTORY);
    }

    function test_rule_constantDenominatorMustFitTheOutputWidth() public {
        Instrument memory ins = _valid();
        ins.denomConst = 512; // circuit #16 has 9 output bits, so 511 is the maximum
        vm.expectRevert(Instruments.BadDenominator.selector);
        harness.validate(ins, FACTORY);
    }

    function test_rule_constantDenominatorMustNotBeZero() public {
        Instrument memory ins = _valid();
        ins.denomConst = 0;
        vm.expectRevert(Instruments.BadDenominator.selector);
        harness.validate(ins, FACTORY);
    }

    function test_rule_sourceDenominatorMustExist() public {
        Instrument memory ins = _valid();
        ins.denomKind = DenomKind.Source;
        ins.denomSource = 1; // there is only source 0
        vm.expectRevert(Instruments.BadDenominator.selector);
        harness.validate(ins, FACTORY);
    }

    function test_rule_observeAtMustBeInTheFuture() public {
        Instrument memory ins = _valid();
        ins.observeAt = uint64(block.timestamp);
        vm.expectRevert(abi.encodeWithSelector(Instruments.ObserveAtInThePast.selector, ins.observeAt));
        harness.validate(ins, FACTORY);
    }

    function test_rule_windowIsBounded() public {
        Instrument memory ins = _valid();
        ins.window = 59;
        vm.expectRevert(abi.encodeWithSelector(Instruments.BadWindow.selector, 59));
        harness.validate(ins, FACTORY);

        ins = _valid();
        ins.window = 1 days + 1;
        ins.fallbackDelay = 1 days + 1 + 2 hours;
        vm.expectRevert(abi.encodeWithSelector(Instruments.BadWindow.selector, uint32(1 days + 1)));
        harness.validate(ins, FACTORY);
    }

    /// @notice The fallback must open strictly after the window closes, or a settler racing the
    ///         fallback could lose a valid report to it.
    function test_rule_fallbackMustNotOpenInsideTheWindow() public {
        Instrument memory ins = _valid();
        ins.fallbackDelay = ins.window + 59 minutes;
        vm.expectRevert(abi.encodeWithSelector(Instruments.BadFallbackDelay.selector, ins.fallbackDelay));
        harness.validate(ins, FACTORY);
    }

    function test_rule_fallbackWeightIsInsideTheEnvelope() public {
        Instrument memory ins = _valid();
        ins.fallbackW = PayoffCircuit.ONE + 1;
        vm.expectRevert(abi.encodeWithSelector(Instruments.BadFallback.selector, ins.fallbackW));
        harness.validate(ins, FACTORY);
    }

    function test_rule_authorFeeIsCapped() public {
        Instrument memory ins = _valid();
        ins.authorFeeBps = 51;
        vm.expectRevert(abi.encodeWithSelector(Instruments.FeeTooHigh.selector, 51));
        harness.validate(ins, FACTORY);
    }

    function test_rule_outputWidthIsBounded() public {
        Instrument memory ins = _valid();
        // Make the live circuit claim a 65-bit output.
        vm.mockCall(
            PROCESSOR,
            abi.encodeCall(ITapeOutProcessor.circuitInfo, (COMB)),
            abi.encode(uint256(18), uint256(65), uint256(0), uint256(590))
        );
        vm.expectRevert(abi.encodeWithSelector(Instruments.BadOutputWidth.selector, 65));
        harness.validate(ins, FACTORY);
    }

    function test_rule_stateIsBounded() public {
        Instrument memory ins = _valid();
        vm.mockCall(
            PROCESSOR,
            abi.encodeCall(ITapeOutProcessor.circuitInfo, (COMB)),
            abi.encode(uint256(18), uint256(9), uint256(2049), uint256(590))
        );
        vm.expectRevert(abi.encodeWithSelector(Instruments.StateTooLarge.selector, 2049));
        harness.validate(ins, FACTORY);
    }

    /// @notice A circuit that cannot be read must fail with no money in it, not at settlement
    ///         with money already in it.
    function test_rule_combinationalCircuitMustEvaluate() public {
        Instrument memory ins = _valid();
        vm.mockCallRevert(PROCESSOR, abi.encodeCall(ITapeOutProcessor.eval, (COMB, hex"000000")), "boom");
        vm.expectRevert(
            abi.encodeWithSelector(Instruments.CircuitDoesNotEvaluate.selector, PayoffCircuit.Fault.CallFailed)
        );
        harness.validate(ins, FACTORY);
    }

    /// @notice A latched circuit is not trial-evaluated, because eval() refuses it by design.
    function test_latchedCircuitIsAcceptedWithoutATrialEval() public view {
        Instrument memory ins = _valid();
        ins.circuitId = SEQ;
        ins.sources[0].bits = 2;
        ins.sources[0].cap = 3;
        ins.denomConst = 1; // 1 output bit
        (Pin memory pin,,) = harness.validate(ins, FACTORY);
        assertEq(pin.nLatch, 2, "state is pinned");
    }
}
