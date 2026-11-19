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
    error NotDeploying();

    address public immutable factory;

    /// @dev Held only for the duration of one `deploy`, and read back by the series'
    ///      constructor. ABI-encoded because the legacy pipeline cannot copy a struct with a
    ///      dynamic array to storage. It is the factory's own encoding, so decoding it is not
    ///      untrusted input.
    bytes private _pending;

    constructor() {
        factory = msg.sender;
    }

    function deploy(bytes32 salt, bytes calldata init) external returns (StampSeries series) {
        if (msg.sender != factory) revert OnlyFactory();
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
