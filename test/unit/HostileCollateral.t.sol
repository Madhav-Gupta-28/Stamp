// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {ITapeOutFactory} from "../../src/Instrument.sol";
import {PayoffCircuit} from "../../src/PayoffCircuit.sol";
import {StampClaim} from "../../src/StampClaim.sol";
import {StampDeploy} from "../../src/StampDeploy.sol";
import {IContainerOpener, StampFactory} from "../../src/StampFactory.sol";
import {StampSeries} from "../../src/StampSeries.sol";
import {DenomKind, Instrument, Source, SourceKind} from "../../src/Types.sol";
import {MockBeacon, MockFeed, MockInterpreter, MockOpener, MockTapeOutFactory, ProxyCode} from "./Mocks.sol";

/// @dev Burns a percentage on every transfer, like a reflection token.
contract FeeOnTransfer is ERC20 {
    uint256 public feeBps;

    constructor(uint256 bps) ERC20("Fee on transfer", "FOT") {
        feeBps = bps;
    }

    function mint(address to, uint256 v) external {
        _mint(to, v);
    }

    function _update(address from, address to, uint256 v) internal override {
        if (from != address(0) && to != address(0) && feeBps != 0) {
            uint256 fee = (v * feeBps) / 10_000;
            super._update(from, address(0xdead), fee);
            v -= fee;
        }
        super._update(from, to, v);
    }
}

/// @dev Returns false rather than reverting, the way some old tokens do.
contract SilentFailToken is ERC20 {
    bool public failNext;

    constructor() ERC20("Silent", "SIL") {}

    function mint(address to, uint256 v) external {
        _mint(to, v);
    }

    function setFail(bool f) external {
        failNext = f;
    }

    function transfer(address to, uint256 v) public override returns (bool) {
        if (failNext) return false;
        return super.transfer(to, v);
    }

    function transferFrom(address f, address t, uint256 v) public override returns (bool) {
        if (failNext) return false;
        return super.transferFrom(f, t, v);
    }
}

contract DecimalToken is ERC20 {
    uint8 private immutable _d;

    constructor(uint8 d) ERC20("Decimals", "DEC") {
        _d = d;
    }

    function decimals() public view override returns (uint8) {
        return _d;
    }

    function mint(address to, uint256 v) external {
        _mint(to, v);
    }
}

/// @notice Collateral tokens that do not behave, against the full lifecycle.
///
/// The vault's defence is that it mints the **observed balance delta** rather than the requested
/// amount, so invariant I-1 holds by construction however the token behaves on the way in. These
/// tests hold that claim to tokens that actually misbehave, and check what is lost when
/// something is lost -- which for a fee-on-transfer collateral is the fee, by the depositor, and
/// never the vault's solvency.
contract HostileCollateralTest is Test {
    uint256 constant ONE = PayoffCircuit.ONE;
    uint64 constant OBSERVE_AT = 1_800_000_000;
    address constant PROCESSOR = address(0xC1C1);

    StampFactory factory;
    MockFeed feed;
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");

    function setUp() public {
        vm.warp(OBSERVE_AT - 1 days);
        feed = new MockFeed();
        feed.setRound(1, 1_000e8, OBSERVE_AT);

        MockInterpreter interp = new MockInterpreter(4000, address(0), 24, 24, 0);
        MockBeacon beacon = new MockBeacon(address(interp));
        MockTapeOutFactory tapeOut = new MockTapeOutFactory();
        tapeOut.setCPU(PROCESSOR, true);
        vm.etch(PROCESSOR, ProxyCode.forBeacon(address(beacon)));
        vm.mockCall(PROCESSOR, abi.encodeWithSignature("circuitInfo(uint256)"), abi.encode(24, 24, 0, 171));
        vm.mockCall(PROCESSOR, abi.encodeWithSignature("netlist(uint256)"), abi.encode(hex"00"));
        vm.mockCall(PROCESSOR, abi.encodeWithSignature("ownerOf(uint256)"), abi.encode(address(0)));
        (factory,) =
            StampDeploy.deployStamp(ITapeOutFactory(address(tapeOut)), IContainerOpener(address(new MockOpener())));
    }

    function _series(address coll) internal returns (StampSeries s) {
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
        s = factory.create(
            IERC20(coll),
            Instrument({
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
                authorFeeBps: 0
            })
        );
    }

    function _proofs() internal pure returns (bytes[] memory p) {
        p = new bytes[](1);
        p[0] = abi.encode(uint256(1));
    }

    // ==================================================================

    /// @notice A fee-on-transfer collateral cannot break I-1, because the vault mints what it
    ///         actually received. The fee is paid by the depositor, which is the only place it
    ///         can fall, and the vault stays exactly solvent.
    function test_feeOnTransferCollateral_cannotBreakSolvency() public {
        FeeOnTransfer fot = new FeeOnTransfer(100); // 1% burned per transfer
        fot.mint(alice, 1_000e18);
        StampSeries s = _series(address(fot));
        StampClaim senior = s.senior();
        StampClaim junior = s.junior();

        vm.startPrank(alice);
        fot.approve(address(s), type(uint256).max);
        uint256 net = s.mint(100e18, alice);
        vm.stopPrank();

        assertEq(net, 99e18, "1% was burned in transit, so 99 was received and 99 minted");
        assertEq(senior.totalSupply(), net);
        assertEq(junior.totalSupply(), net);
        assertEq(fot.balanceOf(address(s)), net, "I-1 exactly, against a token that steals");

        // and redeem still works: the vault parts with `amount`, the holder receives less
        vm.prank(alice);
        s.redeem(net, alice);
        assertEq(senior.totalSupply(), 0);
        assertEq(fot.balanceOf(address(s)), 0, "the vault is emptied exactly");
    }

    /// @notice The same, all the way through settlement and both claims.
    function test_feeOnTransferCollateral_settlesAndPaysOut() public {
        FeeOnTransfer fot = new FeeOnTransfer(50);
        fot.mint(alice, 1_000e18);
        StampSeries s = _series(address(fot));

        vm.startPrank(alice);
        fot.approve(address(s), type(uint256).max);
        uint256 net = s.mint(200e18, alice);
        vm.stopPrank();

        vm.warp(OBSERVE_AT + 1);
        s.observe(_proofs());
        vm.warp(block.timestamp + s.CHALLENGE_WINDOW());

        vm.prank(alice);
        uint256 sPaid = s.claimSenior(net, alice);
        vm.prank(alice);
        uint256 jPaid = s.claimJunior(net, alice);
        assertLe(sPaid + jPaid, net, "never more than the supply");
        assertGe(sPaid + jPaid, net - 1);
        assertLe(fot.balanceOf(address(s)), 1, "the vault keeps only the rounding dust");
    }

    /// @notice A token that returns false instead of reverting is caught by SafeERC20, so a
    ///         failed pull cannot mint claims against collateral that never arrived.
    function test_aSilentlyFailingTokenCannotMintClaims() public {
        SilentFailToken t = new SilentFailToken();
        t.mint(alice, 1_000e18);
        StampSeries s = _series(address(t));
        StampClaim senior = s.senior();

        vm.startPrank(alice);
        t.approve(address(s), type(uint256).max);
        t.setFail(true);
        vm.expectRevert();
        s.mint(100e18, alice);
        vm.stopPrank();

        assertEq(senior.totalSupply(), 0, "nothing was minted");
        assertEq(t.balanceOf(address(s)), 0);
    }

    /// @notice A six-decimal collateral, which is what USDC is, through the whole offer path.
    function test_sixDecimalCollateral() public {
        DecimalToken t = new DecimalToken(6);
        t.mint(alice, 1_000_000e6);
        DecimalToken quote = new DecimalToken(18);
        quote.mint(bob, 1_000_000e18);
        StampSeries s = _series(address(t));
        assertEq(s.claimScale(), 1e6, "the ask is priced per whole unit of a 6-decimal token");

        vm.startPrank(alice);
        t.approve(address(s), type(uint256).max);
        uint256 net = s.open(1_000e6, 3e18, IERC20(address(quote)));
        vm.stopPrank();

        vm.startPrank(bob);
        quote.approve(address(s), type(uint256).max);
        uint256 cost = s.take(alice, net, type(uint256).max);
        vm.stopPrank();
        assertEq(cost, (1_000e6 * 3e18) / 1e6, "1,000 units at 3 quote each");
    }

    /// @notice A zero-decimal collateral. `claimScale` becomes 1, so the ask is per unit.
    function test_zeroDecimalCollateral() public {
        DecimalToken t = new DecimalToken(0);
        t.mint(alice, 1_000_000);
        DecimalToken quote = new DecimalToken(18);
        quote.mint(bob, 1_000_000e18);
        StampSeries s = _series(address(t));
        assertEq(s.claimScale(), 1);
        assertEq(s.senior().decimals(), 0);

        vm.startPrank(alice);
        t.approve(address(s), type(uint256).max);
        uint256 net = s.open(1_000, 2e18, IERC20(address(quote)));
        vm.stopPrank();

        vm.startPrank(bob);
        quote.approve(address(s), type(uint256).max);
        assertEq(s.take(alice, net, type(uint256).max), 1_000 * 2e18);
        vm.stopPrank();

        vm.warp(OBSERVE_AT + 1);
        s.observe(_proofs());
        vm.warp(block.timestamp + s.CHALLENGE_WINDOW());
        vm.prank(alice);
        uint256 paid = s.claimSenior(net, alice);
        assertLe(paid, net);
    }

    /// @notice The decimals bound is enforced, because `claimScale` is `10 ** decimals` and
    ///         10**78 does not fit a uint256.
    function test_collateralDecimalsAreBounded() public {
        DecimalToken ok = new DecimalToken(36);
        _series(address(ok)); // the documented maximum works

        DecimalToken tooMany = new DecimalToken(37);
        vm.expectRevert(abi.encodeWithSignature("CollateralDecimalsUnusable(uint256)", uint256(37)));
        _series(address(tooMany));
    }

    /// @notice A collateral that will not say what its decimals are is refused outright, since
    ///         the claim tokens have to match it one for one.
    function test_aCollateralWithoutDecimalsIsRefused() public {
        vm.expectRevert(abi.encodeWithSignature("CollateralNotAToken(address)", address(0xBEEF)));
        _series(address(0xBEEF));
    }
}
