// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {ITapeOutFactory} from "../src/Instrument.sol";
import {PayoffCircuit} from "../src/PayoffCircuit.sol";
import {IContainerOpener, StampFactory} from "../src/StampFactory.sol";
import {StampDeploy} from "../src/StampDeploy.sol";
import {StampSeries} from "../src/StampSeries.sol";
import {DenomKind, Instrument, Source, SourceKind} from "../src/Types.sol";
import {
    MockBeacon,
    MockFeed,
    MockInterpreter,
    MockOpener,
    MockTapeOutFactory,
    MockToken,
    ProxyCode,
    RawDeploy
} from "../test/unit/Mocks.sol";

/// @notice Stands a complete Stamp up on a local node, so `tools/termsheet.py` can be run
///         against a real series over real RPC rather than against a fixture.
///
/// This is not the mainnet deployment (build-order step 8). It exists so the tool's chain-reading
/// path -- twenty hard-coded selectors, the ABI decoding of `sourceAt`, the pin layout -- is
/// exercised end to end before it is pointed at anything that holds value.
contract DeployLocal is Script {
    uint256 constant ONE = PayoffCircuit.ONE;

    function run() external {
        uint64 observeAt = uint64(block.timestamp + 7 days);

        vm.startBroadcast();
        MockToken collateral = new MockToken("NVIDIA xStock", "NVDAx", 18);
        MockFeed feed = new MockFeed();
        MockTapeOutFactory tapeOut = new MockTapeOutFactory();
        MockOpener opener = new MockOpener();
        MockInterpreter impl = new MockInterpreter(22_000, msg.sender, 24, 24, 0);
        MockBeacon beacon = new MockBeacon(address(impl));

        // A real deployment of the genuine beacon-proxy runtime, so `beaconFromCode` meets the
        // shape it will meet on X Layer. `vm.etch` would not survive a broadcast.
        address processor = address(new RawDeploy(ProxyCode.forBeacon(address(beacon))));
        tapeOut.setCPU(processor, true);
        (StampFactory factory,) =
            StampDeploy.deployStamp(ITapeOutFactory(address(tapeOut)), IContainerOpener(address(opener)));

        Source[] memory src = new Source[](1);
        src[0] = Source({
            kind: SourceKind.AggregatorV3,
            feedId: bytes32(0),
            feed: address(feed),
            bits: 24,
            expo: -2,
            cap: type(uint24).max,
            offset: 0
        });
        StampSeries series = factory.create(
            IERC20(address(collateral)),
            Instrument({
                processor: processor,
                circuitId: 16,
                sources: src,
                denomKind: DenomKind.Source,
                denomConst: 0,
                denomSource: 0,
                observeAt: observeAt,
                window: 3600,
                fallbackDelay: 3600 + 2 hours,
                fallbackW: ONE,
                authorFeeBps: 25
            })
        );
        vm.stopBroadcast();

        console.log("PROCESSOR", processor);
        console.log("SERIES", address(series));
        console.log("FACTORY", address(factory));
        console.log("COLLATERAL", address(collateral));
        console.log("FEED", address(feed));
        console.log("CONTAINER", series.container());
        console.log("OBSERVE_AT", observeAt);
        console.log("TERMS_DIGEST");
        console.logBytes32(series.termsDigest());
    }
}
