// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {ITapeOutProcessor} from "../../src/ITapeOut.sol";

interface IOwnableBeacon {
    function owner() external view returns (address);
    function implementation() external view returns (address);
    function upgradeTo(address newImplementation) external;
}

// These three interfaces mirror third-party ABIs verbatim, so their names are not ours to change.
// forge-lint: disable-start(mixed-case-function)
interface IFactory {
    function cpuCount() external view returns (uint256);
    function cpuAt(uint256 i) external view returns (address);
    function isCPU(address) external view returns (bool);
    function isSealed() external view returns (bool);
}

interface IVerifierProxy {
    function typeAndVersion() external view returns (string memory);
    function s_feeManager() external view returns (address);
    function s_accessController() external view returns (address);
}

// forge-lint: disable-end(mixed-case-function)

/// @notice The claims ARCHITECTURE.md §3.2, §3.3, §3.6, §3.7, §3.9 and §3.11 rest on, enforced
///         against real X Layer mainnet state so that they cannot rot quietly.
///
/// @dev    Every one of these was found by reading the chain rather than documentation, and three
///         of them contradict TapeOut's own published specifications. If one of these tests ever
///         fails, the architecture's central argument has changed and the document is wrong.
contract ImmutabilityForkTest is Test {
    /// @dev The block ARCHITECTURE.md pins every §3 measurement to.
    uint256 constant FORK_BLOCK = 76_251_727;

    IFactory constant FACTORY = IFactory(0x1f09DAeFA827f02CBb40967cc91b259763760761);
    ITapeOutProcessor constant PROCESSOR = ITapeOutProcessor(0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF);

    IOwnableBeacon constant CIRCUIT_BEACON = IOwnableBeacon(0xf70d1ed4f62CF3780157B0b421b7E2F45bD0991C);
    IOwnableBeacon constant TRANSISTOR_BEACON = IOwnableBeacon(0x1059Ad62cAbB6a6925bb65aA617300556c60A51B);
    address constant INTERPRETER = 0x977f217887E085D298Cb3819cDAD5A0ee35F29B2;

    IVerifierProxy constant VERIFIER = IVerifierProxy(0xcE73c8ad08CBDEaCa6078BF0627C8fe0a9a536E7);

    /// @dev ERC-1967 beacon slot, kept only for standards compliance: the proxy runtime never
    ///      reads it. The authoritative pointer is the PUSH32 immediate at code byte 24.
    bytes32 constant BEACON_SLOT = 0xa3f0ad74e5423aebfd80d3ef4346578335a9a72aeaee59ff6cb3582b35133d50;

    /// @dev keccak256 of a processor proxy's executable prefix: its 295 bytes minus the 53-byte
    ///      CBOR metadata trailer. Identical across all 430 processors, while the full code hash
    ///      is not -- which is the whole lesson of §3.8.
    bytes32 constant PROXY_PREFIX_HASH = 0xf5c0b3bfe077f68ecc401f4a93a1ad3dcb509597dd58981e2a0c662f0f29dc6c;

    uint256 constant SEQ = 14; // 17 NAND + 2 LATCH, so eval() must refuse it
    uint256 constant COMB = 16; // 590 NAND, nIn = 18, so a correct observation is 3 bytes

    function setUp() public {
        vm.createSelectFork("xlayer", FORK_BLOCK);
    }

    // ---------------------------------------------------------------- §3.2 the interpreter

    /// @notice The claim the whole design rests on: nobody can replace the interpreter.
    function test_beacon_ownershipIsRenounced() public view {
        assertEq(CIRCUIT_BEACON.owner(), address(0), "circuit beacon still has an owner");
        assertEq(TRANSISTOR_BEACON.owner(), address(0), "transistor beacon still has an owner");
        assertEq(CIRCUIT_BEACON.implementation(), INTERPRETER, "interpreter moved");
    }

    /// @notice `upgradeTo` is onlyOwner and the owner is address(0), so it is unreachable for
    ///         every possible caller -- including the addresses that used to be able to.
    function testFuzz_beacon_upgradeToIsUnreachable(address caller) public {
        vm.assume(caller != address(0));
        vm.prank(caller);
        vm.expectRevert(abi.encodeWithSignature("OwnableUnauthorizedAccount(address)", caller));
        CIRCUIT_BEACON.upgradeTo(address(this));
    }

    /// @notice The two beacons are byte-identical code, so auditing one audits both.
    function test_bothBeacons_areByteIdentical() public view {
        assertEq(address(CIRCUIT_BEACON).codehash, address(TRANSISTOR_BEACON).codehash, "beacons differ");
        assertEq(address(CIRCUIT_BEACON).code.length, 619, "beacon size");
    }

    /// @notice The interpreter is not itself a proxy: all three standard slots are empty.
    function test_interpreter_isNotAProxy() public view {
        assertEq(vm.load(INTERPRETER, BEACON_SLOT), bytes32(0), "beacon slot");
        assertEq(
            vm.load(INTERPRETER, 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc),
            bytes32(0),
            "erc1967 implementation slot"
        );
        assertEq(INTERPRETER.code.length, 12_562, "interpreter size");
    }

    // ---------------------------------------------------------------- §3.3 the proxy shape

    /// @notice The beacon a processor consults is a PUSH32 immediate in its runtime code, not
    ///         storage, so it can never be re-pointed. This reads it the way a contract must.
    function test_beaconFromCode_matchesTheBeaconSlot() public view {
        address fromCode = _beaconFromCode(address(PROCESSOR));
        address fromSlot = address(uint160(uint256(vm.load(address(PROCESSOR), BEACON_SLOT))));
        assertEq(fromCode, address(CIRCUIT_BEACON), "code immutable");
        assertEq(fromCode, fromSlot, "code immutable disagrees with the ERC-1967 slot");
    }

    /// @notice The executable prefix is identical across processors even when the full code hash
    ///         is not, which is why Stamp hashes the prefix and never allowlists a code hash.
    function test_proxyPrefixHash_isTheStableIdentity() public view {
        assertEq(_prefixHash(address(PROCESSOR)), PROXY_PREFIX_HASH, "prefix hash");
        // A processor from the other code-hash group (created after the 22 Oct factory recompile).
        address later = FACTORY.cpuAt(FACTORY.cpuCount() - 1);
        assertEq(_prefixHash(later), PROXY_PREFIX_HASH, "a later processor has a different prefix");
        assertTrue(
            address(PROCESSOR).codehash != later.codehash,
            "the two groups were expected to differ in their metadata trailer"
        );
        assertTrue(FACTORY.isCPU(later), "isCPU disagrees");
        assertEq(_beaconFromCode(later), address(CIRCUIT_BEACON), "a later processor uses a new beacon");
    }

    /// @notice Recorded so that a change in TapeOut's posture shows up as a failing test.
    function test_factory_isStillUnsealed() public view {
        assertFalse(FACTORY.isSealed(), "the factory has been sealed; section 3.2 caveat can be removed");
    }

    // ---------------------------------------------------------------- §3.6 / §3.7 the traps

    /// @notice The chain reads inputs leniently: a short observation is silently zero-filled and
    ///         a long one is silently truncated. This is why invariant I-6 exists.
    function test_leniency_shortObservationIsSilentlyAccepted() public view {
        bytes memory correct = PROCESSOR.eval(COMB, hex"000000"); // nIn = 18 -> 3 bytes
        assertEq(PROCESSOR.eval(COMB, hex""), correct, "empty input was rejected");
        assertEq(PROCESSOR.eval(COMB, hex"00"), correct, "1-byte input was rejected");
        assertEq(PROCESSOR.eval(COMB, hex"0000000000"), correct, "5-byte input was rejected");
    }

    /// @notice A latched circuit must be driven with step(), and eval() says so in a string.
    function test_eval_revertsOnALatchedCircuit() public {
        vm.expectRevert("has latch: use step");
        PROCESSOR.eval(SEQ, hex"00");
    }

    function test_circuitInfo_revertsForAnUnknownId() public {
        vm.expectRevert("no circuit");
        PROCESSOR.circuitInfo(999);
    }

    /// @notice circuitInfo's fourth field is the FLAT gate count through the REF closure, not a
    ///         record count. Circuit #12 is 11 REF records and 47 gates; see §16.1.
    function test_circuitInfo_fourthFieldIsTheFlatGateCount() public view {
        (,,, uint256 gates12) = PROCESSOR.circuitInfo(12);
        assertEq(gates12, 47, "#12 is 11 REF records resolving to 47 flat gates");
        (,,, uint256 gates16) = PROCESSOR.circuitInfo(16);
        assertEq(gates16, 590, "#16 is 590 inline NAND");
    }

    // ---------------------------------------------------------------- §3.9 / §3.11 the rest

    /// @notice Report verification on X Layer costs nothing and is open to everyone, which is
    ///         what makes permissionless settlement possible.
    function test_verifier_isFreeAndOpen() public view {
        assertEq(VERIFIER.typeAndVersion(), "VerifierProxy 2.0.0");
        assertEq(VERIFIER.s_feeManager(), address(0), "a fee manager appeared; settlement now costs");
        assertEq(VERIFIER.s_accessController(), address(0), "an access controller appeared");
    }

    function test_tapeoutFee_isUnchanged() public view {
        (bool ok, bytes memory ret) = address(PROCESSOR).staticcall(abi.encodeWithSignature("TAPEOUT_FEE()"));
        assertTrue(ok && ret.length == 32, "TAPEOUT_FEE is gone");
        assertEq(abi.decode(ret, (uint256)), 1.3e15, "0.0013 OKB");
    }

    // ---------------------------------------------------------------- helpers

    /// @dev The PUSH32 immediate starts at byte 24; the address is its low 20 bytes.
    function _beaconFromCode(address proxy) internal view returns (address) {
        require(proxy.code.length == 295, "not a TapeOut processor proxy");
        bytes memory word = new bytes(32);
        assembly {
            extcodecopy(proxy, add(word, 32), 24, 32)
        }
        // `word` is exactly 32 bytes, and the low-160 cast is guarded by the require below it.
        // forge-lint: disable-start(unsafe-typecast)
        uint256 v = uint256(bytes32(word));
        require(v >> 160 == 0, "high bytes of the immediate are not zero");
        return address(uint160(v));
        // forge-lint: disable-end(unsafe-typecast)
    }

    /// @dev The CBOR metadata trailer is `len` bytes plus the 2 bytes that hold `len`.
    function _prefixHash(address proxy) internal view returns (bytes32) {
        bytes memory code = proxy.code;
        uint256 trailer = (uint256(uint8(code[code.length - 2])) << 8) | uint256(uint8(code[code.length - 1]));
        uint256 n = code.length - trailer - 2;
        bytes memory prefix = new bytes(n);
        for (uint256 i = 0; i < n; ++i) {
            prefix[i] = code[i];
        }
        return keccak256(prefix);
    }
}
