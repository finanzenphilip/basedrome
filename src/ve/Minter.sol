// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {BasedromeToken} from "./BasedromeToken.sol";
import {VotingEscrow} from "./VotingEscrow.sol";
import {Voter} from "./Voter.sol";

/// @title Minter
/// @notice Praegt woechentlich neue BSDR und schiebt sie an den Voter.
///         Die Wochenmenge sinkt um 1 Prozent pro Woche.
///
/// @dev Hier steckt das Bootstrap-Paradox, an dem die meisten Forks sterben:
///      Die Emissionen sind nur etwas wert, wenn der Token etwas wert ist. Der Token
///      ist nur etwas wert, wenn Gebuehren und Bribes fliessen. Die fliessen nur bei
///      Volumen. Volumen kommt nur bei Liquiditaet. Liquiditaet kommt nur wegen der
///      Emissionen. Der Kreis schliesst sich erst, wenn jemand von aussen Kapital
///      oder Reichweite hineingibt. Code loest das nicht.
contract Minter {
    using SafeERC20 for IERC20;

    uint256 public constant WEEK = 7 days;
    /// @notice 9900 / 10000 = minus 1 Prozent pro Woche
    uint256 public constant DECAY_NUM = 9900;
    uint256 public constant DECAY_DEN = 10000;
    /// @notice Anteil der Wochen-Emission, der als Ausgleich an bestehende Locker geht
    uint256 public constant REBASE_MAX_BPS = 3000;

    BasedromeToken public immutable token;
    VotingEscrow public immutable ve;
    Voter public immutable voter;

    uint256 public weekly;
    uint256 public activePeriod;

    event Minted(uint256 indexed period, uint256 emission, uint256 rebase);

    constructor(address _token, address _ve, address _voter, uint256 _initialWeekly) {
        token = BasedromeToken(_token);
        ve = VotingEscrow(_ve);
        voter = Voter(_voter);
        weekly = _initialWeekly;
        activePeriod = (block.timestamp / WEEK) * WEEK;
    }

    /// @notice Anteil des Umlaufs, der gesperrt ist. Je hoeher, desto kleiner der Rebase.
    function lockedShareBps() public view returns (uint256) {
        uint256 supply = token.totalSupply();
        if (supply == 0) return 0;
        return (ve.totalLocked() * 10000) / supply;
    }

    /// @notice Ausgleichsmenge, damit Locker durch die Emission nicht verwaessert werden.
    function calculateRebase(uint256 emission) public view returns (uint256) {
        uint256 share = lockedShareBps();
        uint256 bps = (share * REBASE_MAX_BPS) / 10000;
        return (emission * bps) / 10000;
    }

    /// @notice Startet die naechste Epoche, falls faellig. Darf jeder aufrufen.
    function updatePeriod() external returns (uint256) {
        uint256 period = activePeriod;
        if (block.timestamp < period + WEEK) return period;

        period = (block.timestamp / WEEK) * WEEK;
        activePeriod = period;

        uint256 emission = weekly;
        uint256 rebase = calculateRebase(emission);

        weekly = (weekly * DECAY_NUM) / DECAY_DEN;

        token.mint(address(this), emission + rebase);

        // Der Ausgleich fuer die Locker bleibt im Escrow liegen und erhoeht den
        // Gegenwert je Lock. Vereinfacht gegenueber einem echten Rebase-Distributor.
        if (rebase > 0) {
            IERC20(address(token)).safeTransfer(address(ve), rebase);
        }

        IERC20(address(token)).forceApprove(address(voter), emission);
        voter.notifyRewardAmount(emission);

        emit Minted(period, emission, rebase);
        return period;
    }
}
