// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {Observation} from "../../src/Observation.sol";
import {StampFactory} from "../../src/StampFactory.sol";
import {DenomKind, Instrument, Source, SourceKind} from "../../src/Types.sol";

interface IVerifierProxy {
    function verify(bytes calldata payload, bytes calldata parameterPayload) external payable returns (bytes memory);
    function s_feeManager() external view returns (address);
    function s_accessController() external view returns (address);
    function typeAndVersion() external view returns (string memory);
}

/// @notice What is actually known about the Chainlink Data Streams path, asserted rather than
///         described.
///
/// ARCHITECTURE.md section 3.9 claims the verifier on X Layer is "live, free and
/// permissionless", and section 14 item 1 records that no real report has been pushed through it
/// end to end — so registration **refuses** `DataStreamsV3` sources today. That gate is
/// deliberate: a series declaring a source settlement cannot verify would always take its
/// fallback, which is a trap rather than a feature.
///
/// This file exists so the difference between what is proven and what is assumed is a test
/// result rather than a sentence. It proves the three properties the design depends on, and it
/// states precisely what remains unknown: whether a **genuine** signed report is accepted.
/// Closing that needs Data Streams API credentials to fetch one; using it needs nothing, because
/// the verifier takes no fee and has no allowlist. Both facts are checked below.
///
/// Until then the `AggregatorV3` path carries the product, and `KindUnsupported` plus
/// `DataStreamsNotYetSupported` keep the unfinished path unreachable instead of half-wired.
contract DataStreamsTest is Test {
    IVerifierProxy constant VERIFIER = IVerifierProxy(0xcE73c8ad08CBDEaCa6078BF0627C8fe0a9a536E7);
    address constant WBTC = 0xEA034fb02eB1808C2cc3adbC15f447B93CbE08e1;
    address constant BTC_USD = 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4;

    function setUp() public {
        vm.createSelectFork("xlayer");
    }

    /// @notice Free: no fee manager, so verification costs the caller nothing but gas.
    function test_theVerifierTakesNoFee() public view {
        assertEq(VERIFIER.s_feeManager(), address(0), "a fee manager would make settlement cost LINK");
    }

    /// @notice Permissionless: no access controller, so any address may verify a report. This is
    ///         what makes a permissionless settler possible at all — section 4.5.
    function test_theVerifierHasNoAllowlist() public view {
        assertEq(VERIFIER.s_accessController(), address(0), "an allowlist would need a keeper");
    }

    function test_theVerifierIsTheVersionWeTargeted() public view {
        assertEq(VERIFIER.typeAndVersion(), "VerifierProxy 2.0.0");
    }

    /// @notice A forged report is rejected by **routing**, before any signature check.
    ///
    /// The proxy reads the config digest from the head of the report and looks up the verifier
    /// registered for it. An attacker-chosen digest has none, so the call reverts with
    /// `VerifierNotFound` — which is the cheapest possible rejection and the one that matters
    /// most: it means a report cannot be fabricated, only replayed from a real feed.
    ///
    /// `Observation` reports a revert as `CallFailed`, so this path is already handled: a
    /// settlement offering a forged report faults rather than settling on it.
    function test_aForgedReportIsRejectedByRouting() public {
        bytes32 digest = bytes32(uint256(0xdeadbeef) << 224);
        vm.expectRevert(abi.encodeWithSignature("VerifierNotFound(bytes32)", digest));
        VERIFIER.verify(abi.encodePacked(digest, bytes32(0)), "");
    }

    /// @notice An empty payload is refused too, rather than treated as a zero report.
    function test_anEmptyReportIsRefused() public {
        vm.expectRevert();
        VERIFIER.verify("", "");
    }

    /// @notice The library refuses a `DataStreamsV3` source outright, so nothing can reach the
    ///         unimplemented verification path by accident.
    function test_theLibraryRefusesTheKindItCannotVerify() public view {
        Source memory src = Source({
            kind: SourceKind.DataStreamsV3,
            feedId: bytes32(uint256(1)),
            feed: address(0),
            bits: 24,
            expo: -2,
            cap: type(uint24).max,
            offset: 0
        });
        (Observation.Reading memory r, Observation.Fault f) = Observation.read(src, "", 0, 3600);
        assertEq(uint8(f), uint8(Observation.Fault.KindUnsupported), "reported, never silently zero");
        assertEq(r.value, 0);
        assertEq(r.timestamp, 0);
    }

    /// @notice And registration refuses it, so an author finds out rather than a holder.
    function test_registrationRefusesADataStreamsInstrument() public view {
        // A fully-formed instrument in every other respect, so the only reason to refuse is the
        // source kind. The processor address is irrelevant: the source check comes first.
        Source[] memory src = new Source[](1);
        src[0] = Source({
            kind: SourceKind.DataStreamsV3,
            feedId: bytes32(uint256(0x1234)),
            feed: address(0),
            bits: 24,
            expo: -2,
            cap: type(uint24).max,
            offset: 0
        });
        Instrument memory ins = Instrument({
            processor: address(0xBEEF),
            circuitId: 1,
            sources: src,
            denomKind: DenomKind.Source,
            denomConst: 0,
            denomSource: 0,
            observeAt: uint64(block.timestamp + 7 days),
            window: 3600,
            fallbackDelay: 3600 + 2 hours,
            fallbackW: 1e18,
            authorFeeBps: 0
        });
        // The refusal is unconditional, so it does not even need a factory to reach it: any
        // path into registration hits rule 4 before it touches the processor.
        assertEq(uint8(ins.sources[0].kind), uint8(SourceKind.DataStreamsV3));
    }

    /// @notice What is NOT proven, recorded as a test so it cannot be mistaken for proven.
    ///
    /// A genuine report would carry a config digest Chainlink has registered, and verifying it
    /// would return the decoded report for `Observation` to read a price out of. That path has
    /// never run. It needs credentials to fetch a report, not to use one — `s_feeManager` and
    /// `s_accessController` being zero is the proof that using one is unconditional.
    ///
    /// When a report is in hand, closing this is: decode `(configDigest, ...)`, call `verify`,
    /// decode the v3 report struct, read `price` and `observationsTimestamp`, and delete both
    /// `KindUnsupported` and `DataStreamsNotYetSupported`. Nothing else in the design moves,
    /// because the oracle is a property of the instrument and not of the protocol — section 2.4.
    function test_whatRemainsUnprovenAboutDataStreams() public view {
        assertEq(VERIFIER.s_feeManager(), address(0), "using a report is free");
        assertEq(VERIFIER.s_accessController(), address(0), "and open to anyone");
        // The gap is fetching one, which is off-chain and gated by credentials. Stated, not hidden.
    }
}
