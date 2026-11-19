// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";

import {ITapeOutProcessor, IBeacon} from "../../src/ITapeOut.sol";
import {CircuitPin, Pin} from "../../src/CircuitPin.sol";

/// @notice A processor and beacon that answer correctly by default, and can be told to answer
///         wrongly one field at a time. `take` is the registration path, so every one of its
///         refusals is a case where an author must find out before money exists.
contract StubProcessor {
    bytes public nl = hex"0000000000000001";
    uint256 public a = 8;
    uint256 public b = 8;
    uint256 public c = 0;
    uint256 public d = 1;

    function setNetlist(bytes memory n) external {
        nl = n;
    }

    function setInfo(uint256 a_, uint256 b_, uint256 c_, uint256 d_) external {
        (a, b, c, d) = (a_, b_, c_, d_);
    }

    function netlist(uint256) external view returns (bytes memory) {
        return nl;
    }

    function circuitInfo(uint256) external view returns (uint256, uint256, uint256, uint256) {
        return (a, b, c, d);
    }
}

contract StubBeacon {
    address public impl;

    function setImpl(address i) external {
        impl = i;
    }

    function implementation() external view returns (address) {
        return impl;
    }
}

contract PinHarness {
    function take(address p, address b, uint256 id) external view returns (Pin memory) {
        return CircuitPin.take(ITapeOutProcessor(p), IBeacon(b), id);
    }

    function intact(Pin memory pin, address p, address b, uint256 id) external view returns (bool) {
        return CircuitPin.intact(pin, ITapeOutProcessor(p), IBeacon(b), id);
    }
}

contract PinTest is Test {
    StubProcessor proc;
    StubBeacon beacon;
    PinHarness h;
    address impl;

    function setUp() public {
        proc = new StubProcessor();
        beacon = new StubBeacon();
        h = new PinHarness();
        impl = address(new StubBeacon()); // any address with code
        beacon.setImpl(impl);
    }

    // ---------------------------------------------------------------- take

    function test_take_recordsEveryField() public view {
        Pin memory p = h.take(address(proc), address(beacon), 1);
        assertEq(p.implementation, impl);
        assertEq(p.netlistHash, keccak256(proc.nl()));
        assertEq(p.processorHash, address(proc).codehash);
        assertEq(p.beaconHash, address(beacon).codehash);
        assertEq(p.implHash, impl.codehash);
        assertEq(p.nIn, 8);
        assertEq(p.nOut, 8);
        assertEq(p.nLatch, 0);
        assertEq(p.nGates, 1);
    }

    function test_take_refusesAProcessorWithNoCode() public {
        vm.expectRevert(abi.encodeWithSelector(CircuitPin.NotAContract.selector, address(0xDEAD)));
        h.take(address(0xDEAD), address(beacon), 1);
    }

    function test_take_refusesABeaconWithNoCode() public {
        vm.expectRevert(abi.encodeWithSelector(CircuitPin.NotAContract.selector, address(0xDEAD)));
        h.take(address(proc), address(0xDEAD), 1);
    }

    function test_take_refusesAZeroImplementation() public {
        beacon.setImpl(address(0));
        vm.expectRevert(CircuitPin.NoImplementation.selector);
        h.take(address(proc), address(beacon), 1);
    }

    /// @notice An implementation address with no code is the empty-returndata trap in advance:
    ///         a beacon pointing at nothing makes every later call succeed and return nothing.
    function test_take_refusesAnImplementationWithNoCode() public {
        beacon.setImpl(address(0xC0DE1E55));
        vm.expectRevert(CircuitPin.NoImplementation.selector);
        h.take(address(proc), address(beacon), 1);
    }

    function test_take_refusesAnEmptyNetlist() public {
        proc.setNetlist("");
        vm.expectRevert(CircuitPin.EmptyNetlist.selector);
        h.take(address(proc), address(beacon), 1);
    }

    /// @notice Each of the four pinout fields is bound-checked, because a truncating cast would
    ///         let two different circuits record the same Pin.
    function test_take_refusesAnOversizedPinout() public {
        uint256 big = uint256(type(uint32).max) + 1;
        uint256[4] memory slots;
        for (uint256 f; f < 4; ++f) {
            slots = [uint256(8), 8, 0, 1];
            slots[f] = big;
            proc.setInfo(slots[0], slots[1], slots[2], slots[3]);
            vm.expectRevert(
                abi.encodeWithSelector(CircuitPin.PinoutTooLarge.selector, slots[0], slots[1], slots[2], slots[3])
            );
            h.take(address(proc), address(beacon), 1);
        }
    }

    function test_take_acceptsTheLargestPinoutThatFits() public {
        uint256 max = type(uint32).max;
        proc.setInfo(max, max, max, max);
        Pin memory p = h.take(address(proc), address(beacon), 1);
        assertEq(p.nIn, type(uint32).max, "the boundary is inclusive");
    }

    // ---------------------------------------------------------------- intact

    function test_intact_trueWhenNothingMoved() public view {
        Pin memory p = h.take(address(proc), address(beacon), 1);
        assertTrue(h.intact(p, address(proc), address(beacon), 1));
    }

    /// @notice All five hashes and the whole pinout, one at a time. Each is a different real
    ///         event, which is why the Pin carries five hashes rather than one.
    function test_intact_falseWhenAnyPinnedFieldMoves() public view {
        Pin memory base = h.take(address(proc), address(beacon), 1);

        Pin memory p = base;
        p.processorHash = keccak256("x");
        assertFalse(h.intact(p, address(proc), address(beacon), 1), "processor code");

        p = base;
        p.beaconHash = keccak256("x");
        assertFalse(h.intact(p, address(proc), address(beacon), 1), "beacon code");

        p = base;
        p.implHash = keccak256("x");
        assertFalse(h.intact(p, address(proc), address(beacon), 1), "implementation code");

        p = base;
        p.netlistHash = keccak256("x");
        assertFalse(h.intact(p, address(proc), address(beacon), 1), "netlist bytes");

        p = base;
        p.implementation = address(0xBEEF);
        assertFalse(h.intact(p, address(proc), address(beacon), 1), "beacon re-pointed");
    }

    function test_intact_falseWhenAnyPinoutFieldMoves() public {
        Pin memory base = h.take(address(proc), address(beacon), 1);
        uint32[4] memory bumped;
        for (uint256 f; f < 4; ++f) {
            bumped = [base.nIn, base.nOut, base.nLatch, base.nGates];
            bumped[f] += 1;
            proc.setInfo(bumped[0], bumped[1], bumped[2], bumped[3]);
            assertFalse(h.intact(base, address(proc), address(beacon), 1), "pinout field moved");
        }
    }

    /// @notice The property the fallback path depends on: whatever the processor or beacon does,
    ///         `intact` answers rather than reverting.
    function testFuzz_intact_neverReverts(bytes32 ph, bytes32 bh, bytes32 ih, address im, bytes32 nh) public view {
        Pin memory p = Pin({
            implementation: im,
            netlistHash: nh,
            processorHash: ph,
            beaconHash: bh,
            implHash: ih,
            nIn: 8,
            nOut: 8,
            nLatch: 0,
            nGates: 1
        });
        h.intact(p, address(proc), address(beacon), 1);
    }

    /// @notice And when the processor has no code at all, which is what a selfdestructed or
    ///         never-deployed processor looks like.
    function test_intact_falseWhenTheProcessorIsGone() public view {
        Pin memory p = h.take(address(proc), address(beacon), 1);
        assertFalse(h.intact(p, address(0xDEAD), address(beacon), 1), "no code, no match");
    }
}
