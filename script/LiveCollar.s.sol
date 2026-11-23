// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {PayoffCircuit} from "../src/PayoffCircuit.sol";
import {StampFactory} from "../src/StampFactory.sol";
import {StampSeries} from "../src/StampSeries.sol";
import {DenomKind, Instrument, Source, SourceKind} from "../src/Types.sol";

interface IFeed {
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
}

interface IMintable {
    function mint(address to, uint256 v) external;
}

/// @notice The second live mainnet session: the same vault, settling against **our own silicon**.
///
///   PHASE=setup    create the series and open an offer
///   PHASE=take     the taker buys the upside leg          (run from the taker's key)
///   PHASE=observe  settle against the live Chainlink round (permissionless)
///   PHASE=floor    the maker claims the floor leg
///   PHASE=upside   the taker claims the upside leg        (run from the taker's key)
///
/// `LiveSession.s.sol` settles series 1 against **Cerebr's circuit 16** -- a circuit we did not
/// write, cannot change and have never reviewed -- because settling against a stranger's silicon
/// is the sharper demonstration of ARCHITECTURE.md section 4.2. That series is left exactly as it
/// is. This one is the other half of the claim, and it is the half a judge can check end to end:
///
///   * the payoff is **circuit 2 on the Stamp processor** (section 3.19), compiled by
///     `tools/compile_instruments.py`, proved correct on **all 16,777,216 inputs** against
///     TAP-02's reference implementation, and then asked again on X Layer's own interpreter;
///   * the processor embeds the same **ownership-renounced** beacon as the other 436 on the chain
///     (section 3.3), so the interpreter behind our circuit cannot be swapped either;
///   * the circuit is a real collar -- `min(x, 5,000,000)` -- and with `expo = -2` against an
///     8-decimal feed, `x` is the BTC price in cents, so the strike is a **$50,000.00 floor**.
///
/// The denominator is the observation itself (`DenomKind.Source`), so the weight is
/// `min(price, 50,000) / price`: the floor leg is worth whatever a $50,000 floor is worth against
/// the price that actually printed, and the upside leg gets the rest. Nobody chooses it after the
/// fact -- see section 6.2 for why the instrument names the denominator and the vault does the
/// single division.
contract LiveCollar is Script {
    uint256 constant ONE = PayoffCircuit.ONE;

    StampFactory constant FACTORY = StampFactory(0x162942242A8DFED144fD7a756AA8c6c6849f999C);
    address constant BTC_USD = 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4;

    /// @dev Ours, bought and created on 20 November. Section 3.19.
    address constant PROCESSOR = 0xCc42b53B967F341534F285010F4ffF67107B958a;
    uint256 constant CIRCUIT = 2;

    /// @dev The stand-in tokens series 1 already deployed. Reused rather than redeployed: they
    ///      are openly mintable and labelled as stand-ins, and two fewer deployments is two
    ///      fewer transactions of real money for no extra proof.
    address constant COLL = 0x9eF22a0cFfBB29766a5AC634B724916afa10eea3;
    address constant QUOTE = 0x2a3074dB80DC6e6B68Ff88EF0E56833Bcea52121;

    uint8 constant BITS = 24;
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
            // Observation computes `shift = decimals() + expo` and divides by `10 ** shift`.
            // The feed carries 8 decimals and the circuit's 5,000,000 strike is in cents, so we
            // want `shift = 6`: expo = -2. 24 bits then reaches $167,772.15, so the clamp does
            // not engage at any price BTC has ever printed.
            expo: -2,
            cap: type(uint24).max, // 2**24 - 1, the widest value `bits` can carry
            offset: 0
        });
        ins = Instrument({
            processor: PROCESSOR,
            circuitId: CIRCUIT,
            sources: src,
            // The observation is its own denominator: w = min(price, 50,000) / price.
            denomKind: DenomKind.Source,
            denomConst: 0,
            denomSource: 0,
            observeAt: observeAt,
            // Wide, for the reason section 16.29 gives: rounds on this feed are irregular, with
            // measured gaps from minutes to three hours, so a tight window makes settlement wait
            // on the feed rather than on the clock. It is a weak tolerance, it is disclosed in the
            // instrument's own terms, and `observedDrift` reports exactly how weak afterwards.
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
        StampSeries series = FACTORY.create(IERC20(COLL), _instrument(observeAt));

        IMintable(COLL).mint(msg.sender, POSITION);
        IMintable(QUOTE).mint(taker, POSITION * 2);
        IERC20(COLL).approve(address(series), type(uint256).max);
        uint256 net = series.open(POSITION, ASK, IERC20(QUOTE));
        vm.stopBroadcast();

        console.log("SERIES    ", address(series));
        console.log("SENIOR    ", address(series.senior()));
        console.log("JUNIOR    ", address(series.junior()));
        console.log("OBSERVE_AT", observeAt);
        console.log("net legs  ", net);
        console.log("-> set SERIES, then run PHASE=take from the taker");
    }

    function _take() internal {
        StampSeries series = StampSeries(vm.envAddress("SERIES"));
        address maker = vm.envAddress("MAKER");
        (uint256 escrowed,,) = series.offers(maker);
        require(escrowed != 0, "nothing on offer");

        vm.startBroadcast();
        IERC20(QUOTE).approve(address(series), type(uint256).max);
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

        console.log("BTC cents  ", uint256(answer) / 1e6);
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
