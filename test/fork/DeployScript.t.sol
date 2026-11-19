// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {DeployXLayer} from "../../script/DeployXLayer.s.sol";
import {SeriesDeployer} from "../../src/SeriesDeployer.sol";
import {StampFactory} from "../../src/StampFactory.sol";
import {StampSeries} from "../../src/StampSeries.sol";

interface IFeed {
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
}

/// @notice The deployment script, run against a fork exactly as it will be run against mainnet.
///
/// A script that has only ever been read is a script that has never been tested. These run all
/// three phases in order, through `DeployXLayer.run()` with the same environment variables a
/// mainnet session would set, and check what each phase hands the next.
contract DeployScriptTest is Test {
    IERC20 constant BEM = IERC20(0x60e62Efa9405d6873C5deaBD4E6CC91c25363952);
    address constant BTC_USD = 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4;
    address constant WBTC = 0xEA034fb02eB1808C2cc3adbC15f447B93CbE08e1;

    DeployXLayer script;
    /// @dev `vm.startBroadcast()` inside the script cannot coexist with `vm.prank`, so the
    ///      transactions come from Foundry's default broadcast sender and that is what gets
    ///      funded. On mainnet this is whatever `--account` is passed.
    address deployerEoa = DEFAULT_SENDER;

    function setUp() public {
        vm.createSelectFork("xlayer");
        script = new DeployXLayer();
        vm.deal(deployerEoa, 1 ether);
        deal(address(BEM), deployerEoa, 1e10);
    }

    /// @notice Phase 1: create the processor, mint, tape out. The real sequence, scripted.
    function test_phase1_tapeout() public {
        (address processor, uint256 circuitId) = script.tapeoutPhase();
        assertTrue(processor.code.length > 0, "a processor exists");
        assertGt(circuitId, 0, "and a circuit was taped out onto it");
    }

    /// @notice Phase 2: the Stamp itself, and the bind the EIP-3860 split made necessary.
    function test_phase2_deploysAndBinds() public {
        (StampFactory factory, SeriesDeployer deployer) = script.stampPhase();
        assertEq(deployer.factory(), address(factory), "bound, and only to this factory");
        assertEq(address(factory.deployer()), address(deployer));
        vm.expectRevert(SeriesDeployer.AlreadyBound.selector);
        vm.prank(DEFAULT_SENDER);
        deployer.bind(address(0xBAD));
    }

    /// @notice All three in order, which is the only order that works, ending in a live series.
    function test_allThreePhasesInOrder() public {
        // --- phase 1
        (address processor, uint256 circuitId) = script.tapeoutPhase();

        // --- phase 2
        (StampFactory factory,) = script.stampPhase();
        assertEq(factory.deployer().factory(), address(factory), "phase 2 must leave them bound");

        // --- phase 3
        (,,, uint256 updatedAt,) = IFeed(BTC_USD).latestRoundData();
        vm.setEnv("PHASE", "series");
        vm.setEnv("FACTORY", vm.toString(address(factory)));
        vm.setEnv("PROCESSOR", vm.toString(processor));
        vm.setEnv("CIRCUIT_ID", vm.toString(circuitId));
        vm.setEnv("COLLATERAL", vm.toString(WBTC));
        vm.setEnv("OBSERVE_AT", vm.toString(block.timestamp + 7 days));
        StampSeries fromScript = script.seriesPhase();

        assertEq(factory.seriesCount(), 1, "a series exists");
        StampSeries series = StampSeries(factory.seriesAt(0));
        assertEq(address(series), address(fromScript), "and it is the one the script returned");
        assertEq(address(series.collateral()), WBTC);
        assertEq(address(series.processor()), processor);
        assertEq(series.circuitId(), circuitId);
        assertTrue(series.interpreterFrozen(), "the X Layer interpreter is ownerless");
        assertTrue(series.pinIntact());
        assertEq(uint256(series.senior().decimals()), uint256(8), "claims follow WBTC");
        assertEq(
            factory.predictFromHash(WBTC, series.instrumentHash()),
            address(series),
            "the address is predictable from the terms alone"
        );
        assertGt(updatedAt, 0, "the feed answered");
    }

    /// @notice The script refuses to run anywhere but X Layer, so a wrong --rpc-url cannot
    ///         quietly deploy a Stamp onto the wrong chain.
    /// @notice A wrong `--rpc-url` must not quietly deploy a Stamp onto another chain.
    function test_refusesTheWrongChain() public {
        vm.chainId(1);
        vm.expectRevert("X Layer only");
        script.runPhase("stamp");
    }

    function test_refusesAnUnknownPhase() public {
        vm.expectRevert("PHASE must be tapeout, stamp or series");
        script.runPhase("nonsense");
    }
}

