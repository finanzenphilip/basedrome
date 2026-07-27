// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.20;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";

/// @notice Minimal-Pool, dessen Tick der Test frei setzen kann. Damit laesst sich
///         das In-Range-Verhalten des CLGauge gezielt durchspielen.
contract MockV3Pool {
    address public token0;
    address public token1;
    uint24 public fee;
    int24 public tickSpacing = 60;
    uint128 public liquidity;
    int24 internal _tick;

    constructor(address _t0, address _t1, uint24 _fee) {
        token0 = _t0;
        token1 = _t1;
        fee = _fee;
    }

    function setTick(int24 t) external {
        _tick = t;
    }

    function slot0() external view returns (uint160, int24, uint16, uint16, uint16, uint8, bool) {
        return (0, _tick, 0, 0, 0, 0, true);
    }
}

/// @notice Minimal-NFPM, der Positionen mit Tick-Spanne und Liquiditaet ausgibt.
contract MockNFPM is ERC721 {
    struct Pos {
        address token0;
        address token1;
        uint24 fee;
        int24 tickLower;
        int24 tickUpper;
        uint128 liquidity;
    }

    mapping(uint256 => Pos) internal _positions;
    uint256 public nextId = 1;

    constructor() ERC721("Mock CL Position", "MOCK-CL-POS") {}

    function mintPosition(address to, address t0, address t1, uint24 fee, int24 lower, int24 upper, uint128 liq)
        external
        returns (uint256 id)
    {
        id = nextId++;
        _positions[id] = Pos(t0, t1, fee, lower, upper, liq);
        _safeMint(to, id);
    }

    function positions(uint256 tokenId)
        external
        view
        returns (uint96, address, address, address, uint24, int24, int24, uint128, uint256, uint256, uint128, uint128)
    {
        Pos memory p = _positions[tokenId];
        return (0, address(0), p.token0, p.token1, p.fee, p.tickLower, p.tickUpper, p.liquidity, 0, 0, 0, 0);
    }
}
