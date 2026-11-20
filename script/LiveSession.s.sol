// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script, console} from "forge-std/Script.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {PayoffCircuit} from "../src/PayoffCircuit.sol";
import {StampFactory} from "../src/StampFactory.sol";
import {StampSeries} from "../src/StampSeries.sol";
import {DenomKind, Instrument, Source, SourceKind} from "../src/Types.sol";

interface IFeed {
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
}

/// @notice A stand-in collateral, openly mintable and labelled as a stand-in.
///
/// WBTC on X Layer has about 0.002 of liquidity -- roughly $126 across every Uniswap v4 pool --
/// so a real position in it would move the market. Rather than pretend otherwise, the live
/// session uses a token that anyone can mint and says so. What is real in the session is
/// everything that matters: the deployed factory, a payoff circuit written by a stranger, the
/// Chainlink feed, TapeOut's interpreter, and the settlement.
///
/// This comment used to add that BEM, which a processor costs, had not traded on X Layer in half
/// a day. That was wrong -- the scan behind it silently reported an RPC refusal as a zero -- and
/// ARCHITECTURE.md section 16.30 records it. `LiveCollar.s.sol` settles against a processor we
/// bought and a circuit we compiled.
contract LiveToken is ERC20 {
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

/// @notice The live mainnet session, in phases, against the deployed Stamp.
///
///   PHASE=setup    deploy the two stand-in tokens, create the series, open an offer
///   PHASE=take     the taker buys the upside leg          (run from the taker's key)
///   PHASE=observe  settle against the live Chainlink round (permissionless)
///   PHASE=floor    the maker claims the floor leg
///   PHASE=upside   the taker claims the upside leg        (run from the taker's key)
///
/// The instrument's payoff is **Cerebr's circuit 16** -- 18 inputs, 9 outputs, no latches. We did
/// not write it, cannot change it, and have never reviewed it. The vault takes it anyway, because
/// the pin and the conservation envelope make reviewing it unnecessary; that is the whole claim of
/// ARCHITECTURE.md section 4.2, and settling against a stranger's silicon demonstrates it better
/// than settling against our own would.
///
/// 18 bits is exactly enough to carry a BTC price in whole dollars without the clamp engaging, so
/// the weight moves with the real price through a function neither side of the trade controls.
contract LiveSession is Script {
    uint256 constant ONE = PayoffCircuit.ONE;

    StampFactory constant FACTORY = StampFactory(0x162942242A8DFED144fD7a756AA8c6c6849f999C);
    address constant CEREBR = 0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF;
    uint256 constant CIRCUIT = 16;
    address constant BTC_USD = 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4;

    uint8 constant BITS = 18;
    uint64 constant DENOM = 511; // 2**9 - 1, the largest numerator circuit 16 can return
    uint256 constant POSITION = 100e6; // 100 units of a 6-decimal stand-in
    uint256 constant ASK = 1e6; // one quote unit per whole leg

    function run() external {
        require(block.chainid == 196, "X Layer only");
        bytes32 p = keccak256(bytes(vm.envString("PHASE")));
        if (p == keccak256("setup")) _setup();
        else if (p == keccak256("take")) _take();
        else if (p == keccak256("observe")) _observe();
        else if (p == keccak256("floor")) _claim(true);
        else if (p == keccak256("upside")) _claim(false);
        else revert("PHASE must be setup, take, observe, floor or upside");
    }

    function _instrument(uint64 observeAt) internal pure returns (Instrument memory ins) {
        Source[] memory src = new Source[](1);
        src[0] = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: BTC_USD,
            bits: BITS,
            expo: 0, // whole dollars against an 8-decimal feed
            cap: uint24((1 << BITS) - 1),
            offset: 0
        });
        ins = Instrument({
            processor: CEREBR,
            circuitId: CIRCUIT,
            sources: src,
            denomKind: DenomKind.Constant,
            denomConst: DENOM,
            denomSource: 0,
            observeAt: observeAt,
            // The widest the protocol allows. Rounds on this feed are irregular -- the gaps run
            // from minutes to three hours -- so a tight window would make settlement wait on the
            // feed. A day-wide tolerance is a weak instrument, it is disclosed in its own terms,
            // and `observedDrift` reports exactly how weak after the fact.
            window: 1 days,
            fallbackDelay: 1 days + 2 hours,
            fallbackW: ONE,
            authorFeeBps: 0
        });
    }

    function _setup() internal {
        address taker = vm.envAddress("TAKER");
        uint64 observeAt = uint64(block.timestamp + vm.envOr("LEAD", uint256(900)));

        vm.startBroadcast();
        LiveToken coll = new LiveToken("Stamp live collateral", "sCOLL", 6);
        LiveToken quote = new LiveToken("Stamp live quote", "sQUOTE", 6);

        StampSeries series = FACTORY.create(IERC20(address(coll)), _instrument(observeAt));

        coll.mint(msg.sender, POSITION);
        quote.mint(taker, POSITION * 2);
        coll.approve(address(series), type(uint256).max);
        uint256 net = series.open(POSITION, ASK, IERC20(address(quote)));
        vm.stopBroadcast();

        console.log("COLLATERAL", address(coll));
        console.log("QUOTE     ", address(quote));
        console.log("SERIES    ", address(series));
        console.log("SENIOR    ", address(series.senior()));
        console.log("JUNIOR    ", address(series.junior()));
        console.log("OBSERVE_AT", observeAt);
        console.log("net legs  ", net);
        console.log("-> set SERIES and QUOTE, then run PHASE=take from the taker");
    }

    function _take() internal {
        StampSeries series = StampSeries(vm.envAddress("SERIES"));
        IERC20 quote = IERC20(vm.envAddress("QUOTE"));
        address maker = vm.envAddress("MAKER");
        (uint256 escrowed,,) = series.offers(maker);
        require(escrowed != 0, "nothing on offer");

        vm.startBroadcast();
        quote.approve(address(series), type(uint256).max);
        uint256 cost = series.take(maker, escrowed, type(uint256).max);
        vm.stopBroadcast();

        console.log("took legs ", escrowed);
        console.log("cost paid ", cost);
    }

    function _observe() internal {
        StampSeries series = StampSeries(vm.envAddress("SERIES"));
        require(block.timestamp >= series.observeAt(), "too early to settle");
        (uint80 roundId, int256 answer,,,) = IFeed(BTC_USD).latestRoundData();

        bytes[] memory proofs = new bytes[](1);
        proofs[0] = abi.encode(uint256(roundId));

        vm.startBroadcast();
        series.observe(proofs);
        vm.stopBroadcast();

        console.log("BTC dollars", uint256(answer) / 1e8);
        console.log("w (1e18)   ", series.w());
        console.log("floor bps  ", (series.w() * 10_000) / ONE);
        console.log("drift secs ", series.observedDrift());
        console.log("claims open at", series.challengeUntil());
    }

    function _claim(bool floor) internal {
        StampSeries series = StampSeries(vm.envAddress("SERIES"));
        require(series.isFinal(), "the challenge window has not closed");
        uint256 amount = floor ? series.senior().balanceOf(msg.sender) : series.junior().balanceOf(msg.sender);
        require(amount != 0, "no claim held");

        vm.startBroadcast();
        uint256 paid = floor ? series.claimSenior(amount, msg.sender) : series.claimJunior(amount, msg.sender);
        vm.stopBroadcast();

        console.log(floor ? "floor burned" : "upside burned", amount);
        console.log("paid        ", paid);
    }
}
