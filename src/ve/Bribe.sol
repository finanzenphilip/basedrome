// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {VotingEscrow} from "./VotingEscrow.sol";

/// @title Bribe
/// @notice Anreizmarkt fuer einen einzelnen Gauge. Wer will, dass Emissionen in
///         seinen Pool fliessen, legt hier Token fuer die naechste Epoche hinein.
///         Wer fuer diesen Gauge gestimmt hat, teilt sich den Topf anteilig.
///
/// @dev Das ist der Teil, den Aussenstehende am haeufigsten missverstehen. Die
///      Bestechung ist kein Missbrauch des Systems, sie IST das System. Ein Protokoll
///      kauft sich Liquiditaet fuer eine Woche, statt einen eigenen Emissionsplan
///      auf Jahre festzulegen. Der Preis dafuer bildet sich am Markt.
contract Bribe {
    using SafeERC20 for IERC20;

    uint256 public constant WEEK = 7 days;

    VotingEscrow public immutable ve;
    address public immutable voter;

    /// @notice epoche => stimmen insgesamt
    mapping(uint256 epoch => uint256) public totalVotes;
    /// @notice epoche => tokenId => stimmen
    mapping(uint256 epoch => mapping(uint256 tokenId => uint256)) public votesOf;
    /// @notice epoche => bribe-token => menge
    mapping(uint256 epoch => mapping(address token => uint256)) public rewards;
    /// @notice epoche => tokenId => bribe-token => bereits abgeholt
    mapping(uint256 epoch => mapping(uint256 tokenId => mapping(address token => bool))) public claimed;

    address[] public rewardTokens;
    mapping(address token => bool) public isRewardToken;

    error NotVoter();
    error NotTokenOwner();
    error EpochNotOver();
    error AlreadyClaimed();
    error NothingToClaim();

    event BribeAdded(uint256 indexed epoch, address indexed token, uint256 amount);
    event BribeClaimed(uint256 indexed epoch, uint256 indexed tokenId, address indexed token, uint256 amount);

    constructor(address _ve, address _voter) {
        ve = VotingEscrow(_ve);
        voter = _voter;
    }

    function epochStart() public view returns (uint256) {
        return (block.timestamp / WEEK) * WEEK;
    }

    function rewardTokensLength() external view returns (uint256) {
        return rewardTokens.length;
    }

    // ---------------------------------------------------------------------
    // Buchfuehrung, nur vom Voter
    // ---------------------------------------------------------------------

    function deposit(uint256 tokenId, uint256 amount) external {
        if (msg.sender != voter) revert NotVoter();
        uint256 e = epochStart();
        votesOf[e][tokenId] += amount;
        totalVotes[e] += amount;
    }

    function withdraw(uint256 tokenId, uint256 amount) external {
        if (msg.sender != voter) revert NotVoter();
        uint256 e = epochStart();
        uint256 current = votesOf[e][tokenId];
        uint256 toRemove = amount > current ? current : amount;
        votesOf[e][tokenId] = current - toRemove;
        totalVotes[e] -= toRemove;
    }

    // ---------------------------------------------------------------------
    // Anreize
    // ---------------------------------------------------------------------

    /// @notice Legt Anreize fuer die LAUFENDE Epoche ein.
    function notifyRewardAmount(address token, uint256 amount) external {
        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);

        uint256 e = epochStart();
        rewards[e][token] += amount;

        if (!isRewardToken[token]) {
            isRewardToken[token] = true;
            rewardTokens.push(token);
        }
        emit BribeAdded(e, token, amount);
    }

    /// @notice Holt den Anteil einer veBSDR-Position an einer abgeschlossenen Epoche.
    function claim(uint256 epoch, uint256 tokenId, address token) public returns (uint256 amount) {
        if (ve.ownerOf(tokenId) != msg.sender) revert NotTokenOwner();
        if (epoch >= epochStart()) revert EpochNotOver();
        if (claimed[epoch][tokenId][token]) revert AlreadyClaimed();

        uint256 total = totalVotes[epoch];
        uint256 mine = votesOf[epoch][tokenId];
        if (total == 0 || mine == 0) revert NothingToClaim();

        amount = (rewards[epoch][token] * mine) / total;
        claimed[epoch][tokenId][token] = true;

        if (amount > 0) {
            IERC20(token).safeTransfer(msg.sender, amount);
            emit BribeClaimed(epoch, tokenId, token, amount);
        }
    }

    function claimMany(uint256 epoch, uint256 tokenId, address[] calldata tokens) external {
        for (uint256 i = 0; i < tokens.length; i++) {
            claim(epoch, tokenId, tokens[i]);
        }
    }

    function claimable(uint256 epoch, uint256 tokenId, address token) external view returns (uint256) {
        if (claimed[epoch][tokenId][token]) return 0;
        uint256 total = totalVotes[epoch];
        if (total == 0) return 0;
        return (rewards[epoch][token] * votesOf[epoch][tokenId]) / total;
    }
}
