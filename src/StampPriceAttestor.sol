// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @title  StampPriceAttestor
/// @notice A first-party attestation oracle. **This is not a decentralised oracle, and it does
///         not pretend to be one.**
///
/// @dev    WHY THIS EXISTS, STATED BEFORE ANYTHING ELSE.
///
///         Stamp settles against whatever an instrument declares, because the oracle is a
///         property of the instrument and not of the protocol (ARCHITECTURE.md section 2.4).
///         Series 1-3 declare Chainlink push feeds and need no trust in us at all.
///
///         An equity instrument cannot do that on X Layer today. Every route was measured on
///         2026-11-25 and every one is closed:
///
///           Chainlink Data Streams     USD 150/month, no free tier
///           Chainlink Data Feeds       X Layer carries crypto and FX only, no equities
///           Chainlink Functions        no router on X Layer, and no LINK token either
///           Pyth contracts             not deployed on X Layer
///           Pyth Hermes signed updates 401 unauthorized
///           Wormhole core bridge       not on X Layer, so a VAA could not be verified anyway
///           RedStone gateway           403 Missing Authentication Token
///           Uniswap v4 TWAP on NVDAx   0.311 tokens across every pool
///
///         So an instrument on a tokenised equity must either not exist, or declare a source
///         somebody operates. This contract is that source, named for what it is.
///
///         WHAT YOU ARE TRUSTING. The publisher key can choose **which prices exist here**. It
///         cannot choose which one settles an instrument: Stamp lets anyone replace a settlement
///         with a reading closer to the declared instant, so a badly-placed round is replaceable
///         by any passer-by. That bound is real and it is the only one. The publisher could still
///         post a wrong price and, if nobody posts a better-placed one, that price settles.
///
///         WHAT IS GIVEN UP TO LIMIT IT.
///           - the publisher is immutable: no owner, no transfer, no pause, no upgrade
///           - rounds are append-only and never mutated
///           - a push that moves more than `maxDeviationBps` from the previous round reverts,
///             so a stolen key cannot post an absurd price without the trail showing a gap
///           - every round records the keccak256 of the raw off-chain responses it came from,
///             so a published price can be audited against its sources after the fact
///
///         The read surface is deliberately `AggregatorV3`-shaped so that Stamp needs no change
///         to consume it. That is the only reason for the shape; it implies no equivalence to a
///         Chainlink feed, and `description()` says so on chain where it cannot be edited out of
///         a screenshot.
contract StampPriceAttestor {
    /* ---- immutable configuration ------------------------------------------------------- */

    /// @notice The only address that may append a round. Immutable: there is no setter, no
    ///         owner, and no way to rotate it. A compromised key means this attestor is retired
    ///         and a new one is deployed, which is visible because its address changes and an
    ///         instrument's address is a function of the source it declared.
    /// @dev Lower-case on purpose, here and below. These are the names a reader of an
    ///      `AggregatorV3` feed expects, and `decimals()` in particular is called by
    ///      `Observation` by that exact selector — renaming it to satisfy a style lint would
    ///      make this contract unreadable by the thing it exists to be read by.
    // forge-lint: disable-start(screaming-snake-case-immutable)
    address public immutable publisher;

    /// @notice Price scaling, fixed at 8 to match the Chainlink convention Stamp already reads.
    uint8 public immutable decimals;

    /// @notice The largest move, in basis points, allowed between consecutive rounds.
    uint32 public immutable maxDeviationBps;
    // forge-lint: disable-end(screaming-snake-case-immutable)

    /// @notice Human-readable pair, e.g. "NVDA / USD". Always suffixed on `description()`.
    string private _pair;

    /* ---- append-only state ------------------------------------------------------------- */

    struct Round {
        int256 answer;
        uint64 updatedAt;
        /// @dev keccak256 of the raw off-chain payloads this price was derived from.
        bytes32 sourceHash;
    }

    /// @dev Round ids start at 1. Zero is "no round", which is what an unset mapping entry
    ///      already means, so a reader cannot confuse an empty slot for a real price of zero.
    mapping(uint80 => Round) private _rounds;

    /// @notice The highest round id appended so far. Zero before the first push.
    uint80 public latestRound;

    event Attested(uint80 indexed roundId, int256 answer, uint64 updatedAt, bytes32 sourceHash);

    error NotPublisher();
    error NonPositivePrice();
    error DeviationTooLarge(int256 previous, int256 attempted, uint32 maxBps);
    error TimestampNotMonotonic(uint64 previous, uint64 attempted);
    error TimestampInFuture(uint64 attempted);

    constructor(address publisher_, string memory pair_, uint32 maxDeviationBps_) {
        // A zero publisher would make the contract permanently unwritable, which is a silent
        // brick rather than a usable feed. Refuse it at construction where it is cheap to notice.
        require(publisher_ != address(0), "publisher is zero");
        require(bytes(pair_).length != 0, "pair is empty");
        require(maxDeviationBps_ != 0 && maxDeviationBps_ <= 10_000, "deviation out of range");
        publisher = publisher_;
        _pair = pair_;
        maxDeviationBps = maxDeviationBps_;
        decimals = 8;
    }

    /* ---- the write path ---------------------------------------------------------------- */

    /// @notice Append a price. Callable only by `publisher`, and only forward in time.
    /// @param answer     The price, scaled by 1e8.
    /// @param observedAt The instant the off-chain sources spoke for. NOT `block.timestamp`:
    ///                   Stamp matches a round against an instrument's declared observation
    ///                   instant, so the honest value is when the price was true, not when the
    ///                   transaction landed.
    /// @param sourceHash keccak256 over the raw responses used, so the round can be audited.
    function push(int256 answer, uint64 observedAt, bytes32 sourceHash) external returns (uint80 roundId) {
        if (msg.sender != publisher) revert NotPublisher();
        // Stamp refuses a non-positive answer at settlement anyway. Refusing it here means the
        // publisher finds out, rather than a holder finding out when the instrument settles.
        if (answer <= 0) revert NonPositivePrice();
        // A timestamp in the future would let a round claim an instant that has not happened,
        // which is the one thing a settler could use to pre-place a reading.
        if (observedAt > block.timestamp) revert TimestampInFuture(observedAt);

        uint80 previousId = latestRound;
        if (previousId != 0) {
            Round storage prev = _rounds[previousId];
            // Append-only means forward-only. Equal is refused too: two rounds at the same
            // instant would make "closest to the declared instant" ambiguous, and Stamp's
            // challenge rule resolves ties by nothing at all.
            if (observedAt <= prev.updatedAt) revert TimestampNotMonotonic(prev.updatedAt, observedAt);
            _requireWithinDeviation(prev.answer, answer);
        }

        roundId = previousId + 1;
        _rounds[roundId] = Round({answer: answer, updatedAt: observedAt, sourceHash: sourceHash});
        latestRound = roundId;
        emit Attested(roundId, answer, observedAt, sourceHash);
    }

    /// @dev `|attempted - previous| * 10_000 / previous <= maxDeviationBps`, computed without
    ///      division by a value that could be zero: `previous` is always positive because
    ///      `push` refuses a non-positive answer, so the first round cannot be zero either.
    function _requireWithinDeviation(int256 previous, int256 attempted) private view {
        // Both casts are safe, and the invariant that makes them safe is enforced one frame
        // up rather than assumed: `push` reverts on `answer <= 0` BEFORE calling this, and it
        // only ever stores an answer that passed the same check -- so `previous` is a value
        // that was itself positive when written, and `attempted` is positive right now.
        // Neither can carry the sign bit, so neither cast can wrap.
        // forge-lint: disable-start(unsafe-typecast)
        uint256 p = uint256(previous);
        uint256 a = uint256(attempted);
        // forge-lint: disable-end(unsafe-typecast)
        uint256 diff = a > p ? a - p : p - a;
        // Multiplication first, so a small move is not rounded to zero before comparison. `p` is
        // a price scaled by 1e8 and `diff` is bounded by it, so 1e4 * diff cannot overflow 256.
        if (diff * 10_000 > p * maxDeviationBps) {
            revert DeviationTooLarge(previous, attempted, maxDeviationBps);
        }
    }

    /* ---- the read path: AggregatorV3-shaped ------------------------------------------- */

    /// @notice Names itself honestly, on chain, where it cannot be edited out of a screenshot.
    function description() external view returns (string memory) {
        return string.concat(_pair, " (Stamp first-party attestation, NOT a decentralised oracle)");
    }

    function version() external pure returns (uint256) {
        return 1;
    }

    /// @notice A round that was never appended answers with zeros and does NOT revert.
    /// @dev    This matches what X Layer's live Chainlink BTC/USD feed actually does, which
    ///         ARCHITECTURE.md section 16.20 records being surprised by: `getRoundData` past the
    ///         head returns 160 bytes of zero rather than reverting. Stamp's `Observation._round`
    ///         is written against that behaviour and rejects the round on `updatedAt == 0`, so
    ///         reverting here would take a different path through the settlement code than the
    ///         one the test suite exercises. Matching the incumbent is the safer choice.
    function getRoundData(uint80 roundId_)
        public
        view
        returns (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound)
    {
        Round storage r = _rounds[roundId_];
        if (r.updatedAt == 0) return (0, 0, 0, 0, 0);
        return (roundId_, r.answer, r.updatedAt, r.updatedAt, roundId_);
    }

    function latestRoundData()
        external
        view
        returns (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound)
    {
        return getRoundData(latestRound);
    }

    /// @notice The audit trail for one round: what it said, when, and what it came from.
    function sourceHashOf(uint80 roundId_) external view returns (bytes32) {
        return _rounds[roundId_].sourceHash;
    }
}
