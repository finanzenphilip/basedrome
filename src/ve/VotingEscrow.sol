// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.20;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @title VotingEscrow
/// @notice Sperrt BSDR fuer bis zu 4 Jahre und gibt dafuer eine NFT-Position mit
///         linear verfallender Stimmkraft aus.
///
/// @dev Mechanik-Herkunft: Das Vote-Escrow-Konzept stammt aus Curve und wurde von
///      Solidly in das ve(3,3)-Modell uebernommen. Dieser Contract ist eine
///      eigenstaendige Implementierung. Es wurde kein Code aus Curve, Solidly,
///      Velodrome oder Aerodrome kopiert oder portiert.
///
/// @dev BEWUSSTE VEREINFACHUNG gegenueber Produktivsystemen: Es wird keine
///      Punkte-Historie gefuehrt. `balanceOfNFT` und `totalSupply` liefern nur den
///      aktuellen Stand, kein `balanceOfAt(t)` fuer die Vergangenheit. Fuer ein
///      Testnet-Lernsystem reicht das; ein Produktivsystem braucht die Historie,
///      damit Stimmrechte nicht rueckwirkend manipulierbar sind.
contract VotingEscrow is ERC721 {
    using SafeERC20 for IERC20;

    uint256 public constant WEEK = 7 days;
    uint256 public constant MAXTIME = 4 * 365 days;

    struct LockedBalance {
        uint256 amount;
        uint256 end; // auf Wochengrenze abgerundet
    }

    IERC20 public immutable token;
    address public voter;
    address public immutable deployer;

    uint256 public nextTokenId = 1;
    uint256 public totalLocked;

    mapping(uint256 tokenId => LockedBalance) public locked;

    // Aggregierte Stimmkraft: bias verfaellt mit slope pro Sekunde.
    // slopeChanges[wochengrenze] = Steigung, die zu diesem Zeitpunkt wegfaellt.
    uint256 public globalBias;
    uint256 public globalSlope;
    uint256 public lastCheckpoint;
    mapping(uint256 weekTs => uint256 slopeDelta) public slopeChanges;

    error ZeroValue();
    error LockTooShort();
    error LockTooLong();
    error LockNotExpired();
    error LockExpired();
    error OnlyLonger();
    error NotOwnerOrApproved();
    error VoterAlreadySet();
    error NotDeployer();
    error AttachedToVote();

    event Deposit(uint256 indexed tokenId, address indexed owner, uint256 amount, uint256 unlockTime);
    event Withdraw(uint256 indexed tokenId, address indexed owner, uint256 amount);

    constructor(address _token) ERC721("Basedrome Vote-Escrow", "veBSDR") {
        token = IERC20(_token);
        deployer = msg.sender;
        lastCheckpoint = (block.timestamp / WEEK) * WEEK;
    }

    function setVoter(address _voter) external {
        if (msg.sender != deployer) revert NotDeployer();
        if (voter != address(0)) revert VoterAlreadySet();
        voter = _voter;
    }

    // ---------------------------------------------------------------------
    // Locks
    // ---------------------------------------------------------------------

    /// @param value      Menge BSDR, die gesperrt wird
    /// @param lockDuration Sperrdauer in Sekunden, wird auf Wochengrenze abgerundet
    function createLock(uint256 value, uint256 lockDuration) external returns (uint256) {
        if (value == 0) revert ZeroValue();
        uint256 unlockTime = ((block.timestamp + lockDuration) / WEEK) * WEEK;
        if (unlockTime <= block.timestamp) revert LockTooShort();
        if (unlockTime > block.timestamp + MAXTIME) revert LockTooLong();

        uint256 id = nextTokenId++;
        _safeMint(msg.sender, id);

        token.safeTransferFrom(msg.sender, address(this), value);
        totalLocked += value;

        locked[id] = LockedBalance({amount: value, end: unlockTime});
        _addToGlobal(value, unlockTime);

        emit Deposit(id, msg.sender, value, unlockTime);
        return id;
    }

    function increaseAmount(uint256 tokenId, uint256 value) external {
        if (value == 0) revert ZeroValue();
        _requireOwnerOrApproved(tokenId);
        LockedBalance memory lock = locked[tokenId];
        if (lock.end <= block.timestamp) revert LockExpired();

        _removeFromGlobal(lock.amount, lock.end);

        token.safeTransferFrom(msg.sender, address(this), value);
        totalLocked += value;
        lock.amount += value;
        locked[tokenId] = lock;

        _addToGlobal(lock.amount, lock.end);
        emit Deposit(tokenId, ownerOf(tokenId), value, lock.end);
    }

    function increaseUnlockTime(uint256 tokenId, uint256 lockDuration) external {
        _requireOwnerOrApproved(tokenId);
        LockedBalance memory lock = locked[tokenId];
        if (lock.end <= block.timestamp) revert LockExpired();

        uint256 unlockTime = ((block.timestamp + lockDuration) / WEEK) * WEEK;
        if (unlockTime <= lock.end) revert OnlyLonger();
        if (unlockTime > block.timestamp + MAXTIME) revert LockTooLong();

        _removeFromGlobal(lock.amount, lock.end);
        lock.end = unlockTime;
        locked[tokenId] = lock;
        _addToGlobal(lock.amount, unlockTime);

        emit Deposit(tokenId, ownerOf(tokenId), 0, unlockTime);
    }

    function withdraw(uint256 tokenId) external {
        _requireOwnerOrApproved(tokenId);
        LockedBalance memory lock = locked[tokenId];
        if (block.timestamp < lock.end) revert LockNotExpired();

        // Nach Ablauf ist die Steigung bereits ueber slopeChanges abgeraeumt,
        // deshalb hier kein _removeFromGlobal.
        uint256 amount = lock.amount;
        delete locked[tokenId];
        totalLocked -= amount;

        address owner = ownerOf(tokenId);
        _burn(tokenId);
        token.safeTransfer(owner, amount);

        emit Withdraw(tokenId, owner, amount);
    }

    // ---------------------------------------------------------------------
    // Stimmkraft
    // ---------------------------------------------------------------------

    /// @notice Aktuelle Stimmkraft einer Position: amount * Restlaufzeit / MAXTIME.
    function balanceOfNFT(uint256 tokenId) public view returns (uint256) {
        LockedBalance memory lock = locked[tokenId];
        if (lock.end <= block.timestamp) return 0;
        return (lock.amount * (lock.end - block.timestamp)) / MAXTIME;
    }

    /// @notice Summe aller Stimmkraft. Simuliert den Verfall vom letzten
    ///         Checkpoint bis jetzt, ohne State zu schreiben.
    function totalSupply() public view returns (uint256) {
        (uint256 bias,) = _projected();
        return bias;
    }

    /// @notice Schreibt den simulierten Verfall in den State fort.
    function checkpoint() public {
        (uint256 bias, uint256 slope) = _projected();
        globalBias = bias;
        globalSlope = slope;
        lastCheckpoint = block.timestamp;
    }

    /// @dev Laeuft Woche fuer Woche vom letzten Checkpoint vorwaerts und zieht bei
    ///      jeder Wochengrenze die Steigung ausgelaufener Locks ab. Die Schleife ist
    ///      durch MAXTIME auf 209 Iterationen begrenzt.
    function _projected() internal view returns (uint256 bias, uint256 slope) {
        bias = globalBias;
        slope = globalSlope;
        uint256 t = lastCheckpoint;
        uint256 weekTs = (t / WEEK) * WEEK;

        for (uint256 i = 0; i < 209; i++) {
            weekTs += WEEK;
            uint256 until = weekTs < block.timestamp ? weekTs : block.timestamp;
            uint256 decay = slope * (until - t);
            bias = decay >= bias ? 0 : bias - decay;
            t = until;

            if (weekTs > block.timestamp) break;

            uint256 delta = slopeChanges[weekTs];
            slope = delta >= slope ? 0 : slope - delta;
            if (bias == 0 && slope == 0) break;
        }
    }

    function _addToGlobal(uint256 amount, uint256 end) internal {
        checkpoint();
        uint256 slope = amount / MAXTIME;
        globalSlope += slope;
        globalBias += slope * (end - block.timestamp);
        slopeChanges[end] += slope;
    }

    function _removeFromGlobal(uint256 amount, uint256 end) internal {
        checkpoint();
        uint256 slope = amount / MAXTIME;
        globalSlope = slope >= globalSlope ? 0 : globalSlope - slope;
        uint256 bias = slope * (end - block.timestamp);
        globalBias = bias >= globalBias ? 0 : globalBias - bias;
        slopeChanges[end] = slope >= slopeChanges[end] ? 0 : slopeChanges[end] - slope;
    }

    // ---------------------------------------------------------------------
    // Intern
    // ---------------------------------------------------------------------

    function _requireOwnerOrApproved(uint256 tokenId) internal view {
        if (!_isAuthorized(ownerOf(tokenId), msg.sender, tokenId)) revert NotOwnerOrApproved();
    }

    /// @dev Ein Transfer wuerde Stimmen und Bribe-Anspruch vom alten Besitzer
    ///      loesen. Deshalb muss der Voter die Position vorher freigeben.
    function _update(address to, uint256 tokenId, address auth) internal override returns (address) {
        address from = _ownerOf(tokenId);
        if (from != address(0) && to != address(0) && voter != address(0)) {
            if (IVoterMinimal(voter).voted(tokenId)) revert AttachedToVote();
        }
        return super._update(to, tokenId, auth);
    }
}

interface IVoterMinimal {
    function voted(uint256 tokenId) external view returns (bool);
}
