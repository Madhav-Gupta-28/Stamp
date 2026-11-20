// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {DeployXLayer} from "../../script/DeployXLayer.s.sol";
import {PayoffCircuit} from "../../src/PayoffCircuit.sol";
import {StampClaim} from "../../src/StampClaim.sol";
import {StampFactory} from "../../src/StampFactory.sol";
import {StampSeries} from "../../src/StampSeries.sol";
import {DenomKind, Instrument, Source, SourceKind} from "../../src/Types.sol";

interface IFeed {
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
}

interface IProcessorOwner {
    function ownerOf(uint256) external view returns (address);
}

/// @notice The economics, measured rather than reasoned about: which way every rounding goes,
///         what each entry point costs in gas, and whether splitting a fill is profitable.
///
/// This exists because ARCHITECTURE.md section 8.4 makes two quantitative claims -- the maximum
/// rounding error on a fill, and the direction each payout rounds -- and a claim with a number
/// in it should be produced by a measurement.
contract EconomicsTest is Test {
    uint256 constant ONE = PayoffCircuit.ONE;

    IERC20 constant BEM = IERC20(0x60e62Efa9405d6873C5deaBD4E6CC91c25363952);
    IERC20 constant WBTC = IERC20(0xEA034fb02eB1808C2cc3adbC15f447B93CbE08e1);
    IERC20 constant USDC = IERC20(0x74b7F16337b8972027F6196A17a631aC6dE26d22);
    address constant BTC_USD = 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4;

    StampFactory factory;
    address processor;
    uint256 circuitId;
    uint80 roundId;
    uint64 observeAt;

    address alice = makeAddr("alice");
    address bob = makeAddr("bob");

    function setUp() public {
        vm.createSelectFork("xlayer");
        (uint80 rid,,, uint256 updatedAt,) = IFeed(BTC_USD).latestRoundData();
        roundId = rid;
        observeAt = uint64(updatedAt) + 60;
        vm.warp(uint256(updatedAt) - 1 hours);

        DeployXLayer script = new DeployXLayer();
        deal(address(BEM), DEFAULT_SENDER, 1e12);
        vm.deal(DEFAULT_SENDER, 1 ether);
        (processor, circuitId) = script.tapeoutPhase();
        (factory,) = script.stampPhase();

        deal(address(WBTC), alice, 1_000e8);
        deal(address(USDC), bob, 100_000_000e6);
    }

    function _series(uint16 feeBps) internal returns (StampSeries s) {
        return _series(feeBps, 3600);
    }

    function _series(uint16 feeBps, uint32 win) internal returns (StampSeries s) {
        Source[] memory src = new Source[](1);
        src[0] = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: BTC_USD,
            bits: 24,
            expo: -2,
            cap: type(uint24).max,
            offset: 0
        });
        s = factory.create(
            WBTC,
            Instrument({
                processor: processor,
                circuitId: circuitId,
                sources: src,
                denomKind: DenomKind.Source,
                denomConst: 0,
                denomSource: 0,
                observeAt: observeAt,
                window: win,
                fallbackDelay: win + 2 hours,
                fallbackW: ONE,
                authorFeeBps: feeBps
            })
        );
        vm.prank(alice);
        WBTC.approve(address(s), type(uint256).max);
        vm.prank(bob);
        USDC.approve(address(s), type(uint256).max);
    }

    function _proofs() internal view returns (bytes[] memory p) {
        p = new bytes[](1);
        p[0] = abi.encode(uint256(roundId));
    }

    /// @notice Splitting a fill saves the taker one unit of the quote per extra fill, because
    ///         `cost` floors on each. Section 8.4 said the maximum error was one unit "on a
    ///         fill"; across `n` fills it is `n - 1`, and the bound that makes it harmless is
    ///         the `ZeroCost` guard plus gas, not the arithmetic.
    function test_splittingAFillSavesOneUnitPerExtraFill() public {
        // Two series with identical fee terms, so `net` is identical, differing only in their
        // observation window -- which changes the instrument hash and therefore the address,
        // and has no bearing on the arithmetic under test.
        StampSeries a = _series(0, 3600);
        StampSeries b = _series(0, 3500);

        // An ask that does not divide the fill size, so each `cost` drops a fraction. Ten fills
        // of one satoshi against one fill of ten: the same quantity, ten floors instead of one.
        uint256 ask = 333_333_333;
        uint256 fills = 10;

        vm.prank(alice);
        uint256 netA = a.open(10e8, ask, USDC);
        vm.prank(alice);
        uint256 netB = b.open(10e8, ask, USDC);
        assertEq(netA, netB, "same size, so the comparison is clean");

        vm.prank(bob);
        uint256 oneGo = a.take(alice, fills, type(uint256).max);

        uint256 split;
        for (uint256 i; i < fills; ++i) {
            vm.prank(bob);
            split += b.take(alice, 1, type(uint256).max);
        }

        emit log_named_uint("cost in one fill ", oneGo);
        emit log_named_uint("cost in ten fills", split);
        assertLe(split, oneGo, "flooring is subadditive, so splitting never costs more");
        assertLt(oneGo - split, fills, "the saving is bounded by one unit per extra fill");
        assertGt(oneGo - split, 0, "and here it is strictly positive, so the effect is real");
        emit log_named_uint("the taker's saving, quote units", oneGo - split);
    }

    /// @notice The junior payout floors, in the vault's favour. Section 8.4's table said
    ///         "remainder, exact", which is true of `PayoffCircuit.split` and false of the
    ///         claim path -- the two legs are burned separately, so neither can be a remainder.
    function test_theJuniorClaimFloorsItIsNotARemainder() public {
        StampSeries s = _series(0);
        StampClaim senior = s.senior();
        StampClaim junior = s.junior();

        // an amount chosen so both legs have a fractional part to drop
        uint256 amount = 3e8 + 7;
        vm.prank(alice);
        uint256 net = s.mint(amount, alice);

        vm.warp(observeAt + 1);
        s.observe(_proofs());
        uint256 weight = s.w();
        assertTrue(weight != 0 && weight != ONE, "the test needs an interior weight");
        vm.warp(block.timestamp + s.CHALLENGE_WINDOW());

        uint256 expectS = (net * weight) / ONE;
        uint256 expectJ = (net * (ONE - weight)) / ONE;

        vm.prank(alice);
        uint256 sPaid = s.claimSenior(net, alice);
        vm.prank(alice);
        uint256 jPaid = s.claimJunior(net, alice);

        assertEq(sPaid, expectS, "the senior leg floors");
        assertEq(jPaid, expectJ, "and so does the junior -- independently, not as a remainder");
        assertLt(sPaid + jPaid, net, "so their sum is strictly short, by the dropped fractions");
        assertEq(WBTC.balanceOf(address(s)), net - sPaid - jPaid, "and that shortfall stays here");
        assertEq(senior.totalSupply(), 0);
        assertEq(junior.totalSupply(), 0);
        emit log_named_uint("dust from one matched pair of claims, sats", net - sPaid - jPaid);
    }

    /// @notice The author fee goes to the live owner of the circuit NFT on the real processor,
    ///         read at deposit time. This is the path section 6.5 calls a cash flow.
    function test_theAuthorFeeReachesTheRealCircuitOwner() public {
        address owner = IProcessorOwner(processor).ownerOf(circuitId);
        assertTrue(owner != address(0), "the real processor names an owner");
        uint256 before = WBTC.balanceOf(owner);

        StampSeries s = _series(50); // the documented maximum, 0.50%
        vm.prank(alice);
        uint256 net = s.mint(100e8, alice);

        uint256 fee = (100e8 * 50) / 10_000;
        assertEq(WBTC.balanceOf(owner) - before, fee, "0.50% to the circuit's holder");
        assertEq(net, 100e8 - fee);
        assertEq(WBTC.balanceOf(address(s)), net, "I-1 after the fee");
    }

    /// @notice A gas census of every entry point, against the real interpreter. Reported rather
    ///         than asserted tightly, because the point is the order of magnitude: nothing here
    ///         is close to a limit, and settlement is the only expensive call.
    function test_gasCensus() public {
        StampSeries s = _series(25);
        uint256 g;

        vm.prank(alice);
        g = gasleft();
        uint256 net = s.open(10e8, 300e6, USDC);
        emit log_named_uint("open   ", g - gasleft());

        vm.prank(bob);
        g = gasleft();
        s.take(alice, net / 2, type(uint256).max);
        emit log_named_uint("take   ", g - gasleft());

        vm.prank(alice);
        g = gasleft();
        s.cancel(net / 4);
        emit log_named_uint("cancel ", g - gasleft());

        vm.prank(alice);
        g = gasleft();
        s.mint(1e8, alice);
        emit log_named_uint("mint   ", g - gasleft());

        vm.prank(alice);
        g = gasleft();
        s.redeem(1e8, alice);
        emit log_named_uint("redeem ", g - gasleft());

        vm.warp(observeAt + 1);
        g = gasleft();
        s.observe(_proofs());
        uint256 observeGas = g - gasleft();
        emit log_named_uint("observe", observeGas);

        vm.warp(block.timestamp + s.CHALLENGE_WINDOW());
        vm.prank(alice);
        g = gasleft();
        s.claimSenior(1e8, alice);
        emit log_named_uint("claim  ", g - gasleft());

        // X Layer's block gas limit is 210,000,000. Settlement is the only call that evaluates
        // the circuit, and it is the one to watch as instruments get larger.
        assertLt(observeGas, 210_000_000 / 10, "settlement stays under a tenth of a block");
    }
}
