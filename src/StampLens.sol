// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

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

    struct Circuit {
        uint32 nIn;
        uint32 nOut;
        uint32 nLatch;
        uint32 nGates;
        bytes32 netlistHash;
        address implementation;
        uint256 netlistBytes;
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
            ? (h.seniorSupply * h.w) / ONE + (h.juniorSupply * (ONE - h.w)) / ONE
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
        (bool ok, bytes memory ret) = address(s.processor()).staticcall(
            abi.encodeCall(ITapeOutProcessor.netlist, (s.circuitId()))
        );
        if (ok) {
            (bool decoded,, uint256 len) = Decode.asBytesHash(ret);
            if (decoded) c.netlistBytes = len;
        }
    }

    /// @notice The raw netlist, so a reader can decode it themselves rather than take our word.
    function netlist(StampSeries s) external view returns (bytes memory) {
        return ITapeOutProcessor(address(s.processor())).netlist(s.circuitId());
    }

    /// @notice The payoff curve, evaluated by TapeOut's interpreter at `points` observations
    ///         evenly spaced over `[from, to]`.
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

    /// @dev One point of the curve, in its own frame to keep the loop's stack small.
    function _at(StampSeries s, Pin memory pin, Source[] memory srcs, uint256 x)
        private
        view
        returns (uint256 w, uint8 fault)
    {
        uint256[] memory values = new uint256[](srcs.length);
        for (uint256 j; j < values.length; ++j) {
            values[j] = x > srcs[j].cap ? srcs[j].cap : x; // every source sees the same point
        }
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
        cost = (amount * askPerLeg) / s.claimScale();
        takeable = cost != 0 && block.timestamp < s.observeAt() && uint8(s.phase()) == 0;
    }

    function _symbol(address token) private view returns (string memory) {
        (bool ok, bytes memory ret) = token.staticcall(abi.encodeCall(IERC20Metadata.symbol, ()));
        if (!ok || ret.length < 64) return "TOKEN";
        (bool valid,, uint256 len) = Decode.asBytesHash(ret);
        if (!valid || len == 0 || len > 32) return "TOKEN";
        bytes memory out = new bytes(len);
        for (uint256 i; i < len; ++i) {
            out[i] = ret[64 + i];
        }
        return string(out);
    }
}
