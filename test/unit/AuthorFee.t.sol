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
import {MockBeacon, MockFeed, MockInterpreter, MockOpener, MockTapeOutFactory, MockToken, ProxyCode} from "./Mocks.sol";

/// @dev A circuit owner that refuses the fee. Buying the circuit NFT and pointing it here is
///      something any third party can do once the NFT trades on TapeOut's own market.
contract RejectingAuthor {
    fallback() external payable {
        revert("no thanks");
    }
}

/// @dev A token that refuses transfers to one address, the way USDC's blocklist does.
contract BlocklistToken is MockToken {
    address public frozenAddr;

    constructor() MockToken("Blocklist", "BLK", 18) {}

    function block_(address a) external {
        frozenAddr = a;
    }

    function transfer(address to, uint256 v) public override returns (bool) {
        require(to != frozenAddr, "blocked");
        return super.transfer(to, v);
    }
}

/// @notice The author fee as an attack surface.
///
/// `authorFeeBps` pays the **current holder of the circuit NFT**, read at deposit time, and that
/// NFT trades on TapeOut's own market. So the fee recipient is an address a third party can
/// choose. What happens when they choose a bad one is a property of this protocol, not of theirs.
contract AuthorFeeTest is Test {
    uint256 constant ONE = PayoffCircuit.ONE;
    uint64 constant OBSERVE_AT = 1_800_000_000;
    address constant PROCESSOR = address(0xC1C1);

    StampFactory factory;
    MockFeed feed;
    MockToken collateral;
    BlocklistToken blockToken;
    address maker = makeAddr("maker");
    address author = makeAddr("author");

    function setUp() public {
        vm.warp(OBSERVE_AT - 1 days);
        feed = new MockFeed();
        feed.setRound(1, 1_000e8, OBSERVE_AT);
        collateral = new MockToken("Collateral", "COLL", 18);
        blockToken = new BlocklistToken();

        MockInterpreter interp = new MockInterpreter(4000, author, 24, 24, 0);
        MockBeacon beacon = new MockBeacon(address(interp));
        MockTapeOutFactory tapeOut = new MockTapeOutFactory();
        tapeOut.setCPU(PROCESSOR, true);
        vm.etch(PROCESSOR, ProxyCode.forBeacon(address(beacon)));
        vm.mockCall(PROCESSOR, abi.encodeWithSignature("circuitInfo(uint256)"), abi.encode(24, 24, 0, 171));
        vm.mockCall(PROCESSOR, abi.encodeWithSignature("netlist(uint256)"), abi.encode(hex"00"));
        (factory,) =
            StampDeploy.deployStamp(ITapeOutFactory(address(tapeOut)), IContainerOpener(address(new MockOpener())));
    }

    function _ins(uint16 feeBps) internal view returns (Instrument memory ins) {
        Source[] memory src = new Source[](1);
        src[0] = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: address(feed),
            bits: 24,
            expo: -2,
            cap: (1 << 24) - 1,
            offset: 0
        });
        ins = Instrument({
            processor: PROCESSOR,
            circuitId: 1,
            sources: src,
            denomKind: DenomKind.Source,
            denomConst: 0,
            denomSource: 0,
            observeAt: OBSERVE_AT,
            window: 3600,
            fallbackDelay: 3600 + 2 hours,
            fallbackW: ONE,
            authorFeeBps: feeBps
        });
    }

    function _series(MockToken coll, uint16 feeBps) internal returns (StampSeries s) {
        s = factory.create(IERC20(address(coll)), _ins(feeBps));
        coll.mint(maker, 1_000e18);
        vm.prank(maker);
        coll.approve(address(s), type(uint256).max);
    }

    /// @notice An author that reverts on receiving the fee **bricks every deposit** on the
    ///         series. No funds are lost -- redeem and the claims still work -- but the primary
    ///         path is dead, permanently, and anyone who can buy the circuit NFT can do it.
    function test_aRevertingAuthorMustNotBrickDeposits() public {
        address bad = address(new RejectingAuthor());
        vm.mockCall(PROCESSOR, abi.encodeWithSignature("ownerOf(uint256)"), abi.encode(bad));

        StampSeries s = _series(collateral, 25);
        vm.prank(maker);
        uint256 net = s.mint(100e18, maker);

        assertGt(net, 0, "a deposit must still succeed");
        assertEq(s.senior().totalSupply(), net);
        assertEq(collateral.balanceOf(address(s)), net, "I-1: and the fee was not taken");
    }

    /// @notice Same shape via a token blocklist, which needs no hostile author at all -- just a
    ///         collateral token whose issuer froze the address holding the circuit NFT.
    function test_aBlockedAuthorMustNotBrickDeposits() public {
        vm.mockCall(PROCESSOR, abi.encodeWithSignature("ownerOf(uint256)"), abi.encode(author));
        blockToken.block_(author);

        StampSeries s = _series(blockToken, 25);
        vm.prank(maker);
        uint256 net = s.mint(100e18, maker);
        assertGt(net, 0, "a frozen author must not stop the world");
        assertEq(blockToken.balanceOf(address(s)), net, "I-1");
    }

    /// @notice And when the author CAN be paid, it is still paid, exactly.
    function test_aPayableAuthorIsStillPaid() public {
        vm.mockCall(PROCESSOR, abi.encodeWithSignature("ownerOf(uint256)"), abi.encode(author));
        StampSeries s = _series(collateral, 25);
        vm.prank(maker);
        uint256 net = s.mint(100e18, maker);

        uint256 fee = (100e18 * 25) / 10_000;
        assertEq(collateral.balanceOf(author), fee, "0.25% off the top");
        assertEq(net, 100e18 - fee);
        assertEq(collateral.balanceOf(address(s)), net, "I-1");
    }

    /// @notice A zero fee skips the author path entirely, so a hostile author is irrelevant.
    function test_aZeroFeeNeverTouchesTheAuthor() public {
        address bad = address(new RejectingAuthor());
        vm.mockCall(PROCESSOR, abi.encodeWithSignature("ownerOf(uint256)"), abi.encode(bad));
        StampSeries s = _series(collateral, 0);
        vm.prank(maker);
        assertEq(s.mint(100e18, maker), 100e18);
    }
}
