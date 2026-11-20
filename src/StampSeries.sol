// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {ReentrancyGuardTransient} from "@openzeppelin/contracts/utils/ReentrancyGuardTransient.sol";

import {CircuitPin, Pin} from "./CircuitPin.sol";
import {Decode} from "./Decode.sol";
import {IBeacon, ITapeOutProcessor} from "./ITapeOut.sol";
import {Observation} from "./Observation.sol";
import {PayoffCircuit} from "./PayoffCircuit.sol";
import {StampClaim} from "./StampClaim.sol";
import {DenomKind, Instrument, Source} from "./Types.sol";

/// @notice Everything a series is told at birth. One struct because thirteen constructor
///         parameters exhaust the stack.
struct SeriesInit {
    IERC20 collateral;
    Instrument ins;
    Pin pin;
    IBeacon beacon;
    bool frozen;
    address container;
    bytes32 instrumentHash;
    bytes32 termsDigest;
    string seniorName;
    string seniorSymbol;
    string juniorName;
    string juniorSymbol;
    uint8 decimals;
}

/// @notice Implemented by the factory, so a series can fetch its own parameters instead of
///         receiving them as constructor arguments.
/// @dev CREATE2 hashes the init code *including* appended constructor arguments, so a series
///      taking its terms as arguments could not have its address computed from the terms alone
///      -- you would need the exact encoding of every derived string as well. Fetching them in
///      the constructor keeps the creation code constant, which makes `predict` exact and cheap.
///      This is the pattern Uniswap v3 uses for pool addresses, for the same reason.
interface ISeriesInitProvider {
    function initParams() external view returns (SeriesInit memory);
}

/// @notice One isolated vault: one collateral token, one instrument, one settlement.
///
/// There is no owner, no pause, no upgrade path and no privileged withdrawal. The absence of an
/// emergency exit is deliberate rather than an omission: `redeem` is permanently open in every
/// phase, so one is never needed. See ARCHITECTURE.md sections 2.1, 2.5 and 8.
///
/// Collateral leaves this contract in exactly three ways, and all three burn claims first:
/// `claimSenior`, `claimJunior` and `redeem`. The only other transfer out is the author fee, and
/// it is taken from the deposit before any claim is minted against it.
contract StampSeries is ReentrancyGuardTransient {
    using SafeERC20 for IERC20;

    uint256 public constant ONE = PayoffCircuit.ONE;
    uint256 public constant BPS = 10_000;

    /// @notice How long a recorded observation can be replaced by a better-timed one.
    /// @dev An hour is ~3,600 X Layer blocks and comfortably longer than any observed reorg.
    ///      ASSUMPTION, recorded in ARCHITECTURE.md section 14.
    uint256 public constant CHALLENGE_WINDOW = 1 hours;

    enum Phase {
        Open,
        Settled
    }

    // ------------------------------------------------------------------ identity, set once

    IERC20 public immutable collateral;
    StampClaim public immutable senior;
    StampClaim public immutable junior;
    bytes32 public immutable instrumentHash;
    bytes32 public immutable termsDigest;
    address public immutable container;
    bool public immutable interpreterFrozen;
    uint256 public immutable claimScale;

    ITapeOutProcessor public immutable processor;
    IBeacon public immutable beacon;
    uint256 public immutable circuitId;

    uint64 public immutable observeAt;
    uint32 public immutable window;
    uint32 public immutable fallbackDelay;
    uint256 public immutable fallbackW;
    uint16 public immutable authorFeeBps;
    DenomKind public immutable denomKind;
    uint64 public immutable denomConst;
    uint8 public immutable denomSource;

    Pin internal pin;
    Source[] internal sources;

    // ------------------------------------------------------------------ settlement state

    Phase public phase;
    bool public settledByFallback;
    uint256 public w;
    uint64 public observedTs;
    uint64 public challengeUntil;
    /// @notice How far the **worst-placed** reading of the recorded observation was from the
    ///         instant that reading was appointed to, in seconds.
    /// @dev This is what `challenge` compares, not a distance to `observeAt`. With per-source
    ///      instants ([`Source.offset`]) a reading appointed 18 hours before settlement is 18
    ///      hours from `observeAt` and may still be perfectly placed, so comparing against the
    ///      settlement instant would measure the schedule rather than the settler's accuracy.
    ///      For a single-source instrument with a zero offset this is exactly
    ///      `|observedTs - observeAt|`, which is what the rule used to be.
    ///      Packs into the slot above at no cost.
    uint64 public observedDrift;
    bytes32 public observedProof;

    // ------------------------------------------------------------------ the offer book

    struct Offer {
        uint256 escrowed;
        uint256 askPerLeg;
        address quote;
    }

    mapping(address => Offer) public offers;

    // ------------------------------------------------------------------ events

    event Minted(address indexed by, address indexed seniorTo, address indexed juniorTo, uint256 amount, uint256 fee);
    event Redeemed(address indexed by, address indexed to, uint256 amount);
    event Offered(address indexed maker, uint256 amount, uint256 askPerLeg, address indexed quote);
    event Taken(address indexed maker, address indexed taker, uint256 amount, uint256 cost);
    event Cancelled(address indexed maker, uint256 amount);
    event Observed(address indexed by, uint256 w, uint64 observedTs, bytes32 proofHash);
    event SettledByFallback(address indexed by, uint256 w);
    event Claimed(address indexed by, address indexed to, bool isSenior, uint256 burned, uint256 paid);

    // ------------------------------------------------------------------ errors

    error ZeroAmount();
    error NotOpen();
    error TradingClosed();
    error NotSettled();
    error BadOffer();
    error OfferTermsDiffer();
    error NothingToTake();
    error NothingToCancel();
    error CostAboveLimit(uint256 cost, uint256 maxCost);
    error ZeroCost();
    error TooEarly();
    error PinBroken();
    error ObservationFaulted(uint256 index, uint8 fault);
    error CircuitFaulted(uint8 fault);
    error NotAnImprovement(uint64 offered, uint64 recorded);
    error ChallengeClosed();
    error ProofCountMismatch();

    constructor() {
        SeriesInit memory init = ISeriesInitProvider(msg.sender).initParams();
        collateral = init.collateral;
        processor = ITapeOutProcessor(init.ins.processor);
        circuitId = init.ins.circuitId;
        beacon = init.beacon;
        interpreterFrozen = init.frozen;
        container = init.container;
        instrumentHash = init.instrumentHash;
        termsDigest = init.termsDigest;
        claimScale = 10 ** init.decimals;

        observeAt = init.ins.observeAt;
        window = init.ins.window;
        fallbackDelay = init.ins.fallbackDelay;
        fallbackW = init.ins.fallbackW;
        authorFeeBps = init.ins.authorFeeBps;
        denomKind = init.ins.denomKind;
        denomConst = init.ins.denomConst;
        denomSource = init.ins.denomSource;

        pin = init.pin;
        for (uint256 i; i < init.ins.sources.length; ++i) {
            sources.push(init.ins.sources[i]);
        }

        senior = new StampClaim(init.seniorName, init.seniorSymbol, init.decimals);
        junior = new StampClaim(init.juniorName, init.juniorSymbol, init.decimals);
    }

    // ================================================================== creating a position

    /// @notice Positions can only be created or traded before the instrument observes.
    /// @dev One rule, and it closes a window that is easy to miss. From `observeAt` the price
    ///      exists, so the value of each leg is determined -- whether or not anyone has called
    ///      `observe` yet. An offer left resting past that instant would be a free option for
    ///      whoever noticed first, at a price the maker set while the outcome was still
    ///      uncertain. Minting is harmless after that point (a holder of both legs gets exactly
    ///      their deposit back) but it is closed too, so that the rule is one sentence rather
    ///      than two. `cancel`, `redeem` and the claims are deliberately NOT restricted.
    modifier whileTrading() {
        if (block.timestamp >= observeAt || phase != Phase.Open) revert TradingClosed();
        _;
    }

    /// @notice Mint both legs to one holder, with no offer.
    function mint(uint256 amount, address to) external nonReentrant whileTrading returns (uint256 net) {
        net = _pullAndMint(amount, to, to);
    }

    /// @notice Mint both legs and offer the junior leg at a fixed price in `quote`.
    /// @dev `open` then `cancel` is exactly `mint`, so this is strictly additive: the previous
    ///      design is the branch where nobody took the offer. ARCHITECTURE.md section 2.9.
    function open(uint256 amount, uint256 askPerLeg, IERC20 quote)
        external
        nonReentrant
        whileTrading
        returns (uint256 net)
    {
        if (askPerLeg == 0 || address(quote) == address(0)) revert BadOffer();
        // The collateral as the quote asset would let a maker sell to themselves through the
        // balance-delta accounting, and has no legitimate use.
        if (address(quote) == address(collateral)) revert BadOffer();

        Offer storage o = offers[msg.sender];
        if (o.escrowed != 0 && (o.askPerLeg != askPerLeg || o.quote != address(quote))) {
            revert OfferTermsDiffer(); // raise the size, or cancel first and repost
        }

        net = _pullAndMint(amount, msg.sender, address(this));
        o.escrowed += net;
        o.askPerLeg = askPerLeg;
        o.quote = address(quote);
        emit Offered(msg.sender, net, askPerLeg, address(quote));
    }

    /// @notice Buy part or all of a maker's offer. The quote asset moves maker <- taker
    ///         directly; this contract never holds it.
    function take(address maker, uint256 amount, uint256 maxCost)
        external
        nonReentrant
        whileTrading
        returns (uint256 cost)
    {
        Offer storage o = offers[maker];
        if (amount == 0 || amount > o.escrowed) revert NothingToTake();

        cost = Math.mulDiv(amount, o.askPerLeg, claimScale);
        if (cost == 0) revert ZeroCost(); // a dust fill cannot drain an offer for free
        if (cost > maxCost) revert CostAboveLimit(cost, maxCost);

        o.escrowed -= amount;
        IERC20(o.quote).safeTransferFrom(msg.sender, maker, cost);
        IERC20(address(junior)).safeTransfer(msg.sender, amount);
        emit Taken(maker, msg.sender, amount, cost);
    }

    /// @notice Withdraw unsold junior legs. The maker then holds a matched pair.
    function cancel(uint256 amount) external nonReentrant {
        Offer storage o = offers[msg.sender];
        if (amount == 0 || amount > o.escrowed) revert NothingToCancel();
        o.escrowed -= amount;
        IERC20(address(junior)).safeTransfer(msg.sender, amount);
        emit Cancelled(msg.sender, amount);
    }

    /// @notice Burn one of each and take back exactly `amount` of collateral.
    /// @dev Open in every phase, before and after settlement, forever. This is why no emergency
    ///      exit exists and why no privileged withdrawal is needed.
    function redeem(uint256 amount, address to) external nonReentrant {
        if (amount == 0) revert ZeroAmount();
        senior.burn(msg.sender, amount);
        junior.burn(msg.sender, amount);
        collateral.safeTransfer(to, amount);
        emit Redeemed(msg.sender, to, amount);
    }

    // ================================================================== settling

    /// @notice Record the split, from an observation the caller supplies. Permissionless.
    function observe(bytes[] calldata proofs) external nonReentrant {
        if (phase != Phase.Open) revert NotOpen();
        if (block.timestamp < observeAt) revert TooEarly();
        if (!CircuitPin.intact(pin, processor, beacon, circuitId)) revert PinBroken();

        (uint256 weight, uint64 ts, uint64 drift) = _evaluate(proofs);

        phase = Phase.Settled;
        w = weight;
        observedTs = ts;
        observedDrift = drift;
        challengeUntil = uint64(block.timestamp) + uint64(CHALLENGE_WINDOW);
        observedProof = keccak256(abi.encode(proofs));
        emit Observed(msg.sender, weight, ts, observedProof);
    }

    /// @notice Replace the recorded observation with one strictly closer to `observeAt`.
    /// @dev An arithmetic comparison with no tolerance and no judgement in it. A settler who
    ///      picks a worse-timed reading because it flatters them is replaced by anyone who picks
    ///      a better-timed one, and the equilibrium is the closest reading.
    function challenge(bytes[] calldata proofs) external nonReentrant {
        if (phase != Phase.Settled || settledByFallback) revert NotSettled();
        if (block.timestamp >= challengeUntil) revert ChallengeClosed();
        if (!CircuitPin.intact(pin, processor, beacon, circuitId)) revert PinBroken();

        (uint256 weight, uint64 ts, uint64 drift) = _evaluate(proofs);
        // Each reading is judged against the instant IT was appointed to, and the observation is
        // only replaced when its worst-placed reading is strictly better placed than the
        // recorded one's. An arithmetic comparison with no tolerance and no judgement in it.
        if (drift >= observedDrift) revert NotAnImprovement(ts, observedTs);

        w = weight;
        observedTs = ts;
        observedDrift = drift;
        challengeUntil = uint64(block.timestamp) + uint64(CHALLENGE_WINDOW);
        observedProof = keccak256(abi.encode(proofs));
        emit Observed(msg.sender, weight, ts, observedProof);
    }

    /// @notice Record the instrument's declared fallback weight. Permissionless, and only
    ///         reachable once no observation can still arrive in time.
    /// @dev This is the path taken when the pin is broken, when no valid observation exists, or
    ///      when nobody bothered. It needs no judgement, which is why there is no curator.
    function settleFallback() external nonReentrant {
        if (phase != Phase.Open) revert NotOpen();
        if (block.timestamp < uint256(observeAt) + fallbackDelay) revert TooEarly();

        phase = Phase.Settled;
        settledByFallback = true;
        w = fallbackW;
        challengeUntil = uint64(block.timestamp); // nothing to challenge
        emit SettledByFallback(msg.sender, fallbackW);
    }

    // ================================================================== claiming

    function claimSenior(uint256 amount, address to) external nonReentrant returns (uint256 paid) {
        paid = _claim(senior, w, amount, to, true);
    }

    function claimJunior(uint256 amount, address to) external nonReentrant returns (uint256 paid) {
        paid = _claim(junior, ONE - w, amount, to, false);
    }

    // ================================================================== views

    function isFinal() public view returns (bool) {
        return phase == Phase.Settled && block.timestamp >= challengeUntil;
    }

    function payouts() external view returns (uint256 seniorW, uint256 juniorW) {
        return (w, ONE - w);
    }

    function pinIntact() external view returns (bool) {
        return CircuitPin.intact(pin, processor, beacon, circuitId);
    }

    function thePin() external view returns (Pin memory) {
        return pin;
    }

    function sourceCount() external view returns (uint256) {
        return sources.length;
    }

    function sourceAt(uint256 i) external view returns (Source memory) {
        return sources[i];
    }

    // ================================================================== internals

    function _pullAndMint(uint256 amount, address seniorTo, address juniorTo) private returns (uint256 net) {
        if (amount == 0) revert ZeroAmount();

        uint256 before = collateral.balanceOf(address(this));
        collateral.safeTransferFrom(msg.sender, address(this), amount);
        // Mint the observed delta, not the requested amount, so invariant I-1 holds by
        // construction even against a fee-on-transfer collateral. Inherited from Aarka.
        uint256 received = collateral.balanceOf(address(this)) - before;

        uint256 fee;
        if (authorFeeBps != 0) {
            fee = (received * authorFeeBps) / BPS;
            address author = _authorOrZero();
            if (author == address(0) || author == address(this)) {
                fee = 0;
            } else if (fee != 0 && !_tryPay(author, fee)) {
                // The author could not be paid, so they are not paid, and the deposit proceeds.
                //
                // This is not politeness. `authorFeeBps` pays whoever holds the circuit NFT, the
                // NFT trades on TapeOut's own market, and the holder is therefore an address a
                // third party chooses. A `safeTransfer` here would let that third party brick
                // every deposit on every series using the circuit, permanently, by moving the
                // NFT to an address the collateral refuses to pay -- which needs no hostile
                // token, only USDC's or USDT's ordinary blocklist. Availability of the vault is
                // a property of this protocol; the author's revenue is not.
                //
                // The fee stays in the vault and backs the depositor's own claims, so the
                // incidence falls on the author rather than on the person depositing, and
                // `Minted.fee` reports zero so the skip is observable.
                fee = 0;
            }
        }

        net = received - fee;
        if (net == 0) revert ZeroAmount();
        senior.mint(seniorTo, net);
        junior.mint(juniorTo, net);
        emit Minted(msg.sender, seniorTo, juniorTo, net, fee);
    }

    function _claim(StampClaim claim, uint256 weight, uint256 amount, address to, bool isSenior)
        private
        returns (uint256 paid)
    {
        if (!isFinal()) revert NotSettled();
        if (amount == 0) revert ZeroAmount();
        paid = Math.mulDiv(amount, weight, ONE); // floored, always down
        claim.burn(msg.sender, amount);
        if (paid != 0) collateral.safeTransfer(to, paid);
        emit Claimed(msg.sender, to, isSenior, amount, paid);
    }

    /// @dev Read every declared source, pack the bits, run the circuit, and turn the numerator
    ///      into a weight. Reverts on a fault: a bad proof is the settler's error, and the
    ///      series stays open so a good proof -- or the fallback -- can still arrive.
    function _evaluate(bytes[] calldata proofs) private view returns (uint256 weight, uint64 ts, uint64 drift) {
        uint256 n = sources.length;
        if (proofs.length != n) revert ProofCountMismatch();

        Source[] memory srcs = new Source[](n);
        uint256[] memory values = new uint256[](n);
        for (uint256 i; i < n; ++i) {
            srcs[i] = sources[i];
            // Each source has its own appointed instant. For a single-observation instrument
            // every offset is zero and this is `observeAt`; for a declared path the offsets are
            // the path. Registration guarantees `observeAt + offset` is positive and not before
            // the instrument existed, so this cannot underflow.
            uint64 target = uint64(uint256(int256(uint256(observeAt)) + srcs[i].offset));
            (Observation.Reading memory r, Observation.Fault f) = Observation.read(srcs[i], proofs[i], target, window);
            if (f != Observation.Fault.None) revert ObservationFaulted(i, uint8(f));
            values[i] = r.value;
            // Attribute the observation to its worst-timed reading, measured against each
            // source's OWN instant, so a challenge improves whichever reading is furthest from
            // where it was supposed to be. With one source this is the old rule exactly.
            uint64 d = Observation.distance(r.timestamp, target);
            if (d >= drift || i == 0) {
                drift = d;
                ts = r.timestamp;
            }
        }

        bytes memory obs = Observation.pack(srcs, values, pin.nIn);
        (uint256 num, PayoffCircuit.Fault cf) = PayoffCircuit.readNumerator(processor, circuitId, pin, obs);
        if (cf != PayoffCircuit.Fault.None) revert CircuitFaulted(uint8(cf));

        uint256 den = denomKind == DenomKind.Constant ? uint256(denomConst) : values[denomSource];
        PayoffCircuit.Fault wf;
        (weight, wf) = PayoffCircuit.weigh(num, den);
        if (wf != PayoffCircuit.Fault.None) revert CircuitFaulted(uint8(wf));
    }

    /// @dev Pay the author without letting a failure fail the deposit. Mirrors SafeERC20's
    ///      success rule -- empty returndata, or a single word equal to one -- but reports
    ///      instead of reverting, and decodes raw so a dirty bool word cannot panic here.
    function _tryPay(address author, uint256 fee) private returns (bool) {
        (bool ok, bytes memory ret) = address(collateral).call(abi.encodeCall(IERC20.transfer, (author, fee)));
        if (!ok) return false;
        if (ret.length == 0) return true;
        if (ret.length < 32) return false;
        uint256 v;
        assembly {
            v := mload(add(ret, 32))
        }
        return v == 1;
    }

    /// @dev The circuit's current holder, or zero if the processor will not say. Strictly
    ///      decoded and non-reverting, so a hostile processor cannot block a deposit.
    function _authorOrZero() private view returns (address) {
        (bool ok, bytes memory ret) =
            address(processor).staticcall(abi.encodeCall(ITapeOutProcessor.ownerOf, (circuitId)));
        if (!ok) return address(0);
        (bool decoded, address a) = Decode.asAddress(ret);
        return decoded ? a : address(0);
    }
}
