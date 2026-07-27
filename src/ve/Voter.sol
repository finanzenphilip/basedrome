// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {VotingEscrow} from "./VotingEscrow.sol";
import {CLGauge} from "./CLGauge.sol";
import {Bribe} from "./Bribe.sol";

/// @title Voter
/// @notice Das Herz von ve(3,3). veBSDR-Halter stimmen woechentlich ab, welcher Pool
///         wie viel der Emissionen bekommt. Wer nicht abstimmt, bekommt nichts.
///
/// @dev Der eigentliche Trick des Modells: Emissionen sind nicht vom Protokoll
///      vorgegeben, sondern werden von den Locker versteigert. Wer Liquiditaet fuer
///      seinen Pool will, bestochen die Voter ueber `Bribe`. Dadurch zahlt das
///      Protokoll Emissionen nur dort, wo jemand bereit ist, dafuer zu bezahlen.
contract Voter {
    using SafeERC20 for IERC20;

    uint256 public constant WEEK = 7 days;

    VotingEscrow public immutable ve;
    IERC20 public immutable rewardToken;
    address public immutable nfpm;
    address public minter;
    address public immutable deployer;

    address[] public pools;
    mapping(address pool => address gauge) public gauges;
    mapping(address gauge => address pool) public poolForGauge;
    mapping(address gauge => address bribe) public bribes;
    mapping(address gauge => bool) public isGauge;
    mapping(address gauge => bool) public isAlive;

    /// @notice Stimmen pro Gauge in der laufenden Epoche
    mapping(address gauge => uint256) public weights;
    uint256 public totalWeight;

    mapping(uint256 tokenId => mapping(address gauge => uint256)) public votesFor;
    mapping(uint256 tokenId => address[]) public gaugesVotedFor;
    mapping(uint256 tokenId => uint256) public usedWeight;
    mapping(uint256 tokenId => uint256) public lastVoted;

    /// @notice Noch nicht an die Gauges verteilte Emissionen
    uint256 public index; // globaler Akkumulator, skaliert mit 1e18
    mapping(address gauge => uint256) public supplyIndex;
    mapping(address gauge => uint256) public claimable;

    error NotDeployer();
    error NotMinter();
    error AlreadySet();
    error GaugeExists();
    error NoGauge();
    error AlreadyVotedThisEpoch();
    error LengthMismatch();
    error NoVotingPower();
    error NotTokenOwner();
    error ZeroWeightTotal();

    event GaugeCreated(address indexed pool, address indexed gauge, address indexed bribe);
    event Voted(uint256 indexed tokenId, address indexed gauge, uint256 weight);
    event Reset(uint256 indexed tokenId);
    event Distributed(address indexed gauge, uint256 amount);

    constructor(address _ve, address _rewardToken, address _nfpm) {
        ve = VotingEscrow(_ve);
        rewardToken = IERC20(_rewardToken);
        nfpm = _nfpm;
        deployer = msg.sender;
    }

    function setMinter(address _minter) external {
        if (msg.sender != deployer) revert NotDeployer();
        if (minter != address(0)) revert AlreadySet();
        minter = _minter;
    }

    function poolsLength() external view returns (uint256) {
        return pools.length;
    }

    /// @notice Hat diese Position offene Stimmen? Die VotingEscrow fragt das vor
    ///         jedem Transfer ab.
    function voted(uint256 tokenId) external view returns (bool) {
        return usedWeight[tokenId] > 0;
    }

    function epochStart() public view returns (uint256) {
        return (block.timestamp / WEEK) * WEEK;
    }

    // ---------------------------------------------------------------------
    // Gauges
    // ---------------------------------------------------------------------

    function createGauge(address pool) external returns (address gauge) {
        if (gauges[pool] != address(0)) revert GaugeExists();

        gauge = address(new CLGauge(address(rewardToken), pool, nfpm, address(this)));
        address bribe = address(new Bribe(address(ve), address(this)));

        gauges[pool] = gauge;
        poolForGauge[gauge] = pool;
        bribes[gauge] = bribe;
        isGauge[gauge] = true;
        isAlive[gauge] = true;
        supplyIndex[gauge] = index;
        pools.push(pool);

        emit GaugeCreated(pool, gauge, bribe);
    }

    function killGauge(address gauge) external {
        if (msg.sender != deployer) revert NotDeployer();
        isAlive[gauge] = false;
    }

    // ---------------------------------------------------------------------
    // Voting
    // ---------------------------------------------------------------------

    /// @notice Verteilt die Stimmkraft einer veBSDR-Position auf Gauges.
    /// @dev Einmal pro Epoche. Gewichte sind relativ, nicht absolut.
    function vote(uint256 tokenId, address[] calldata gaugeList, uint256[] calldata weightList) external {
        if (ve.ownerOf(tokenId) != msg.sender) revert NotTokenOwner();
        if (gaugeList.length != weightList.length) revert LengthMismatch();
        if (lastVoted[tokenId] >= epochStart()) revert AlreadyVotedThisEpoch();

        uint256 power = ve.balanceOfNFT(tokenId);
        if (power == 0) revert NoVotingPower();

        _reset(tokenId);

        uint256 weightSum;
        for (uint256 i = 0; i < weightList.length; i++) {
            weightSum += weightList[i];
        }
        if (weightSum == 0) revert ZeroWeightTotal();

        uint256 used;
        for (uint256 i = 0; i < gaugeList.length; i++) {
            address gauge = gaugeList[i];
            if (!isGauge[gauge] || !isAlive[gauge]) revert NoGauge();

            uint256 amount = (power * weightList[i]) / weightSum;
            if (amount == 0) continue;

            weights[gauge] += amount;
            totalWeight += amount;
            votesFor[tokenId][gauge] += amount;
            gaugesVotedFor[tokenId].push(gauge);
            used += amount;

            Bribe(bribes[gauge]).deposit(tokenId, amount);
            emit Voted(tokenId, gauge, amount);
        }

        usedWeight[tokenId] = used;
        lastVoted[tokenId] = block.timestamp;
    }

    /// @notice Zieht alle Stimmen einer Position zurueck.
    function reset(uint256 tokenId) external {
        if (ve.ownerOf(tokenId) != msg.sender) revert NotTokenOwner();
        _reset(tokenId);
        usedWeight[tokenId] = 0;
        emit Reset(tokenId);
    }

    function _reset(uint256 tokenId) internal {
        address[] storage voted_ = gaugesVotedFor[tokenId];
        for (uint256 i = 0; i < voted_.length; i++) {
            address gauge = voted_[i];
            uint256 amount = votesFor[tokenId][gauge];
            if (amount == 0) continue;

            weights[gauge] -= amount;
            totalWeight -= amount;
            votesFor[tokenId][gauge] = 0;

            Bribe(bribes[gauge]).withdraw(tokenId, amount);
        }
        delete gaugesVotedFor[tokenId];
    }

    // ---------------------------------------------------------------------
    // Emissionsverteilung
    // ---------------------------------------------------------------------

    /// @notice Der Minter liefert die Wochen-Emission ab.
    function notifyRewardAmount(uint256 amount) external {
        if (msg.sender != minter) revert NotMinter();
        rewardToken.safeTransferFrom(msg.sender, address(this), amount);
        if (totalWeight > 0) {
            index += (amount * 1e18) / totalWeight;
        }
    }

    /// @dev Zieht den Anteil dieses Gauges aus dem globalen Akkumulator nach.
    function _updateFor(address gauge) internal {
        uint256 weight = weights[gauge];
        if (weight == 0) {
            supplyIndex[gauge] = index;
            return;
        }
        uint256 delta = index - supplyIndex[gauge];
        supplyIndex[gauge] = index;
        if (delta > 0 && isAlive[gauge]) {
            claimable[gauge] += (weight * delta) / 1e18;
        }
    }

    function updateFor(address gauge) external {
        _updateFor(gauge);
    }

    /// @notice Schiebt die faelligen Emissionen in einen Gauge.
    function distribute(address gauge) public {
        if (!isGauge[gauge]) revert NoGauge();
        _updateFor(gauge);

        uint256 amount = claimable[gauge];
        if (amount == 0) return;
        claimable[gauge] = 0;

        rewardToken.forceApprove(gauge, amount);
        CLGauge(gauge).notifyRewardAmount(amount);

        emit Distributed(gauge, amount);
    }

    function distributeAll() external {
        for (uint256 i = 0; i < pools.length; i++) {
            address gauge = gauges[pools[i]];
            if (gauge != address(0)) distribute(gauge);
        }
    }
}
