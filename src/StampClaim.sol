// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @notice One half of a split. Two of these exist per series: the senior claim and the junior.
///
/// `decimals` is copied from the collateral, so one claim unit always corresponds to one
/// collateral unit and `redeem` is a one-for-one exchange with no scaling anywhere.
///
/// Minting and burning are callable only by the series that deployed it. There is no owner, no
/// pause and no upgrade path: the series has no privileged withdrawal either, so a claim token
/// can only ever be created against collateral and destroyed to release it.
contract StampClaim is ERC20 {
    error OnlySeries();

    address public immutable series;
    uint8 private immutable _decimals;

    constructor(string memory name_, string memory symbol_, uint8 decimals_) ERC20(name_, symbol_) {
        series = msg.sender;
        _decimals = decimals_;
    }

    modifier onlySeries() {
        if (msg.sender != series) revert OnlySeries();
        _;
    }

    function decimals() public view override returns (uint8) {
        return _decimals;
    }

    function mint(address to, uint256 amount) external onlySeries {
        _mint(to, amount);
    }

    function burn(address from, uint256 amount) external onlySeries {
        _burn(from, amount);
    }
}
