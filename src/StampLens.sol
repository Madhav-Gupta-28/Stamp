// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";

import {CircuitPin, Pin} from "./CircuitPin.sol";
import {Decode} from "./Decode.sol";
import {IBeacon, ITapeOutProcessor} from "./ITapeOut.sol";
import {Observation} from "./Observation.sol";
import {PayoffCircuit} from "./PayoffCircuit.sol";
import {StampSeries} from "./StampSeries.sol";
import {DenomKind, Source} from "./Types.sol";

/// @notice Read-only aggregation, for a front end and for a stranger with a node and no wallet.
///
/// Everything here is a view. The point is that a buyer should be able to see what an instrument
/// does **without running our code and without trusting our site**: the payoff curve below is
/// not a model of the circuit, it is the circuit, evaluated by TapeOut's own interpreter at
/// whatever points the caller asks for.
///
/// That is also why the term sheet is not published anywhere
/// (ARCHITECTURE.md section 2.10). A page derived from these calls cannot disagree with the
/// chain, because there is nothing stored to disagree with it.
contract StampLens {
    struct Terms {
        address collateral;
        string collateralSymbol;
        uint8 decimals;
        address senior;
        address junior;
        address processor;
        uint256 circuitId;
        address container;
        bytes32 instrumentHash;
        bytes32 termsDigest;
        uint64 observeAt;
        uint32 window;
        uint32 fallbackDelay;
        uint256 fallbackW;
        uint16 authorFeeBps;
        uint8 denomKind;
        uint64 denomConst;
        uint8 denomSource;
    }

    struct Health {
        bool interpreterFrozen;
        bool pinIntact;
        uint8 phase;
        bool settledByFallback;
        bool isFinal;
        uint256 w;
        uint64 observedTs;
        uint64 challengeUntil;
        uint256 seniorSupply;
        uint256 juniorSupply;
        uint256 collateralHeld;
        bool solvent;
    }

    /// @notice What can honestly be said about a quote token from a `view`.
    /// @dev Deliberately modest. **Fee-on-transfer is not detectable from a view** -- finding it
    ///      out requires moving tokens, and no view can. F-16 therefore stays accepted: the maker
    ///      names the quote asset and the protocol takes no custody of it. What this does catch
    ///      is the much commoner case of a quote address that is not a well-formed ERC-20 at all
    ///      -- no code, a `decimals()` that will not answer, a `symbol()` of the wrong ABI shape
    ///      -- which is a typo or a wrong-chain address rather than an attack, and is worth
    ///      showing a taker before they approve anything.
    struct QuoteCheck {
        bool hasCode;
        bool decimalsOk;
        bool symbolOk;
        bool totalSupplyOk;
        bool balanceOfOk;
        uint8 decimals;
        string symbol;
        bool wellFormed; // every box above ticked
    }

    /// @notice Which source a multi-source curve varies, and over what.
    struct Sweep {
        uint256 vary;
        uint256 from;
        uint256 to;
        uint256 points;
    }

    struct Circuit {
        uint32 nIn;
        uint32 nOut;
        uint32 nLatch;
        uint32 nGates;
        bytes32 netlistHash;
        address implementation;
        uint256 netlistBytes;
    }

    /// @notice Probe a quote token for the shape the offer path assumes.
    function checkQuote(address token) public view returns (QuoteCheck memory q) {
        q.hasCode = token.code.length > 0;
        if (!q.hasCode) return q;

        (bool ok, bytes memory ret) = token.staticcall(abi.encodeCall(IERC20Metadata.decimals, ()));
        if (ok && ret.length == 32) {
            uint256 v;
            assembly {
                v := mload(add(ret, 32))
            }
            if (v <= 77) {
                q.decimalsOk = true;
                q.decimals = uint8(v);
            }
        }

        (q.symbolOk, q.symbol) = _trySymbol(token);

        (ok, ret) = token.staticcall(abi.encodeCall(IERC20.totalSupply, ()));
        q.totalSupplyOk = ok && ret.length == 32;

        (ok, ret) = token.staticcall(abi.encodeCall(IERC20.balanceOf, (address(this))));
        q.balanceOfOk = ok && ret.length == 32;

        q.wellFormed = q.decimalsOk && q.symbolOk && q.totalSupplyOk && q.balanceOfOk;
    }

    function terms(StampSeries s) public view returns (Terms memory t) {
        t.collateral = address(s.collateral());
        t.collateralSymbol = _symbol(t.collateral);
        t.decimals = s.senior().decimals();
        t.senior = address(s.senior());
        t.junior = address(s.junior());
        t.processor = address(s.processor());
        t.circuitId = s.circuitId();
        t.container = s.container();
        t.instrumentHash = s.instrumentHash();
        t.termsDigest = s.termsDigest();
        t.observeAt = s.observeAt();
        t.window = s.window();
        t.fallbackDelay = s.fallbackDelay();
        t.fallbackW = s.fallbackW();
        t.authorFeeBps = s.authorFeeBps();
        t.denomKind = uint8(s.denomKind());
        t.denomConst = s.denomConst();
        t.denomSource = s.denomSource();
    }

    function health(StampSeries s) public view returns (Health memory h) {
        h.interpreterFrozen = s.interpreterFrozen();
        h.pinIntact = s.pinIntact();
        h.phase = uint8(s.phase());
        h.settledByFallback = s.settledByFallback();
        h.isFinal = s.isFinal();
        h.w = s.w();
        h.observedTs = s.observedTs();
        h.challengeUntil = s.challengeUntil();
        h.seniorSupply = s.senior().totalSupply();
        h.juniorSupply = s.junior().totalSupply();
        h.collateralHeld = IERC20Metadata(address(s.collateral())).balanceOf(address(s));

        // The bound of ARCHITECTURE.md section 8.2, computed live so anyone can check it.
        uint256 ONE = s.ONE();
        uint256 owed = h.phase == 1
            // `mulDiv`, not `*` then `/`, because that is what `StampSeries._claim` uses. A
            // lens that overflows where the vault does not would refuse to describe a position
            // the vault can settle, and section 5.9's claim is that this cannot disagree with
            // the chain.
            ? Math.mulDiv(h.seniorSupply, h.w, ONE) + Math.mulDiv(h.juniorSupply, ONE - h.w, ONE)
            : (h.seniorSupply < h.juniorSupply ? h.seniorSupply : h.juniorSupply);
        h.solvent = h.collateralHeld >= owed;
    }

    function circuit(StampSeries s) public view returns (Circuit memory c) {
        Pin memory p = s.thePin();
        c.nIn = p.nIn;
        c.nOut = p.nOut;
        c.nLatch = p.nLatch;
        c.nGates = p.nGates;
        c.netlistHash = p.netlistHash;
        c.implementation = p.implementation;
        (bool ok, bytes memory ret) =
            address(s.processor()).staticcall(abi.encodeCall(ITapeOutProcessor.netlist, (s.circuitId())));
        if (ok) {
            (bool decoded,, uint256 len) = Decode.asBytesHash(ret);
            if (decoded) c.netlistBytes = len;
        }
    }

    /// @notice The raw netlist, so a reader can decode it themselves rather than take our word.
    function netlist(StampSeries s) external view returns (bytes memory) {
        return ITapeOutProcessor(address(s.processor())).netlist(s.circuitId());
    }

    /// @notice The payoff curve along the diagonal: every source is moved together.
    /// @dev For a **single-source** instrument -- the collar, the digital -- this is the payoff,
    ///      full stop. For a multi-source instrument it is one slice through a surface of more
    ///      than one dimension, the slice where all observations are equal, and that is usually
    ///      not the interesting one: on `minof2` it is flat at `ONE`, because `min(x, x) / x` is
    ///      1 everywhere. Use `payoffCurveWith` to hold the other sources still and vary one.
    /// @dev Not a model. Each point is the circuit's own answer, put through the same
    ///      `min(num, den)·ONE/den` the vault uses, so what a reader plots is what will settle.
    ///      A view, so a node will run it with a generous gas cap; at ~300k gas per point, a
    ///      hundred points is comfortable. `faults[i]` is non-zero where the circuit refused.
    function payoffCurve(StampSeries s, uint256 from, uint256 to, uint256 points)
        external
        view
        returns (uint256[] memory xs, uint256[] memory ws, uint8[] memory faults)
    {
        require(points > 0 && points <= 512, "points");
        require(to >= from, "range");
        xs = new uint256[](points);
        ws = new uint256[](points);
        faults = new uint8[](points);

        Pin memory pin = s.thePin();
        Source[] memory srcs = new Source[](s.sourceCount());
        for (uint256 i; i < srcs.length; ++i) {
            srcs[i] = s.sourceAt(i);
        }
        uint256 step = points == 1 ? 0 : (to - from) / (points - 1);

        for (uint256 i; i < points; ++i) {
            uint256 x = points == 1 ? from : from + step * i;
            xs[i] = x;
            (ws[i], faults[i]) = _at(s, pin, srcs, x);
        }
    }

    /// @notice The payoff curve in one source, with the others held at stated values.
    /// @dev The honest reading of a multi-source instrument. `values` must have one entry per
    ///      source; the entry at `vary` is ignored and swept over `[from, to]` instead. What
    ///      comes back is still TapeOut's interpreter answering, not a model of it.
    /// @param q which source to vary, over what range, at how many points.
    function payoffCurveWith(StampSeries s, uint256[] calldata values, Sweep calldata q)
        external
        view
        returns (uint256[] memory xs, uint256[] memory ws, uint8[] memory faults)
    {
        require(q.points > 0 && q.points <= 512, "points");
        require(q.to >= q.from, "range");
        require(values.length == s.sourceCount(), "values");
        require(q.vary < values.length, "vary");

        xs = new uint256[](q.points);
        ws = new uint256[](q.points);
        faults = new uint8[](q.points);

        Pin memory pin = s.thePin();
        Source[] memory srcs = new Source[](values.length);
        for (uint256 i; i < srcs.length; ++i) {
            srcs[i] = s.sourceAt(i);
        }
        uint256 step = q.points == 1 ? 0 : (q.to - q.from) / (q.points - 1);

        for (uint256 i; i < q.points; ++i) {
            uint256[] memory v = _sweep(srcs, values, q.vary, q.from + step * i);
            xs[i] = v[q.vary];
            (ws[i], faults[i]) = _atValues(s, pin, srcs, v);
        }
    }

    /// @dev `values` with the entry at `vary` replaced by `x`, every entry clamped to its source's
    ///      declared cap exactly as `Observation.read` would clamp it.
    function _sweep(Source[] memory srcs, uint256[] calldata values, uint256 vary, uint256 x)
        private
        pure
        returns (uint256[] memory v)
    {
        v = new uint256[](srcs.length);
        for (uint256 j; j < v.length; ++j) {
            uint256 raw = j == vary ? x : values[j];
            v[j] = raw > srcs[j].cap ? srcs[j].cap : raw;
        }
    }

    /// @dev One point of the curve, in its own frame to keep the loop's stack small.
    function _at(StampSeries s, Pin memory pin, Source[] memory srcs, uint256 x)
        private
        view
        returns (uint256 w, uint8 fault)
    {
        uint256[] memory values = new uint256[](srcs.length);
        for (uint256 j; j < values.length; ++j) {
            values[j] = x > srcs[j].cap ? srcs[j].cap : x; // the diagonal: one point, every source
        }
        return _atValues(s, pin, srcs, values);
    }

    /// @dev The single evaluation path both curves use, so they cannot disagree.
    function _atValues(StampSeries s, Pin memory pin, Source[] memory srcs, uint256[] memory values)
        private
        view
        returns (uint256 w, uint8 fault)
    {
        bytes memory obs = Observation.pack(srcs, values, pin.nIn);

        (uint256 num, PayoffCircuit.Fault f) =
            PayoffCircuit.readNumerator(ITapeOutProcessor(address(s.processor())), s.circuitId(), pin, obs);
        if (f != PayoffCircuit.Fault.None) return (0, uint8(f) + 100);

        uint256 den = s.denomKind() == DenomKind.Constant ? uint256(s.denomConst()) : values[s.denomSource()];
        PayoffCircuit.Fault wf;
        (w, wf) = PayoffCircuit.weigh(num, den);
        if (wf != PayoffCircuit.Fault.None) return (0, uint8(wf));
    }

    /// @notice One maker's resting offer, and what taking `amount` of it would cost.
    function offer(StampSeries s, address maker, uint256 amount)
        external
        view
        returns (uint256 escrowed, uint256 askPerLeg, address quote, uint256 cost, bool takeable)
    {
        (escrowed, askPerLeg, quote) = s.offers(maker);
        if (escrowed == 0 || amount == 0 || amount > escrowed) return (escrowed, askPerLeg, quote, 0, false);
        // Identical arithmetic to `StampSeries.take`, down to the rounding and the overflow
        // behaviour, so a quote here is the cost there.
        cost = Math.mulDiv(amount, askPerLeg, s.claimScale());
        takeable = cost != 0 && block.timestamp < s.observeAt() && uint8(s.phase()) == 0;
    }

    /// @notice The offer, plus what can be said about the asset the taker would be paying in.
    /// @dev A taker should see this before approving anything. `quoteCheck.wellFormed == false`
    ///      means the maker named something that is not a working ERC-20, which is worth refusing
    ///      over; it does **not** mean the token is honest when true ([§14 item 9c]).
    function offerWithQuote(StampSeries s, address maker, uint256 amount)
        external
        view
        returns (uint256 escrowed, uint256 askPerLeg, address quote, uint256 cost, bool takeable, QuoteCheck memory q)
    {
        (escrowed, askPerLeg, quote) = s.offers(maker);
        if (escrowed != 0 && amount != 0 && amount <= escrowed) {
            cost = Math.mulDiv(amount, askPerLeg, s.claimScale());
            takeable = cost != 0 && block.timestamp < s.observeAt() && uint8(s.phase()) == 0;
        }
        if (quote != address(0)) q = checkQuote(quote);
    }

    function _symbol(address token) private view returns (string memory) {
        (bool ok, string memory sym) = _trySymbol(token);
        return ok ? sym : "TOKEN";
    }

    /// @dev Strict: the return must be exactly one dynamic `string` of 1..32 bytes. Anything
    ///      else is reported as a failure rather than guessed at.
    function _trySymbol(address token) private view returns (bool, string memory) {
        (bool ok, bytes memory ret) = token.staticcall(abi.encodeCall(IERC20Metadata.symbol, ()));
        if (!ok || ret.length < 64) return (false, "");
        (bool valid,, uint256 len) = Decode.asBytesHash(ret);
        if (!valid || len == 0 || len > 32) return (false, "");
        bytes memory out = new bytes(len);
        for (uint256 i; i < len; ++i) {
            out[i] = ret[64 + i];
        }
        return (true, string(out));
    }
}
