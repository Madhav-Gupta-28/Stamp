// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {stdJson} from "forge-std/StdJson.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {DeployXLayer} from "../../script/DeployXLayer.s.sol";
import {PayoffCircuit} from "../../src/PayoffCircuit.sol";
import {StampFactory} from "../../src/StampFactory.sol";
import {StampLens} from "../../src/StampLens.sol";
import {StampSeries} from "../../src/StampSeries.sol";
import {DenomKind, Instrument, Source, SourceKind} from "../../src/Types.sol";

interface ITapeOutFull {
    function createCPU(string memory, string memory, string memory, uint256, uint256) external payable returns (address);
    function cpuCount() external view returns (uint256);
    function cpuAt(uint256) external view returns (address);
}

interface ITransistors {
    function mint(uint256, uint256) external payable;
}

interface IProcessorFull {
    function tapeout(bytes memory, uint32, uint32) external payable returns (uint256);
    function transistors() external view returns (address);
    function TAPEOUT_FEE() external view returns (uint256);
}

interface IFeed {
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
}

/// @notice The **constant denominator** path, settled end to end on real X Layer state.
///
/// Why this exists: `DenomKind.Constant` is the denominator for five of the nine instruments in
/// ARCHITECTURE.md section 6.4 -- digital, capped participation, weighted basket, Asian, range
/// accrual -- and until this file every settlement in the suite used `DenomKind.Source`. The
/// registration rules for it were tested; the **settlement** of it never was. Reachable
/// production code with no end-to-end test behind it is where bugs live, so here it is, with
/// the real Chainlink BTC/USD feed and TapeOut's own interpreter.
///
/// The instrument is the digital of section 6.4: `num = (S >= K)`, denominator the constant 1,
/// so `w = min(num, 1) * ONE / 1` is exactly `ONE` or `0`. There is no middle, which is what
/// makes it a binary -- and it means both extremes of the conservation envelope get exercised
/// for the first time: `w = ONE` has the floor leg take the whole position and the upside leg
/// worth nothing, and `w = 0` the reverse.
contract ConstantDenominatorTest is Test {
    using stdJson for string;

    uint256 constant ONE = PayoffCircuit.ONE;

    ITapeOutFull constant TAPEOUT = ITapeOutFull(0x1f09DAeFA827f02CBb40967cc91b259763760761);
    IERC20 constant BEM = IERC20(0x60e62Efa9405d6873C5deaBD4E6CC91c25363952);
    address constant WBTC = 0xEA034fb02eB1808C2cc3adbC15f447B93CbE08e1;
    address constant USDC = 0x74b7F16337b8972027F6196A17a631aC6dE26d22;
    address constant BTC_USD = 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4;

    uint32 constant BITS = 24;
    uint256 constant ITM_STRIKE = 5_000_000; // $50,000 -- below spot, so the digital pays
    uint256 constant OTM_STRIKE = 10_000_000; // $100,000 -- above spot, so it does not

    StampFactory factory;
    StampLens lens;
    address processor;

    uint80 roundId;
    uint256 cents;
    uint64 roundTime;
    uint64 observeAt;

    address maker = makeAddr("maker");
    address taker = makeAddr("taker");

    function setUp() public {
        vm.createSelectFork("xlayer");

        (uint80 rid, int256 answer,, uint256 updatedAt,) = IFeed(BTC_USD).latestRoundData();
        roundId = rid;
        cents = uint256(answer) / 1e6; // the feed has 8 decimals; expo -2 reads whole cents
        roundTime = uint64(updatedAt);
        assertGt(cents, ITM_STRIKE, "the in-the-money case needs spot above its strike");
        assertLt(cents, OTM_STRIKE, "and the out-of-the-money case needs spot below its");

        observeAt = roundTime + 60;
        vm.warp(roundTime - 1 hours);

        DeployXLayer script = new DeployXLayer();
        deal(address(BEM), DEFAULT_SENDER, 1e10);
        vm.deal(DEFAULT_SENDER, 1 ether);
        (processor,) = script.tapeoutPhase(); // creates the CPU and tapes out circuit 1
        (factory,) = script.stampPhase();
        lens = new StampLens();

        deal(WBTC, maker, 100e8);
        deal(USDC, taker, 10_000_000e6);
    }

    /// @dev Tape a second circuit onto the processor the script already created.
    function _tapeout(string memory fixturePath) internal returns (uint256 id) {
        string memory json = vm.readFile(fixturePath);
        bytes memory netlist = json.readBytes(".netlist");
        uint256 gates = json.readUint(".shape.gates");

        vm.startPrank(DEFAULT_SENDER, DEFAULT_SENDER);
        ITransistors tr = ITransistors(IProcessorFull(processor).transistors());
        BEM.approve(address(tr), type(uint256).max);
        tr.mint(0, gates);
        id = IProcessorFull(processor).tapeout{value: IProcessorFull(processor).TAPEOUT_FEE()}(netlist, BITS, 1);
        vm.stopPrank();
    }

    function _series(uint256 circuitId) internal returns (StampSeries s) {
        Source[] memory src = new Source[](1);
        src[0] = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: BTC_USD,
            bits: uint8(BITS),
            expo: -2,
            cap: type(uint24).max,
            offset: 0
        });
        s = factory.create(
            IERC20(WBTC),
            Instrument({
                processor: processor,
                circuitId: circuitId,
                sources: src,
                denomKind: DenomKind.Constant, // <-- the path under test
                denomConst: 1, //                  <-- a one-bit numerator against a denominator of 1
                denomSource: 0,
                observeAt: observeAt,
                window: 3600,
                fallbackDelay: 3600 + 2 hours,
                fallbackW: ONE,
                authorFeeBps: 0
            })
        );
        vm.prank(maker);
        IERC20(WBTC).approve(address(s), type(uint256).max);
        vm.prank(taker);
        IERC20(USDC).approve(address(s), type(uint256).max);
    }

    function _proofs() internal view returns (bytes[] memory p) {
        p = new bytes[](1);
        p[0] = abi.encode(uint256(roundId));
    }

    // ================================================================== the two extremes

    /// @notice Spot above the strike: the digital pays, so `w == ONE` and the floor takes it all.
    function test_digitalInTheMoney_floorTakesEverything() public {
        StampSeries s = _series(_tapeout("tools/digital_vectors.json"));
        assertEq(uint8(s.denomKind()), 0, "Constant");
        assertEq(s.denomConst(), 1);
        assertEq(s.thePin().nOut, 1, "a one-bit numerator");

        vm.prank(maker);
        uint256 net = s.open(1e8, 100e6, IERC20(USDC));
        vm.prank(taker);
        s.take(maker, net, type(uint256).max);

        vm.warp(observeAt + 1);
        s.observe(_proofs());
        assertEq(s.w(), ONE, "min(1,1)*ONE/1 == ONE");

        vm.warp(block.timestamp + s.CHALLENGE_WINDOW());
        vm.prank(maker);
        uint256 floorPaid = s.claimSenior(net, maker);
        vm.prank(taker);
        uint256 upsidePaid = s.claimJunior(net, taker);

        assertEq(floorPaid, net, "the whole position");
        assertEq(upsidePaid, 0, "and the other leg is worthless, exactly");
        assertEq(IERC20(WBTC).balanceOf(address(s)), 0, "no dust at w == ONE");
        emit log_named_uint("BTC cents", cents);
    }

    /// @notice Spot below the strike: the digital does not pay, so `w == 0` and the upside takes
    ///         it all. This is the only test in the suite that settles at `w == 0`.
    function test_digitalOutOfTheMoney_upsideTakesEverything() public {
        StampSeries s = _series(_tapeout("tools/digital_otm_vectors.json"));

        vm.prank(maker);
        uint256 net = s.open(2e8, 100e6, IERC20(USDC));
        vm.prank(taker);
        s.take(maker, net, type(uint256).max);

        vm.warp(observeAt + 1);
        s.observe(_proofs());
        assertEq(s.w(), 0, "min(0,1)*ONE/1 == 0");

        vm.warp(block.timestamp + s.CHALLENGE_WINDOW());
        vm.prank(maker);
        assertEq(s.claimSenior(net, maker), 0, "the floor is worthless");
        vm.prank(taker);
        assertEq(s.claimJunior(net, taker), net, "and the upside takes the whole position");
        assertEq(IERC20(WBTC).balanceOf(address(s)), 0, "no dust at w == 0 either");
    }

    /// @notice The lens draws the step, from the circuit, without being told it is a digital.
    function test_theLensShowsAStepFunction() public {
        StampSeries s = _series(_tapeout("tools/digital_vectors.json"));
        (uint256[] memory xs, uint256[] memory ws, uint8[] memory faults) =
            lens.payoffCurve(s, ITM_STRIKE - 2, ITM_STRIKE + 2, 5);

        for (uint256 i; i < xs.length; ++i) {
            assertEq(faults[i], 0);
            assertEq(ws[i], xs[i] >= ITM_STRIKE ? ONE : 0, "a step, with nothing in between");
        }
        assertEq(ws[0], 0);
        assertEq(ws[4], ONE);
    }

    /// @notice `redeem` still returns principal in full under a constant denominator, before and
    ///         after settlement -- the property that makes the absence of an emergency exit safe.
    function test_redeemIsUnaffectedByTheDenominatorKind() public {
        StampSeries s = _series(_tapeout("tools/digital_vectors.json"));
        vm.prank(maker);
        uint256 net = s.mint(3e8, maker);

        vm.prank(maker);
        s.redeem(1e8, maker);

        vm.warp(observeAt + 1);
        s.observe(_proofs());
        vm.prank(maker);
        s.redeem(net - 1e8, maker);
        assertEq(IERC20(WBTC).balanceOf(address(s)), 0, "principal returned in full, after settling");
    }

    /// @notice Registration refuses the denominators that would make the path unsound. These are
    ///         unit-tested already; repeated here against a real one-bit circuit because the
    ///         bound depends on `nOut`, which only a real tape-out fixes.
    function test_registrationBoundsTheConstantAgainstTheOutputWidth() public {
        uint256 id = _tapeout("tools/digital_vectors.json");
        Source[] memory src = new Source[](1);
        src[0] = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: BTC_USD,
            bits: uint8(BITS),
            expo: -2,
            cap: type(uint24).max,
            offset: 0
        });
        Instrument memory ins = Instrument({
            processor: processor,
            circuitId: id,
            sources: src,
            denomKind: DenomKind.Constant,
            denomConst: 2, // a 1-bit circuit can never return 2, so w could never reach ONE
            denomSource: 0,
            observeAt: observeAt,
            window: 3600,
            fallbackDelay: 3600 + 2 hours,
            fallbackW: ONE,
            authorFeeBps: 0
        });
        vm.expectRevert(abi.encodeWithSignature("BadDenominator()"));
        factory.create(IERC20(WBTC), ins);

        ins.denomConst = 0; // and zero would be a division by zero at settlement
        vm.expectRevert(abi.encodeWithSignature("BadDenominator()"));
        factory.create(IERC20(WBTC), ins);

        ins.denomConst = 1; // the only sound constant for a one-bit numerator
        factory.create(IERC20(WBTC), ins);
    }
}
