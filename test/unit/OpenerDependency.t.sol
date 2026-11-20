// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {ITapeOutFactory} from "../../src/Instrument.sol";
import {PayoffCircuit} from "../../src/PayoffCircuit.sol";
import {StampDeploy} from "../../src/StampDeploy.sol";
import {IContainerOpener, StampFactory} from "../../src/StampFactory.sol";
import {StampSeries} from "../../src/StampSeries.sol";
import {DenomKind, Instrument, Source, SourceKind} from "../../src/Types.sol";
import {MockBeacon, MockFeed, MockInterpreter, MockTapeOutFactory, MockToken, ProxyCode} from "./Mocks.sol";

/// @notice An opener that will not answer, which is what a third-party dependency looks like on a
///         bad day. `accountOf` is `view` on the interface, so the ways it can fail are: revert,
///         return nothing, or return a dirty word.
contract SulkingOpener {
    uint8 public mode; // 0 revert, 1 empty return, 2 dirty address word

    function set(uint8 m) external {
        mode = m;
    }

    fallback(bytes calldata) external returns (bytes memory) {
        if (mode == 0) revert("no");
        if (mode == 1) return "";
        return abi.encodePacked(bytes32(type(uint256).max)); // every high bit set
    }
}

/// @notice `container` is decorative, so a dependency that cannot supply it must not be able to
///         stop the protocol.
///
/// `StampFactory._prepare` calls `opener.accountOf(...)` to derive a circuit's DeWEB container
/// address. That address is stored on the series and read back by the lens, and **nothing in the
/// protocol does anything with it**: no settlement path, no claim path and no accounting touches
/// it. But `opener` is `immutable`, so if TapeOut's opener ever reverts, **no new series can be
/// created on this factory again** -- for a field that is metadata.
///
/// `StampSeries` already takes the opposite approach twice, for exactly this reason: the author's
/// address (`_authorOrZero`) and the author's fee (`_tryPay`) are both fetched with a raw call and
/// a strict decode, so a hostile or broken counterparty degrades the feature instead of blocking
/// the vault. This file holds the factory to the same standard.
contract OpenerDependencyTest is Test {
    uint256 constant ONE = PayoffCircuit.ONE;
    uint64 constant OBSERVE_AT = 1_800_000_000;
    address constant PROCESSOR = address(0xC0FFEE);

    StampFactory factory;
    SulkingOpener opener;
    MockFeed feed;
    MockToken collateral;

    function setUp() public {
        vm.warp(OBSERVE_AT - 1 days);
        feed = new MockFeed();
        collateral = new MockToken("Collateral", "COLL", 18);
        MockInterpreter interp = new MockInterpreter(4000, address(this), 24, 24, 0);
        MockBeacon beacon = new MockBeacon(address(interp));
        MockTapeOutFactory tapeOut = new MockTapeOutFactory();
        tapeOut.setCPU(PROCESSOR, true);
        vm.etch(PROCESSOR, ProxyCode.forBeacon(address(beacon)));
        vm.mockCall(PROCESSOR, abi.encodeWithSignature("circuitInfo(uint256)"), abi.encode(24, 24, 0, 171));
        vm.mockCall(PROCESSOR, abi.encodeWithSignature("netlist(uint256)"), abi.encode(hex"00"));
        vm.mockCall(PROCESSOR, abi.encodeWithSignature("ownerOf(uint256)"), abi.encode(address(this)));

        opener = new SulkingOpener();
        (factory,) = StampDeploy.deployStamp(ITapeOutFactory(address(tapeOut)), IContainerOpener(address(opener)));
        feed.setRound(1, 1_000e8, OBSERVE_AT);
    }

    function _instrument() internal view returns (Instrument memory ins) {
        Source[] memory src = new Source[](1);
        src[0] = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: address(feed),
            bits: 24,
            expo: -2,
            cap: uint24((1 << 24) - 1),
            offset: 0
        });
        ins = Instrument({
            processor: PROCESSOR,
            circuitId: 1,
            sources: src,
            denomKind: DenomKind.Constant,
            denomConst: uint24((1 << 24) - 1),
            observeAt: OBSERVE_AT,
            denomSource: 0,
            window: 600,
            fallbackDelay: 600 + 2 hours,
            fallbackW: ONE,
            authorFeeBps: 0
        });
    }

    /// @notice A reverting opener must not stop a series being created.
    function test_aRevertingOpenerDoesNotBlockCreation() public {
        opener.set(0);
        StampSeries s = factory.create(IERC20(address(collateral)), _instrument());
        assertEq(s.container(), address(0), "no container, and that is all");
    }

    /// @notice Nor one that returns nothing at all.
    function test_anEmptyReturnDoesNotBlockCreation() public {
        opener.set(1);
        StampSeries s = factory.create(IERC20(address(collateral)), _instrument());
        assertEq(s.container(), address(0));
    }

    /// @notice Nor one that returns a dirty address word, which `abi.decode` would revert on.
    function test_aDirtyAddressWordDoesNotBlockCreation() public {
        opener.set(2);
        StampSeries s = factory.create(IERC20(address(collateral)), _instrument());
        assertEq(s.container(), address(0));
    }

    /// @notice And when the opener works, the container is still recorded.
    function test_aWorkingOpenerIsStillUsed() public {
        address good = address(new GoodOpener());
        vm.etch(address(opener), good.code);
        StampSeries s = factory.create(IERC20(address(collateral)), _instrument());
        assertEq(s.container(), GoodOpener(address(opener)).accountOf(PROCESSOR, 1), "the real answer");
        assertTrue(s.container() != address(0));
    }
}

contract GoodOpener {
    function accountOf(address circuits, uint256 tokenId) external pure returns (address) {
        return address(uint160(uint256(keccak256(abi.encode(circuits, tokenId)))));
    }
}
