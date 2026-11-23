// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {PayoffCircuit} from "../src/PayoffCircuit.sol";
import {StampFactory} from "../src/StampFactory.sol";
import {StampSeries} from "../src/StampSeries.sol";
import {DenomKind, Instrument, Source, SourceKind} from "../src/Types.sol";

interface IMintable {
    function mint(address to, uint256 v) external;
}

/// @notice Series 3: an offer left **standing**, so that reading this protocol is not the only
///         thing a stranger can do with it.
///
///   PHASE=setup   create the series and rest an offer on it
///   PHASE=refill  mint more collateral and add legs to the same offer
///   PHASE=status  read the offer back (no key, no broadcast)
///
/// Series 1 and 2 are complete lifecycles and they are finished: minted, taken, observed and
/// both legs claimed, with the transaction hashes in EVIDENCE.md. What they cannot do is let
/// somebody who arrives today *participate*. This series is the other thing: it exists only to
/// stay open.
///
///   * `observeAt` is **90 days out**, so trading stays open long past any judging window. The
///     cost of that choice is that this series will not settle while anyone is watching -- which
///     is precisely what series 1 and 2 already show, so nothing is lost by it.
///   * `authorFeeBps` is **50**, the protocol maximum of 0.50%. Series 1 and 2 set it to zero.
///     Here it is on so that the author-fee path *runs* and can be read off the chain rather
///     than described in a document. We hold circuit 2's NFT, so on this series the fee returns
///     to us; that is stated plainly in BUSINESS.md. On an instrument whose circuit somebody
///     else taped out, the same path pays them, and nothing about it is discretionary.
///   * The collateral and quote assets are the **openly mintable stand-ins** series 1 deployed.
///     Anyone can mint the quote asset and take this offer without asking us -- which is the
///     only reason this series is useful to a stranger at all. They are labelled as stand-ins
///     wherever they appear, for the reason in DEPLOYMENTS.md: X Layer has roughly $126 of WBTC.
contract LiveOffer is Script {
    uint256 constant ONE = PayoffCircuit.ONE;

    StampFactory constant FACTORY = StampFactory(0x162942242A8DFED144fD7a756AA8c6c6849f999C);
    address constant BTC_USD = 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4;

    /// @dev Ours, bought and created on 20 November. ARCHITECTURE.md section 3.19.
    address constant PROCESSOR = 0xCc42b53B967F341534F285010F4ffF67107B958a;
    /// @dev The $50,000 BTC collar, proved on all 16,777,216 inputs and already the payoff of
    ///      series 2. Reused deliberately: a second tape-out would prove nothing new and cost
    ///      real BEM.
    uint256 constant CIRCUIT = 2;

    address constant COLL = 0x9eF22a0cFfBB29766a5AC634B724916afa10eea3; // sCOLL, 6dp, open mint
    address constant QUOTE = 0x2a3074dB80DC6e6B68Ff88EF0E56833Bcea52121; // sQUOTE, 6dp, open mint

    uint8 constant BITS = 24;

    /// @dev 1,000 units of a 6-decimal stand-in. `authorFeeBps` takes 0.50% of it on the way
    ///      in, so 995 legs are escrowed and -- at `ASK` -- 995 separate takes are available
    ///      before the offer is exhausted. It does not need babysitting.
    uint256 constant POSITION = 1_000e6;
    /// @dev One quote unit per whole leg. `cost = amount * ASK / claimScale`, and `claimScale`
    ///      is 1e6, so taking one whole leg costs exactly 1 sQUOTE.
    uint256 constant ASK = 1e6;

    uint256 constant LEAD = 90 days;

    function run() external {
        require(block.chainid == 196, "X Layer only");
        bytes32 p = keccak256(bytes(vm.envString("PHASE")));
        if (p == keccak256("setup")) _setup();
        else if (p == keccak256("refill")) _refill();
        else if (p == keccak256("status")) _status();
        else revert("PHASE must be setup, refill or status");
    }

    function _instrument(uint64 observeAt) internal pure returns (Instrument memory ins) {
        Source[] memory src = new Source[](1);
        src[0] = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: BTC_USD,
            bits: BITS,
            // `Observation` computes `shift = decimals() + expo` and divides by `10 ** shift`.
            // The feed carries 8 decimals and the circuit's 5,000,000 strike is in cents, so the
            // wanted shift is 6: expo = -2. Section 16.31 is why this is disclosed rather than
            // detected -- the lens sweeps the already-scaled value and cannot catch a wrong one.
            expo: -2,
            cap: type(uint24).max,
            offset: 0
        });
        ins = Instrument({
            processor: PROCESSOR,
            circuitId: CIRCUIT,
            sources: src,
            denomKind: DenomKind.Source, // w = min(price, 50,000) / price
            denomConst: 0,
            denomSource: 0,
            observeAt: observeAt,
            window: 1 days, // section 16.29: rounds on this feed run minutes to three hours apart
            fallbackDelay: 1 days + 2 hours,
            fallbackW: ONE,
            authorFeeBps: 50
        });
    }

    function _setup() internal {
        uint64 observeAt = uint64(block.timestamp + vm.envOr("LEAD", LEAD));
        uint256 position = vm.envOr("POSITION", POSITION);

        vm.startBroadcast();
        StampSeries series = FACTORY.create(IERC20(COLL), _instrument(observeAt));
        IMintable(COLL).mint(msg.sender, position);
        IERC20(COLL).approve(address(series), type(uint256).max);
        uint256 net = series.open(position, ASK, IERC20(QUOTE));
        vm.stopBroadcast();

        console.log("SERIES    ", address(series));
        console.log("SENIOR    ", address(series.senior()));
        console.log("JUNIOR    ", address(series.junior()));
        console.log("OBSERVE_AT", observeAt);
        console.log("legs open ", net);
        console.log("ask/leg   ", ASK);
    }

    function _refill() internal {
        StampSeries series = StampSeries(vm.envAddress("SERIES"));
        uint256 position = vm.envOr("POSITION", POSITION);

        vm.startBroadcast();
        IMintable(COLL).mint(msg.sender, position);
        IERC20(COLL).approve(address(series), type(uint256).max);
        uint256 net = series.open(position, ASK, IERC20(QUOTE));
        vm.stopBroadcast();

        console.log("added legs", net);
    }

    function _status() internal view {
        StampSeries series = StampSeries(vm.envAddress("SERIES"));
        (uint256 escrowed, uint256 ask, address quote) = series.offers(vm.envAddress("MAKER"));
        console.log("escrowed  ", escrowed);
        console.log("ask/leg   ", ask);
        console.log("quote     ", quote);
        console.log("observeAt ", series.observeAt());
        console.log("now       ", block.timestamp);
    }
}
