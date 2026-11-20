// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {stdJson} from "forge-std/StdJson.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

interface ITransistors {
    function mint(uint256 id, uint256 amount) external payable;
    function balanceOf(address, uint256) external view returns (uint256);
    function protocolFee() external view returns (uint256);
    function mintPrice() external view returns (uint256);
    function paymentToken() external view returns (address);
}

interface IProcessorFull {
    function tapeout(bytes memory, uint32, uint32) external payable returns (uint256);
    function transistors() external view returns (address);
    function TAPEOUT_FEE() external view returns (uint256);
    function owner() external view returns (address);
    function nextId() external view returns (uint256);
}

/// @notice Can a circuit be taped out WITHOUT creating our own processor?
///
/// Creating a processor costs 0.10 BEM, which has to be bought, and buying it means a swap on a
/// chain where BEM's only venue is a Uniswap v4 pool -- the riskiest transaction in the whole
/// session. If an existing processor will accept a tape-out from a stranger, and its transistors
/// are priced in OKB rather than BEM, the swap disappears and so does the risk.
///
/// Cerebr's processor is the reference processor every fork test in this repo already uses.
contract CheapCircuitTest is Test {
    using stdJson for string;

    address constant CEREBR = 0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF;
    IERC20 constant BEM = IERC20(0x60e62Efa9405d6873C5deaBD4E6CC91c25363952);

    address stranger = makeAddr("stranger");

    function setUp() public {
        vm.createSelectFork("xlayer");
        vm.deal(stranger, 1 ether);
    }

    function test_whatCerebrsTransistorsCost() public {
        ITransistors tr = ITransistors(IProcessorFull(CEREBR).transistors());
        emit log_named_uint("mintPrice  ", tr.mintPrice());
        emit log_named_uint("protocolFee", tr.protocolFee());
        emit log_named_address("transistors", address(tr));
        (bool ok, bytes memory ret) = address(tr).staticcall(abi.encodeWithSignature("paymentToken()"));
        emit log_named_string("has paymentToken()", ok ? "yes" : "no");
        if (ok && ret.length == 32) emit log_named_address("paymentToken", abi.decode(ret, (address)));

        (bool ok2, bytes memory r2) = CEREBR.staticcall(abi.encodeWithSignature("owner()"));
        if (ok2 && r2.length == 32) emit log_named_address("processor owner", abi.decode(r2, (address)));
    }

    /// @notice Mint 112 transistors on Cerebr as a stranger, paying in whatever it wants, and
    ///         report the cost in both OKB and BEM.
    function test_canAStrangerMintCerebrTransistors() public {
        ITransistors tr = ITransistors(IProcessorFull(CEREBR).transistors());
        uint256 okb0 = stranger.balance;
        deal(address(BEM), stranger, 100e8);
        uint256 bem0 = BEM.balanceOf(stranger);

        vm.startPrank(stranger, stranger);
        BEM.approve(address(tr), type(uint256).max);
        uint256 price = tr.mintPrice() * 112 + tr.protocolFee();
        (bool ok, bytes memory why) =
            address(tr).call{value: price}(abi.encodeWithSignature("mint(uint256,uint256)", 0, 112));
        vm.stopPrank();

        emit log_named_string("mint succeeded", ok ? "yes" : "no");
        if (!ok) {
            emit log_named_uint("value sent, wei", price);
            emit log_named_bytes("revert data", why);
            // try with a much larger value, in case the price formula is different
            vm.startPrank(stranger, stranger);
            vm.deal(stranger, 100 ether);
            (bool ok2, bytes memory why2) =
                address(tr).call{value: 1 ether}(abi.encodeWithSignature("mint(uint256,uint256)", 0, 112));
            vm.stopPrank();
            emit log_named_string("with 1 OKB", ok2 ? "SUCCEEDED" : "still failed");
            if (!ok2) emit log_named_bytes("revert data 2", why2);
            else emit log_named_uint("transistors now", tr.balanceOf(stranger, 0));
            return;
        }
        emit log_named_uint("transistors held", tr.balanceOf(stranger, 0));
        emit log_named_uint("OKB spent, wei  ", okb0 - stranger.balance);
        emit log_named_uint("BEM spent, units", bem0 - BEM.balanceOf(stranger));
    }

    /// @notice And will Cerebr accept a tape-out from a stranger at all?
    function test_canAStrangerTapeOutOnCerebr() public {
        ITransistors tr = ITransistors(IProcessorFull(CEREBR).transistors());
        deal(address(BEM), stranger, 100e8);

        vm.startPrank(stranger, stranger);
        BEM.approve(address(tr), type(uint256).max);
        (bool minted,) = address(tr).call{value: tr.mintPrice() * 200 + tr.protocolFee()}(
            abi.encodeWithSignature("mint(uint256,uint256)", 0, 200)
        );
        emit log_named_string("minted", minted ? "yes" : "no");

        string memory json = vm.readFile("tools/collar_btc_vectors.json");
        uint256 fee = IProcessorFull(CEREBR).TAPEOUT_FEE();
        (bool ok, bytes memory ret) = CEREBR.call{value: fee}(
            abi.encodeWithSignature("tapeout(bytes,uint32,uint32)", json.readBytes(".netlist"), 24, 24)
        );
        vm.stopPrank();

        emit log_named_string("tapeout by a stranger", ok ? "ALLOWED" : "REFUSED");
        if (ok) {
            emit log_named_uint("circuitId", abi.decode(ret, (uint256)));
        } else if (ret.length > 4) {
            emit log_named_bytes("refusal", ret);
        }
    }
}
