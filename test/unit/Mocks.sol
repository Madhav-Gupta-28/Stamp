// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @notice An ERC-20 that can be told to misbehave in the specific ways a collateral or quote
///         token realistically does.
contract MockToken is ERC20 {
    uint8 private immutable _dec;
    uint256 public feeBps; // a fee-on-transfer token
    mapping(address => bool) public blocked;

    constructor(string memory n, string memory s, uint8 d) ERC20(n, s) {
        _dec = d;
    }

    function decimals() public view override returns (uint8) {
        return _dec;
    }

    function mint(address to, uint256 a) external {
        _mint(to, a);
    }

    function setFeeBps(uint256 f) external {
        feeBps = f;
    }

    function block_(address who, bool b) external {
        blocked[who] = b;
    }

    function _update(address from, address to, uint256 value) internal override {
        require(!blocked[from] && !blocked[to], "blocked");
        if (feeBps != 0 && from != address(0) && to != address(0)) {
            uint256 fee = (value * feeBps) / 10_000;
            super._update(from, address(0), fee); // burn the fee
            super._update(from, to, value - fee);
        } else {
            super._update(from, to, value);
        }
    }
}

/// @notice A Chainlink-shaped push feed with settable rounds.
contract MockFeed {
    uint8 public decimals = 8;
    mapping(uint80 => int256) public answers;
    mapping(uint80 => uint256) public times;

    function setDecimals(uint8 d) external {
        decimals = d;
    }

    function setRound(uint80 id, int256 answer, uint256 updatedAt) external {
        answers[id] = answer;
        times[id] = updatedAt;
    }

    function getRoundData(uint80 id) external view returns (uint80, int256, uint256, uint256, uint80) {
        return (id, answers[id], times[id], times[id], id);
    }
}

/// @notice The TapeOut interpreter, implementing a real collar: `num = min(x, strike)`.
/// @dev Reached through the genuine 295-byte beacon proxy, so the unit tests exercise the same
///      proxy -> beacon -> implementation path production does. Everything is `immutable`
///      because immutables live in the implementation's code and therefore survive a
///      DELEGATECALL, whereas storage would resolve against the proxy.
contract MockInterpreter {
    uint256 public immutable strike;
    address public immutable author;
    uint256 public immutable nIn;
    uint256 public immutable nOut;
    uint256 public immutable nLatch;

    constructor(uint256 strike_, address author_, uint256 nIn_, uint256 nOut_, uint256 nLatch_) {
        strike = strike_;
        author = author_;
        nIn = nIn_;
        nOut = nOut_;
        nLatch = nLatch_;
    }

    function circuitInfo(uint256) external view returns (uint256, uint256, uint256, uint256) {
        return (nIn, nOut, nLatch, 171);
    }

    function netlist(uint256) external pure returns (bytes memory) {
        return hex"000000000000010000000000000002";
    }

    function ownerOf(uint256) external view returns (address) {
        return author;
    }

    /// @dev LSB-first in, LSB-first out, exactly as TAP-02 section 5 specifies.
    function eval(uint256, bytes calldata inputs) external view returns (bytes memory) {
        uint256 x;
        for (uint256 i = inputs.length; i > 0; --i) {
            x = (x << 8) | uint256(uint8(inputs[i - 1]));
        }
        uint256 num = x < strike ? x : strike;
        uint256 width = (nOut + 7) / 8;
        bytes memory out = new bytes(width);
        for (uint256 i; i < width; ++i) {
            out[i] = bytes1(uint8(num >> (8 * i)));
        }
        return out;
    }
}

/// @notice An ownerless beacon, as X Layer's really is.
contract MockBeacon {
    address public implementation;

    constructor(address impl) {
        implementation = impl;
    }

    function owner() external pure returns (address) {
        return address(0);
    }
}

contract MockTapeOutFactory {
    mapping(address => bool) public cpu;

    function setCPU(address a, bool v) external {
        cpu[a] = v;
    }

    function isCPU(address a) external view returns (bool) {
        return cpu[a];
    }
}

contract MockOpener {
    function accountOf(address circuits, uint256 tokenId) external pure returns (address) {
        return address(uint160(uint256(keccak256(abi.encode(circuits, tokenId)))));
    }
}

/// @notice Deploys a contract whose runtime code is exactly the bytes it is given.
/// @dev `vm.etch` only exists inside the EVM a test runs in, so a broadcast script cannot use it
///      to stand up a beacon proxy. This can: the constructor returns the bytes, which becomes
///      the deployed runtime. It is how the real TapeOut proxies are deployed too.
contract RawDeploy {
    constructor(bytes memory code) {
        assembly {
            return(add(code, 32), mload(code))
        }
    }
}

/// @notice Builds the real TapeOut beacon-proxy runtime with a chosen beacon spliced in.
/// @dev The bytes are the live code of processor 0xB04E…93FF on X Layer, with bytes 36..55 --
///      the low 20 bytes of the PUSH32 immediate at byte 23 -- replaced. Using the genuine
///      runtime means `Instruments.beaconFromCode` is tested against the shape it will meet.
library ProxyCode {
    bytes internal constant PREFIX = hex"60806040819052635c60da1b60e01b81526020816004817f000000000000000000000000";
    bytes internal constant SUFFIX =
        hex"6001600160a01b03165afa90811560a6575f916053575b5060d5565b905060203d60201160a0575b601f8101601f191682019167ffffffffffffffff831181841017608c576087926040520160b1565b5f604e565b634e487b7160e01b5f52604160045260245ffd5b503d605f565b6040513d5f823e3d90fd5b602090607f19011260d1576080516001600160a01b038116810360d15790565b5f80fd5b5f8091368280378136915af43d5f803e1560ed573d5ff35b3d5ffdfea26469706673582212204c5dbaf29cbb514cbe571971803f179bc2871e271b7751d9c63c605616ec7e0e64736f6c63430008180033";

    function forBeacon(address beacon) internal pure returns (bytes memory) {
        return abi.encodePacked(PREFIX, bytes20(beacon), SUFFIX);
    }
}
