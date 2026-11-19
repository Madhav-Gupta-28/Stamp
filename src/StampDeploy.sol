// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {ITapeOutFactory} from "./Instrument.sol";
import {SeriesDeployer} from "./SeriesDeployer.sol";
import {IContainerOpener, StampFactory} from "./StampFactory.sol";

/// @notice The three steps that stand a Stamp up, written once.
///
/// `SeriesDeployer` and `StampFactory` cannot create each other. The factory creating the
/// deployer puts the factory's initcode at 55,990 against EIP-3860's 49,152, and the deployer
/// creating the factory needs a circular import. So they are deployed in order and bound once,
/// and this library is the only place that order is written -- the tests, the scripts and any
/// future deployment all use it, so none of them can get the order wrong independently.
///
/// Nothing is exposed between the steps: `SeriesDeployer.deploy` requires
/// `msg.sender == factory`, and while `factory` is zero no caller can satisfy that.
library StampDeploy {
    function deployStamp(ITapeOutFactory tapeOut, IContainerOpener opener)
        internal
        returns (StampFactory factory, SeriesDeployer deployer)
    {
        deployer = new SeriesDeployer();
        factory = new StampFactory(tapeOut, opener, deployer);
        deployer.bind(address(factory));
    }
}
