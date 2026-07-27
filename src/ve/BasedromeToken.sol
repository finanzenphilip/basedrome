// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.20;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @title BasedromeToken
/// @notice Emissions-Token des Systems. Nur der Minter darf praegen.
/// @dev TESTNET-LERNPROJEKT. Nicht auditiert. Siehe LICENSE-CHAIN.md.
contract BasedromeToken is ERC20 {
    address public minter;
    bool public minterInitialised;

    error NotMinter();
    error AlreadyInitialised();

    event MinterSet(address indexed minter);

    constructor() ERC20("Basedrome", "BSDR") {
        // Deployer setzt einmalig den Minter, danach ist die Rolle eingefroren.
        minter = msg.sender;
    }

    /// @notice Einmalige Uebergabe der Mint-Rechte an den Minter-Contract.
    function setMinter(address _minter) external {
        if (msg.sender != minter) revert NotMinter();
        if (minterInitialised) revert AlreadyInitialised();
        minterInitialised = true;
        minter = _minter;
        emit MinterSet(_minter);
    }

    function mint(address to, uint256 amount) external {
        if (msg.sender != minter) revert NotMinter();
        _mint(to, amount);
    }
}
