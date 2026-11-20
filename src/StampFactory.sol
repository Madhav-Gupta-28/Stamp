// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";

import {CircuitPin, Pin} from "./CircuitPin.sol";
import {Decode} from "./Decode.sol";
import {IBeacon} from "./ITapeOut.sol";
import {Instruments, ITapeOutFactory} from "./Instrument.sol";
import {SeriesDeployer} from "./SeriesDeployer.sol";
import {SeriesInit, StampSeries} from "./StampSeries.sol";
import {StampTerms} from "./StampTerms.sol";
import {Instrument} from "./Types.sol";

interface IContainerOpener {
    function accountOf(address circuits, uint256 tokenId) external view returns (address);
}

/// @notice Creates series. Has no owner, no asset registry, no instrument registry and no
///         approval step: anyone may create a series over any ERC-20 and any conforming circuit.
///
/// This is the point at which Stamp stops being an app, and it is only safe because of what a
/// series can do rather than because of who is allowed to make one. A bad instrument cannot
/// reach anyone who did not choose it: series are isolated, the circuit is reached only by
/// STATICCALL, and the conservation envelope bounds the worst case to a misallocation between
/// the two claim classes of that one series. ARCHITECTURE.md sections 2.1 and 10.
contract StampFactory {
    /// @dev No real token reports more than 18 decimals, and `10 ** decimals` must not overflow.
    uint8 public constant MAX_COLLATERAL_DECIMALS = 36;

    /// @notice TapeOut's own processor factory, used for `isCPU`. Immutable, and not ours.
    ITapeOutFactory public immutable tapeOut;
    /// @notice TapeOut's container opener, used to derive a circuit's DeWEB container address.
    IContainerOpener public immutable opener;
    /// @notice The contract that actually deploys series, and therefore the CREATE2 deployer
    ///         whose address `predict` uses. See the note on `SeriesDeployer`.
    SeriesDeployer public immutable deployer;

    /// @notice instrumentHash => collateral => series. Append-only; nothing is ever removed.
    mapping(bytes32 => mapping(address => address)) public seriesOf;
    address[] internal _allSeries;

    event SeriesCreated(
        address indexed series,
        address indexed collateral,
        bytes32 indexed instrumentHash,
        address processor,
        uint256 circuitId,
        address container,
        bool interpreterFrozen,
        bytes32 termsDigest
    );

    error AlreadyExists(address series);
    error SequentialNotYetSupported(uint32 nLatch);
    error CollateralNotAToken(address collateral);
    error CollateralDecimalsUnusable(uint256 decimals);

    /// @param deployer_ A `SeriesDeployer` this factory will then be bound to. See the note on
    ///        `SeriesDeployer.factory` for why the two are deployed separately and in what order.
    constructor(ITapeOutFactory tapeOut_, IContainerOpener opener_, SeriesDeployer deployer_) {
        tapeOut = tapeOut_;
        opener = opener_;
        deployer = deployer_;
    }

    /// @notice Validate an instrument's terms, snapshot its circuit, and deploy its series.
    /// @dev Deterministic: the same terms over the same collateral are always the same address,
    ///      because a series *is* its terms.
    function create(IERC20 collateral, Instrument calldata ins) external returns (StampSeries series) {
        SeriesInit memory init = _prepare(collateral, ins);

        address existing = seriesOf[init.instrumentHash][address(collateral)];
        if (existing != address(0)) revert AlreadyExists(existing);

        series = deployer.deploy(_salt(address(collateral), init.instrumentHash), abi.encode(init));

        seriesOf[init.instrumentHash][address(collateral)] = address(series);
        _allSeries.push(address(series));

        emit SeriesCreated(
            address(series),
            address(collateral),
            init.instrumentHash,
            ins.processor,
            ins.circuitId,
            init.container,
            init.frozen,
            init.termsDigest
        );
    }

    /// @dev Validation and derivation, in its own frame so that `create` has stack to spare.
    function _prepare(IERC20 collateral, Instrument calldata ins) private view returns (SeriesInit memory init) {
        (Pin memory pin, IBeacon beacon, bool frozen) = Instruments.validate(ins, tapeOut);

        // A design boundary, not a missing feature. A latch buys memory across an UNBOUNDED
        // sequence of inputs, so a latched circuit has to be stepped as the price moves --
        // which means something has to be watching the price, which is the keeper
        // ARCHITECTURE.md section 4.5 exists to refuse.
        //
        // The path-dependent instruments do not need one. An instrument's observation dates are
        // terms, terms are immutable, and over a finite set of named moments a barrier, an
        // average, a range count or an unrolled state machine is a pure function of the readings
        // at those moments. `Source.offset` declares the schedule and the circuit stays
        // combinational -- see section 6.6, and `test/fork/BarrierPath.t.sol` for a barrier
        // settling on a real four-point path with nLatch == 0.
        //
        // What is refused here is therefore only genuinely unbounded history, which this
        // protocol will not support because it cannot without a keeper.
        if (pin.nLatch != 0) revert SequentialNotYetSupported(pin.nLatch);

        bytes32 ih = Instruments.hash(ins);
        uint8 dec = _decimalsOf(address(collateral));
        string memory sym = _symbolOf(address(collateral));
        string memory tag = _tag(ih);

        init = SeriesInit({
            collateral: collateral,
            ins: ins,
            pin: pin,
            beacon: beacon,
            frozen: frozen,
            container: _containerOf(ins.processor, ins.circuitId),
            instrumentHash: ih,
            termsDigest: StampTerms.digest(ins, address(collateral), pin.netlistHash),
            seniorName: string.concat("Stamp floor ", sym, " ", tag),
            seniorSymbol: string.concat("f", sym, "-", tag),
            juniorName: string.concat("Stamp upside ", sym, " ", tag),
            juniorSymbol: string.concat("u", sym, "-", tag),
            decimals: dec
        });
    }

    function seriesCount() external view returns (uint256) {
        return _allSeries.length;
    }

    function seriesAt(uint256 i) external view returns (address) {
        return _allSeries[i];
    }

    /// @notice The address a series will have, before it exists.
    function predict(address collateral, Instrument calldata ins) external view returns (address) {
        return predictFromHash(collateral, Instruments.hash(ins));
    }

    function predictFromHash(address collateral, bytes32 instrumentHash) public view returns (address) {
        return address(
            uint160(
                uint256(
                    keccak256(
                        abi.encodePacked(
                            bytes1(0xff),
                            address(deployer),
                            _salt(collateral, instrumentHash),
                            deployer.seriesCodeHash()
                        )
                    )
                )
            )
        );
    }

    // ------------------------------------------------------------------ internals

    function _salt(address collateral, bytes32 instrumentHash) private pure returns (bytes32) {
        return keccak256(abi.encode(collateral, instrumentHash));
    }

    /// @dev The first eight hex characters of the instrument hash. Not a human-readable label,
    ///      because a label is a claim the protocol cannot verify.
    function _tag(bytes32 ih) private pure returns (string memory) {
        bytes memory hex_ = "0123456789abcdef";
        bytes memory out = new bytes(8);
        for (uint256 i; i < 4; ++i) {
            out[i * 2] = hex_[uint8(ih[i]) >> 4];
            out[i * 2 + 1] = hex_[uint8(ih[i]) & 0x0f];
        }
        return string(out);
    }

    /// @dev `decimals()` is optional in ERC-20. A token that will not answer is not usable as
    ///      collateral here, because the claim tokens have to match it one for one.
    /// @dev The circuit's DeWEB container, or zero if the opener will not say.
    ///
    /// `container` is **metadata**: it is stored on the series and read back by the lens, and no
    /// settlement, claim or accounting path touches it. A plain `opener.accountOf(...)` therefore
    /// put a third party on the protocol's critical path for a decorative field -- and `opener`
    /// is `immutable`, so an opener that began reverting would have stopped **every** new series
    /// on this factory, permanently.
    ///
    /// `StampSeries` already refuses that trade twice, in `_authorOrZero` and `_tryPay`: fetch
    /// with a raw call, decode strictly, and let a broken counterparty degrade the feature
    /// instead of blocking the vault. This is the same rule applied one contract up. Covered by
    /// `test/unit/OpenerDependency.t.sol`, which fails against the plain call.
    function _containerOf(address processor, uint256 circuitId) private view returns (address) {
        (bool ok, bytes memory ret) =
            address(opener).staticcall(abi.encodeCall(IContainerOpener.accountOf, (processor, circuitId)));
        if (!ok) return address(0);
        (bool decoded, address a) = Decode.asAddress(ret);
        return decoded ? a : address(0);
    }

    function _decimalsOf(address token) private view returns (uint8) {
        (bool ok, bytes memory ret) = token.staticcall(abi.encodeCall(IERC20Metadata.decimals, ()));
        if (!ok) revert CollateralNotAToken(token);
        (bool decoded, uint8 d) = Decode.asUint8(ret);
        if (!decoded) revert CollateralNotAToken(token);
        // `claimScale` is `10 ** decimals`, and 10**78 overflows a uint256. No real token
        // reports more than 18; 36 is generous and keeps the exponentiation safe.
        if (d > MAX_COLLATERAL_DECIMALS) revert CollateralDecimalsUnusable(d);
        return d;
    }

    /// @dev `symbol()` is cosmetic, so a token that will not answer gets a placeholder rather
    ///      than a refusal.
    function _symbolOf(address token) private view returns (string memory) {
        (bool ok, bytes memory ret) = token.staticcall(abi.encodeCall(IERC20Metadata.symbol, ()));
        if (!ok || ret.length < 64) return "TOKEN";
        (bool valid, bytes32 h, uint256 len) = Decode.asBytesHash(ret);
        if (!valid || len == 0 || len > 16) return "TOKEN";
        h; // the hash is not needed, only the validation that the encoding is faithful
        bytes memory out = new bytes(len);
        for (uint256 i; i < len; ++i) {
            out[i] = ret[64 + i];
        }
        return string(out);
    }
}
