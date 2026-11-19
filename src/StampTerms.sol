// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {DenomKind, Instrument, Source} from "./Types.sol";

/// @notice The canonical encoding of an instrument's terms, and its digest.
///
/// A series records `sha256(canonical(...))` at creation. `tools/termsheet.py` renders a
/// human-readable term sheet from the same terms and publishes it to the circuit's DeWEB
/// container, where `SiteRegistry` stores a SHA-256 per file. Anyone can then compare the two
/// and learn whether the published page is the canonical rendering of what will actually
/// settle. An author can publish the true terms, or a page that is visibly not the true terms.
///
/// SHA-256 rather than keccak256 because TapeOut's `SiteRegistry` stores a SHA-256 per file and
/// TAP-721 hashes netlists the same way, so one digest function covers the whole path. It is a
/// precompile, so it is cheap.
library StampTerms {
    /// @dev Bumped if the field order or set ever changes, so an old page cannot validate
    ///      against new terms or the reverse.
    bytes8 internal constant VERSION = "stamp/2";

    function digest(Instrument memory ins, address collateral, bytes32 netlistHash) internal pure returns (bytes32) {
        return sha256(canonical(ins, collateral, netlistHash));
    }

    /// @notice A fixed field order, with no free text and nothing the author can colour.
    function canonical(Instrument memory ins, address collateral, bytes32 netlistHash)
        internal
        pure
        returns (bytes memory out)
    {
        out = abi.encodePacked(
            VERSION, collateral, ins.processor, ins.circuitId, netlistHash, uint8(ins.sources.length)
        );
        for (uint256 i; i < ins.sources.length; ++i) {
            Source memory s = ins.sources[i];
            out = abi.encodePacked(out, uint8(s.kind), s.feedId, s.feed, s.bits, s.expo, s.cap, s.offset);
        }
        out = abi.encodePacked(
            out,
            uint8(ins.denomKind),
            ins.denomConst,
            ins.denomSource,
            ins.observeAt,
            ins.window,
            ins.fallbackDelay,
            ins.fallbackW,
            ins.authorFeeBps
        );
    }
}
