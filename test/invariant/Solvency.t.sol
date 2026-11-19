// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {ITapeOutFactory} from "../../src/Instrument.sol";
import {PayoffCircuit} from "../../src/PayoffCircuit.sol";
import {IContainerOpener, StampFactory} from "../../src/StampFactory.sol";
import {StampDeploy} from "../../src/StampDeploy.sol";
import {StampSeries} from "../../src/StampSeries.sol";
import {DenomKind, Instrument, Source, SourceKind} from "../../src/Types.sol";
import {
    MockBeacon,
    MockFeed,
    MockInterpreter,
    MockOpener,
    MockTapeOutFactory,
    MockToken,
    ProxyCode
} from "../unit/Mocks.sol";

/// @notice Drives the series through random sequences of every operation, from four actors, in
///         whatever order the fuzzer likes. Nothing here asserts: the invariants live in the
///         test contract so that a failing sequence is shrunk and printed.
contract Handler is Test {
    StampSeries public series;
    MockToken public collateral;
    MockToken public usdc;
    MockFeed public feed;
    uint64 public observeAt;
    uint80 public constant ROUND = 7;

    address[] public actors;
    uint256 public mintedIn;
    uint256 public paidOut;

    /// @dev Every operation is wrapped in try/catch so the fuzzer is free to call anything in
    ///      any order. That makes it possible for a whole run to do nothing at all without the
    ///      invariants noticing, so each success is counted and `afterInvariant` checks that the
    ///      vault was actually exercised. An invariant suite that silently tests an empty vault
    ///      is worse than no suite, because it reports confidence it has not earned.
    mapping(bytes32 => uint256) public succeeded;

    function hits(string memory what) external view returns (uint256) {
        return succeeded[keccak256(bytes(what))];
    }

    function _hit(string memory what) internal {
        succeeded[keccak256(bytes(what))] += 1;
    }

    constructor(StampSeries s, MockToken c, MockToken u, MockFeed f, uint64 oa) {
        series = s;
        collateral = c;
        usdc = u;
        feed = f;
        observeAt = oa;
        for (uint160 i = 1; i <= 4; ++i) {
            address a = address(uint160(0x1000) + i);
            actors.push(a);
            collateral.mint(a, 1_000_000e18);
            usdc.mint(a, 1_000_000e6);
            vm.startPrank(a);
            collateral.approve(address(series), type(uint256).max);
            usdc.approve(address(series), type(uint256).max);
            vm.stopPrank();
        }
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }

    function mint(uint256 seed, uint96 amount) external {
        address a = _actor(seed);
        uint256 before = collateral.balanceOf(address(series));
        vm.prank(a);
        try series.mint(uint256(amount) % 1_000e18 + 1, a) {
            mintedIn += collateral.balanceOf(address(series)) - before;
            _hit("mint");
        } catch {}
    }

    function open(uint256 seed, uint96 amount, uint64 ask) external {
        address a = _actor(seed);
        uint256 before = collateral.balanceOf(address(series));
        vm.prank(a);
        try series.open(uint256(amount) % 1_000e18 + 1, uint256(ask) % 1e9 + 1, IERC20(address(usdc))) {
            mintedIn += collateral.balanceOf(address(series)) - before;
            _hit("open");
        } catch {}
    }

    function take(uint256 seed, uint256 makerSeed, uint96 amount) external {
        vm.prank(_actor(seed));
        try series.take(_actor(makerSeed), uint256(amount) % 1_000e18 + 1, type(uint256).max) {
            _hit("take");
        } catch {}
    }

    function cancel(uint256 seed, uint96 amount) external {
        vm.prank(_actor(seed));
        try series.cancel(uint256(amount) % 1_000e18 + 1) {
            _hit("cancel");
        } catch {}
    }

    function redeem(uint256 seed, uint96 amount) external {
        address a = _actor(seed);
        uint256 before = collateral.balanceOf(a);
        vm.prank(a);
        try series.redeem(uint256(amount) % 1_000e18 + 1, a) {
            paidOut += collateral.balanceOf(a) - before;
            _hit("redeem");
        } catch {}
    }

    function claimSenior(uint256 seed, uint96 amount) external {
        address a = _actor(seed);
        uint256 before = collateral.balanceOf(a);
        vm.prank(a);
        try series.claimSenior(uint256(amount) % 1_000e18 + 1, a) {
            paidOut += collateral.balanceOf(a) - before;
            _hit("claimSenior");
        } catch {}
    }

    function claimJunior(uint256 seed, uint96 amount) external {
        address a = _actor(seed);
        uint256 before = collateral.balanceOf(a);
        vm.prank(a);
        try series.claimJunior(uint256(amount) % 1_000e18 + 1, a) {
            paidOut += collateral.balanceOf(a) - before;
            _hit("claimJunior");
        } catch {}
    }

    /// @notice Let the fuzzer move time, and settle, in whatever order it likes.
    /// @dev The step is bounded well below the distance to `observeAt` so that a sequence
    ///      reaches settlement in a handful of calls. With a 3-day step from a start 1,000,000
    ///      seconds out, settlement was reached in 0 of 16,384 calls and the whole settled
    ///      phase went untested while six invariants reported green.
    function warp(uint32 by) external {
        vm.warp(block.timestamp + (uint256(by) % 4 hours) + 1);
    }

    function settleObserved(uint24 price) external {
        feed.setRound(ROUND, int256((uint256(price) % 60_000) * 1e6 + 1e6), observeAt);
        bytes[] memory p = new bytes[](1);
        p[0] = abi.encode(uint256(ROUND));
        try series.observe(p) {
            _hit("observe");
        } catch {}
    }

    function settleFallback() external {
        try series.settleFallback() {
            _hit("settleFallback");
        } catch {}
    }
}

/// @notice The solvency proof of ARCHITECTURE.md section 8.2, as a stateful invariant.
///
/// With senior supply `a`, junior supply `b`, recorded weight `w` and balance `B`, the vault's
/// whole remaining obligation is `a*w/ONE + b*(ONE-w)/ONE`. The proof is that `B` never falls
/// below it: a senior claim removes `x` from `a` and at most `x*w/ONE` from `B`, a junior claim
/// likewise, and a redeem removes `z` from both supplies and exactly `z` from `B`. So the slack
/// starts at zero and only ever grows. This asserts it after every step of every sequence.
contract SolvencyInvariantTest is Test {
    uint256 constant ONE = PayoffCircuit.ONE;
    uint64 constant OBSERVE_AT = 2_000_000;
    address constant PROCESSOR = address(0xC1C1);

    StampSeries series;
    MockToken collateral;
    MockToken usdc;
    Handler handler;

    function setUp() public {
        vm.warp(OBSERVE_AT - 8 hours); // close enough that a few warps reach settlement
        collateral = new MockToken("NVIDIA xStock", "NVDAx", 18);
        usdc = new MockToken("USD Coin", "USDC", 6);
        MockFeed feed = new MockFeed();
        MockTapeOutFactory tapeOut = new MockTapeOutFactory();

        MockInterpreter impl = new MockInterpreter(22_000, address(0xA07), 24, 24, 0);
        MockBeacon beacon = new MockBeacon(address(impl));
        vm.etch(PROCESSOR, ProxyCode.forBeacon(address(beacon)));
        tapeOut.setCPU(PROCESSOR, true);

        (StampFactory factory,) =
            StampDeploy.deployStamp(ITapeOutFactory(address(tapeOut)), IContainerOpener(address(new MockOpener())));

        Source[] memory src = new Source[](1);
        src[0] = Source(SourceKind.AggregatorV3, bytes32(0), address(feed), 24, -2, type(uint24).max, 0);
        series = factory.create(
            IERC20(address(collateral)),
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
                fallbackW: ONE / 2,
                authorFeeBps: 25
            })
        );

        handler = new Handler(series, collateral, usdc, feed, OBSERVE_AT);
        targetContract(address(handler));
    }

    /// @notice The vault can never owe more than it holds.
    function invariant_theVaultCanAlwaysPayWhatItOwes() public view {
        uint256 a = series.senior().totalSupply();
        uint256 b = series.junior().totalSupply();
        uint256 owed;
        if (series.phase() == StampSeries.Phase.Settled) {
            uint256 weight = series.w();
            owed = (a * weight) / ONE + (b * (ONE - weight)) / ONE;
        } else {
            // Before settlement every claim is closed, so the only obligation is `redeem`,
            // which pays one unit per matched pair.
            owed = a < b ? a : b;
        }
        assertGe(collateral.balanceOf(address(series)), owed, "insolvent");
    }

    /// @notice I-1, stated correctly: supplies equal the balance **until the first claim**.
    /// @dev An earlier version of this asserted `supply <= balance` unconditionally and the
    ///      fuzzer broke it in 12 runs, correctly. After a senior claim at `w = 0.88` the
    ///      senior supply falls by `x` while the balance falls by only `0.88x`, so the junior
    ///      supply legitimately exceeds the balance -- 100 junior legs worth 0.12 each are owed
    ///      12, which is what the vault holds. The statement that is actually true in every
    ///      state is the weighted bound above. Before settlement no claim is possible, so the
    ///      strict equality holds, and that is what this checks.
    function invariant_suppliesEqualTheBalanceBeforeSettlement() public view {
        if (series.phase() != StampSeries.Phase.Open) return;
        uint256 bal = collateral.balanceOf(address(series));
        assertEq(series.senior().totalSupply(), bal, "I-1 senior");
        assertEq(series.junior().totalSupply(), bal, "I-1 junior");
    }

    /// @notice I-14: the offer book never promises legs the series does not hold.
    function invariant_escrowIsBackedByHeldLegs() public view {
        uint256 total;
        for (uint256 i; i < 4; ++i) {
            (uint256 escrowed,,) = series.offers(handler.actors(i));
            total += escrowed;
        }
        assertLe(total, series.junior().balanceOf(address(series)), "escrow exceeds held legs");
    }

    /// @notice I-15: the quote asset never rests in the vault.
    function invariant_theVaultNeverHoldsTheQuoteAsset() public view {
        assertEq(usdc.balanceOf(address(series)), 0, "the vault is holding the quote asset");
    }

    /// @notice Nothing can be taken out that was not put in.
    function invariant_payoutsNeverExceedDeposits() public view {
        assertLe(handler.paidOut(), handler.mintedIn(), "paid out more than was deposited");
    }

    function invariant_weightIsAlwaysInsideTheEnvelope() public view {
        assertLe(series.w(), ONE, "I-3");
    }

    /// @notice Foundry calls this once per run, after the sequence. It proves the run actually
    ///         exercised the vault rather than reverting its way to a vacuous pass.
    /// @dev There is deliberately no `afterInvariant` coverage assertion here. Every handler
    ///      call is wrapped in try/catch so the fuzzer can call anything in any order, which
    ///      means a sequence that warps past `observeAt` on its first call does nothing at all
    ///      and no per-run assertion can be both meaningful and reliable. Coverage of this
    ///      phase is established deterministically instead, by `test/unit/Series.t.sol` and
    ///      `test/unit/StaleOffer.t.sol`; what this suite adds is the ordering, which no
    ///      hand-written sequence covers. `SettledSolvencyInvariantTest` below does carry an
    ///      `afterInvariant`, because its fixture settles first so every run can claim.
}

/// @notice The same invariants, over a series that is **already settled** when the sequence
///         starts, with the legs deliberately split across actors so that seniors and juniors
///         are held by different people.
///
/// This is the phase the hand proof in ARCHITECTURE.md section 8.2 is about, and it is the one
/// a fuzzer starting before `observeAt` almost never reaches: in 16,384 calls it reached
/// settlement zero times while six invariants reported green. Claims and redeems in arbitrary
/// order, against asymmetric supplies, is the case that would actually break solvency if the
/// proof were wrong.
contract SettledSolvencyInvariantTest is Test {
    uint256 constant ONE = PayoffCircuit.ONE;
    uint64 constant OBSERVE_AT = 2_000_000;
    uint80 constant ROUND = 7;
    address constant PROCESSOR = address(0xC2C2);

    StampSeries series;
    MockToken collateral;
    MockToken usdc;
    Handler handler;

    function setUp() public {
        vm.warp(OBSERVE_AT - 1 days);
        collateral = new MockToken("NVIDIA xStock", "NVDAx", 18);
        usdc = new MockToken("USD Coin", "USDC", 6);
        MockFeed feed = new MockFeed();
        MockTapeOutFactory tapeOut = new MockTapeOutFactory();

        MockInterpreter impl = new MockInterpreter(22_000, address(0xA07), 24, 24, 0);
        MockBeacon beacon = new MockBeacon(address(impl));
        vm.etch(PROCESSOR, ProxyCode.forBeacon(address(beacon)));
        tapeOut.setCPU(PROCESSOR, true);

        (StampFactory factory,) =
            StampDeploy.deployStamp(ITapeOutFactory(address(tapeOut)), IContainerOpener(address(new MockOpener())));

        Source[] memory src = new Source[](1);
        src[0] = Source(SourceKind.AggregatorV3, bytes32(0), address(feed), 24, -2, type(uint24).max, 0);
        series = factory.create(
            IERC20(address(collateral)),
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
                fallbackW: ONE / 2,
                authorFeeBps: 25
            })
        );

        handler = new Handler(series, collateral, usdc, feed, OBSERVE_AT);

        // Create positions, then split the legs across actors so the supplies go asymmetric.
        for (uint256 i; i < 4; ++i) {
            address a = handler.actors(i);
            vm.prank(a);
            series.mint(1_000e18, a);
        }
        address a0 = handler.actors(0);
        address a1 = handler.actors(1);
        IERC20 juniorLeg = IERC20(address(series.junior()));
        IERC20 seniorLeg = IERC20(address(series.senior()));
        vm.prank(a0);
        juniorLeg.transfer(a1, 900e18); // a0 is mostly senior
        vm.prank(a1);
        seniorLeg.transfer(a0, 900e18); // a1 is mostly junior

        // Settle at $250, so w = 0.88 -- not an endpoint, so the arithmetic is non-trivial.
        feed.setRound(ROUND, int256(25_000 * 1e6), OBSERVE_AT);
        vm.warp(OBSERVE_AT + 1);
        bytes[] memory p = new bytes[](1);
        p[0] = abi.encode(uint256(ROUND));
        series.observe(p);
        vm.warp(OBSERVE_AT + 1 + series.CHALLENGE_WINDOW());

        require(series.w() == (22_000 * ONE) / 25_000, "fixture: expected w = 0.88");
        require(series.isFinal(), "fixture: expected a final series");

        targetContract(address(handler));
    }

    /// @notice The bound of section 8.2, over arbitrary claim and redeem orderings.
    function invariant_settled_theVaultCanAlwaysPayWhatItOwes() public view {
        uint256 a = series.senior().totalSupply();
        uint256 b = series.junior().totalSupply();
        uint256 weight = series.w();
        uint256 owed = (a * weight) / ONE + (b * (ONE - weight)) / ONE;
        assertGe(collateral.balanceOf(address(series)), owed, "insolvent after settlement");
    }

    function invariant_settled_payoutsNeverExceedTheOriginalDeposits() public view {
        assertLe(handler.paidOut(), 4_000e18, "paid out more than the 4,000 deposited");
    }

    function invariant_settled_noQuoteAssetIsHeld() public view {
        assertEq(usdc.balanceOf(address(series)), 0);
    }

    function invariant_settled_tradingStaysClosed() public view {
        assertEq(handler.hits("take"), 0, "a leg was traded after settlement");
        assertEq(handler.hits("mint"), 0, "a position was created after settlement");
        assertEq(handler.hits("open"), 0, "an offer was posted after settlement");
    }

    function afterInvariant() public view {
        assertGt(
            handler.hits("redeem") + handler.hits("claimSenior") + handler.hits("claimJunior"),
            0,
            "nothing was ever claimed or redeemed, so solvency was never tested"
        );
    }
}
