// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {SeriesInit, StampSeries} from "./StampSeries.sol";

/// @notice Deploys series. Exists only because of EIP-170.
///
/// A contract that writes `new StampSeries{salt: ...}()` carries the series' entire creation code
/// inside its own runtime. With the registry, the validation rules and the string helpers beside
/// it, `StampFactory` came to **34,753 bytes** against the 24,576-byte limit, so it could not
/// have been deployed at all -- which `forge build --sizes` says plainly and a passing test suite
/// does not. Moving the `new` here leaves the factory at about 13 KB and this contract just under
/// the limit.
///
/// The alternative -- cloning one implementation per series through a minimal proxy -- was
/// rejected because the series keeps its terms in `immutable`s, and an immutable lives in the
/// implementation's code rather than the clone's. Every series would read the same terms. Keeping
/// a full deployment per series is what makes "the terms cannot be changed, there are no setters"
/// true rather than nearly true.
///
/// `deploy` is callable only by the factory that created this contract, so a rogue series cannot
/// be deployed at a chosen address with terms of its own and then pass itself off as one of ours.
contract SeriesDeployer {
    error OnlyFactory();
    error OnlyCreator();
    error AlreadyBound();
    error NotDeploying();

    /// @notice Whoever deployed this contract, and the only address that may bind its factory.
    address public immutable creator;

    /// @notice The one contract allowed to deploy series. Set once, and never again.
    /// @dev Storage rather than `immutable` because of EIP-3860. The factory cannot create this
    ///      contract in its own constructor -- that would put the factory's initcode at 55,990
    ///      against the 49,152 limit -- and this contract cannot create the factory either
    ///      without a circular import. So the two are deployed in order and bound once:
    ///
    ///        1. deploy SeriesDeployer
    ///        2. deploy StampFactory(tapeOut, opener, deployer)
    ///        3. deployer.bind(factory)       -- irreversible, and only the creator may call it
    ///
    ///      Between 1 and 3 nothing is exposed: `deploy` requires `msg.sender == factory`, and
    ///      while `factory` is zero no caller can satisfy that.
    address public factory;

    /// @notice `keccak256` of the series creation code, for CREATE2 address prediction.
    /// @dev Kept here rather than in the factory. `type(StampSeries).creationCode` forces the
    ///      whole creation code into whichever contract mentions it, and the factory mentioning
    ///      it in `predict` was 21 KB of the 33 KB that put the factory over EIP-170. This
    ///      contract already carries that code, so the hash is free here.
    bytes32 public immutable seriesCodeHash;

    /// @dev Held only for the duration of one `deploy`, and read back by the series'
    ///      constructor. ABI-encoded because the legacy pipeline cannot copy a struct with a
    ///      dynamic array to storage. It is the factory's own encoding, so decoding it is not
    ///      untrusted input.
    bytes private _pending;

    constructor() {
        creator = msg.sender;
        seriesCodeHash = keccak256(type(StampSeries).creationCode);
    }

    /// @notice Name the factory, once.
    function bind(address factory_) external {
        if (msg.sender != creator) revert OnlyCreator();
        if (factory != address(0)) revert AlreadyBound();
        if (factory_ == address(0)) revert OnlyFactory();
        factory = factory_;
    }

    function deploy(bytes32 salt, bytes calldata init) external returns (StampSeries series) {
        if (factory == address(0) || msg.sender != factory) revert OnlyFactory();
        _pending = init;
        series = new StampSeries{salt: salt}();
        delete _pending;
    }

    /// @notice The parameters of the series currently being deployed. Reverts at any other time.
    function initParams() external view returns (SeriesInit memory) {
        if (_pending.length == 0) revert NotDeploying();
        return abi.decode(_pending, (SeriesInit));
    }
}
