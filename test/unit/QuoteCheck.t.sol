// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";

import {StampLens} from "../../src/StampLens.sol";
import {MockToken} from "./Mocks.sol";

/// @dev Returns whatever raw bytes it is told to, so a return that `abi.encode` could never
///      produce can be tested. `vm.mockCall` ABI-encodes, so it cannot do this.
contract RawToken {
    mapping(bytes4 => bytes) public ret;
    mapping(bytes4 => bool) public fail;

    function set(bytes4 sel, bytes memory data) external {
        ret[sel] = data;
    }

    function setFail(bytes4 sel) external {
        fail[sel] = true;
    }

    fallback(bytes calldata data) external returns (bytes memory) {
        bytes4 sel = bytes4(data[:4]);
        require(!fail[sel], "nope");
        return ret[sel];
    }
}

/// @notice `StampLens.checkQuote`, against tokens that do not behave.
///
/// What this is for: section 14 item 9c. A taker is about to approve an ERC-20 that the **maker**
/// named, and the honest thing to tell them is the one thing a view can actually establish --
/// whether that address is a working ERC-20 at all. Fee-on-transfer is **not** in scope and
/// cannot be, which `test_aWellFormedTokenCanStillBeDishonest` records so nobody reads
/// `wellFormed` as a safety guarantee.
contract QuoteCheckTest is Test {
    StampLens lens;
    MockToken good;
    RawToken raw;

    bytes4 constant DECIMALS = bytes4(keccak256("decimals()"));
    bytes4 constant SYMBOL = bytes4(keccak256("symbol()"));
    bytes4 constant TOTAL_SUPPLY = bytes4(keccak256("totalSupply()"));
    bytes4 constant BALANCE_OF = bytes4(keccak256("balanceOf(address)"));

    function setUp() public {
        lens = new StampLens();
        good = new MockToken("USD Coin", "USDC", 6);
        raw = new RawToken();
        // a raw token that answers everything correctly, as the baseline to break
        raw.set(DECIMALS, abi.encode(uint256(6)));
        raw.set(SYMBOL, abi.encode(string("USDC")));
        raw.set(TOTAL_SUPPLY, abi.encode(uint256(1e18)));
        raw.set(BALANCE_OF, abi.encode(uint256(0)));
    }

    function test_aRealTokenIsWellFormed() public view {
        StampLens.QuoteCheck memory q = lens.checkQuote(address(good));
        assertTrue(q.hasCode);
        assertTrue(q.decimalsOk);
        assertTrue(q.symbolOk);
        assertTrue(q.totalSupplyOk);
        assertTrue(q.balanceOfOk);
        assertTrue(q.wellFormed);
        assertEq(q.decimals, 6);
        assertEq(q.symbol, "USDC");
    }

    function test_theRawBaselineIsAlsoWellFormed() public view {
        assertTrue(
            lens.checkQuote(address(raw)).wellFormed, "the baseline must pass, or the breakage tests prove nothing"
        );
    }

    /// @notice The commonest real mistake: a wrong-chain or mistyped address with no code.
    function test_anAddressWithNoCode() public view {
        StampLens.QuoteCheck memory q = lens.checkQuote(address(0xDEAD));
        assertFalse(q.hasCode);
        assertFalse(q.wellFormed);
        assertEq(q.decimals, 0, "and nothing is invented about it");
        assertEq(q.symbol, "");
    }

    function test_decimalsThatReverts() public {
        raw.setFail(DECIMALS);
        StampLens.QuoteCheck memory q = lens.checkQuote(address(raw));
        assertFalse(q.decimalsOk);
        assertFalse(q.wellFormed);
        assertTrue(q.symbolOk, "the other probes still run");
    }

    /// @dev 200 decimals would make `10**200` panic in the scaling path, which is why the series
    ///      bounds it at 77. The lens applies the same bound rather than reporting it as fine.
    function test_decimalsTooLargeToBeUsable() public {
        raw.set(DECIMALS, abi.encode(uint256(200)));
        StampLens.QuoteCheck memory q = lens.checkQuote(address(raw));
        assertFalse(q.decimalsOk, "200 is not a usable decimals()");
        assertFalse(q.wellFormed);
        assertEq(q.decimals, 0);
    }

    function test_decimalsOfTheWrongWidth() public {
        raw.set(DECIMALS, hex"06"); // one byte, not a word
        assertFalse(lens.checkQuote(address(raw)).decimalsOk);
    }

    function test_symbolWithAByteStringInsteadOfADynamicString() public {
        raw.set(SYMBOL, bytes(abi.encodePacked(bytes32("USDC")))); // the old MKR-style bytes32
        StampLens.QuoteCheck memory q = lens.checkQuote(address(raw));
        assertFalse(q.symbolOk, "a bytes32 symbol is not the ABI the offer path assumes");
        assertFalse(q.wellFormed);
        assertEq(q.symbol, "", "nothing is guessed");
    }

    function test_symbolWithALyingLengthWord() public {
        raw.set(SYMBOL, abi.encodePacked(uint256(32), uint256(type(uint256).max), bytes32("USDC")));
        StampLens.QuoteCheck memory q = lens.checkQuote(address(raw));
        assertFalse(q.symbolOk, "a length word larger than the payload must be refused, not trusted");
        assertFalse(q.wellFormed);
    }

    function test_symbolLongerThan32Bytes() public {
        raw.set(SYMBOL, abi.encode(string("a token with a very long symbol indeed, far past 32")));
        assertFalse(lens.checkQuote(address(raw)).symbolOk);
    }

    function test_emptySymbol() public {
        raw.set(SYMBOL, abi.encode(string("")));
        assertFalse(lens.checkQuote(address(raw)).symbolOk);
    }

    function test_totalSupplyThatReverts() public {
        raw.setFail(TOTAL_SUPPLY);
        StampLens.QuoteCheck memory q = lens.checkQuote(address(raw));
        assertFalse(q.totalSupplyOk);
        assertFalse(q.wellFormed);
    }

    function test_balanceOfThatReturnsNothing() public {
        raw.set(BALANCE_OF, hex"");
        StampLens.QuoteCheck memory q = lens.checkQuote(address(raw));
        assertFalse(q.balanceOfOk);
        assertFalse(q.wellFormed);
    }

    /// @notice The limit, stated as a test so it cannot be forgotten.
    /// @dev A fee-on-transfer token is a perfectly well-formed ERC-20. `wellFormed` says the
    ///      address is a working token, never that it is an honest one. F-16 stays accepted.
    function test_aWellFormedTokenCanStillBeDishonest() public view {
        assertTrue(lens.checkQuote(address(good)).wellFormed);
        // `good` could take a fee on every transfer and this call could not tell. Detecting that
        // needs a transfer, and no `view` can make one.
    }

    function test_checkQuoteNeverReverts(address token) public view {
        lens.checkQuote(token); // must not revert for any address, ever
    }
}
