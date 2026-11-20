// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {PayoffCircuit} from "../../src/PayoffCircuit.sol";
import {StampFactory} from "../../src/StampFactory.sol";
import {StampSeries} from "../../src/StampSeries.sol";
import {DenomKind, Instrument, Source, SourceKind} from "../../src/Types.sol";

interface IFeed {
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
}

/// @notice A minimal, openly mintable token, so the lifecycle can be proven on mainnet without
///         acquiring an illiquid asset. The mechanism under test is the vault, the feed and the
///         interpreter; the collateral is a stand-in and is labelled as one.
contract TestToken is ERC20 {
    uint8 private immutable _d;

    constructor(string memory n, string memory s, uint8 d) ERC20(n, s) {
        _d = d;
    }

    function decimals() public view override returns (uint8) {
        return _d;
    }

    function mint(address to, uint256 v) external {
        _mint(to, v);
    }
}

/// @notice The live mainnet rehearsal: the **deployed** Stamp factory, a payoff circuit written
///         by **somebody else**, and the real Chainlink feed.
///
/// This is the configuration that can actually be executed on X Layer today, and the reason it
/// is interesting rather than a compromise is Cerebr's circuit 16. We did not write it, cannot
/// change it, and have never reviewed it. The vault accepts it because the pin and the
/// conservation envelope make reviewing it unnecessary — which is the claim ARCHITECTURE.md
/// section 4.2 makes, and settling against a stranger's silicon is a sharper demonstration of it
/// than settling against our own.
///
/// Circuit 16 takes 18 input bits and returns 9, and 18 bits is exactly enough to carry a BTC
/// price in whole dollars without the clamp engaging — so the weight moves with the real price
/// through a function neither side of the trade controls.
contract MainnetLiveTest is Test {
    uint256 constant ONE = PayoffCircuit.ONE;

    StampFactory constant FACTORY = StampFactory(0x162942242A8DFED144fD7a756AA8c6c6849f999C);
    address constant CEREBR = 0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF;
    uint256 constant CIRCUIT = 16;
    address constant BTC_USD = 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4;

    uint8 constant BITS = 18; // 262,143 -- a BTC price in dollars fits unclamped
    uint64 constant DENOM = 511; // 2**9 - 1, the largest numerator circuit 16 can return

    address maker = makeAddr("maker");
    address taker = makeAddr("taker");

    function setUp() public {
        vm.createSelectFork("xlayer");
    }

    function test_rehearseTheLiveSession() public {
        assertGt(address(FACTORY).code.length, 0, "the factory really is deployed");

        (uint80 roundId, int256 answer,, uint256 updatedAt,) = IFeed(BTC_USD).latestRoundData();
        uint256 dollars = uint256(answer) / 1e8;
        emit log_named_uint("live BTC price, whole dollars", dollars);
        assertLt(dollars, 1 << BITS, "and it fits in 18 bits without clamping");

        uint64 observeAt = uint64(block.timestamp) + 300; // five minutes out
        TestToken coll = new TestToken("Stamp test collateral", "sCOLL", 6);
        TestToken quote = new TestToken("Stamp test quote", "sQUOTE", 6);

        Source[] memory src = new Source[](1);
        src[0] = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: BTC_USD,
            bits: BITS,
            expo: 0,
            cap: uint24((1 << BITS) - 1),
            offset: 0
        });
        Instrument memory ins = Instrument({
            processor: CEREBR,
            circuitId: CIRCUIT,
            sources: src,
            denomKind: DenomKind.Constant,
            denomConst: DENOM,
            denomSource: 0,
            observeAt: observeAt,
            // The widest the protocol allows. BTC/USD rounds on X Layer are irregular -- the
            // gaps run from minutes to three hours -- so a one-hour window would often have no
            // round inside it at the appointed instant, and settlement would have to wait for
            // the feed rather than for us. A day-wide tolerance is a weak instrument and it is
            // disclosed in its own terms; `observedDrift` reports exactly how weak.
            window: 1 days,
            fallbackDelay: 1 days + 2 hours,
            fallbackW: ONE,
            authorFeeBps: 0
        });

        address predicted = FACTORY.predict(address(coll), ins);
        StampSeries s = FACTORY.create(IERC20(address(coll)), ins);
        assertEq(address(s), predicted, "the address follows from the terms");
        emit log_named_address("series", address(s));
        emit log_named_uint("pin nIn ", s.thePin().nIn);
        emit log_named_uint("pin nOut", s.thePin().nOut);
        assertTrue(s.interpreterFrozen(), "the interpreter behind a stranger's circuit is ownerless");
        assertTrue(s.pinIntact());

        // --- a real two-party trade
        coll.mint(maker, 1_000e6);
        quote.mint(taker, 1_000e6);
        vm.prank(maker);
        coll.approve(address(s), type(uint256).max);
        vm.prank(taker);
        quote.approve(address(s), type(uint256).max);

        vm.prank(maker);
        uint256 net = s.open(100e6, 1e6, IERC20(address(quote)));
        vm.prank(taker);
        uint256 cost = s.take(maker, net, type(uint256).max);
        emit log_named_uint("taker paid", cost);

        // --- settle against the real feed, through the real interpreter
        vm.warp(observeAt + 1);
        bytes[] memory proofs = new bytes[](1);
        proofs[0] = abi.encode(uint256(roundId));
        s.observe(proofs);

        emit log_named_uint("w (1e18)", s.w());
        emit log_named_uint("observation drift, seconds", s.observedDrift());
        emit log_named_uint("floor share, basis points", (s.w() * 10_000) / ONE);
        assertLe(s.w(), ONE, "I-3");

        vm.warp(block.timestamp + s.CHALLENGE_WINDOW());
        vm.prank(maker);
        uint256 sPaid = s.claimSenior(net, maker);
        vm.prank(taker);
        uint256 jPaid = s.claimJunior(net, taker);
        emit log_named_uint("floor paid ", sPaid);
        emit log_named_uint("upside paid", jPaid);
        assertLe(sPaid + jPaid, net);
        assertGe(sPaid + jPaid, net - 1);
    }
}
