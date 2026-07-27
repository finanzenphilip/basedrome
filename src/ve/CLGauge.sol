// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {IUniswapV3PoolMinimal, INonfungiblePositionManagerMinimal} from "../interfaces/IUniV3Minimal.sol";

/// @title CLGauge
/// @notice Verteilt BSDR-Emissionen an Uniswap-V3-Positionen, aber nur solange die
///         Position im aktiven Handelsbereich liegt.
///
/// @dev DAS IST DER KERN DES GANZEN MODELLS. Ein klassischer Gauge zahlt jedem LP,
///      auch wenn dessen Liquiditaet weit ausserhalb des Preises parkt und niemandem
///      nuetzt. Hier bekommt nur Liquiditaet Emissionen, die auch wirklich handelbar
///      ist. Genau das macht ein Concentrated-Liquidity-Gauge aus.
///
/// @dev BEWUSSTE VEREINFACHUNG, und zwar die wichtigste im ganzen Repo:
///      Die In-Range-Pruefung passiert hier nur zum Zeitpunkt eines Aufrufs
///      (`_updateReward`). Bewegt sich der Preis zwischen zwei Aufrufen aus einer
///      Position heraus und wieder hinein, merkt dieser Contract das nicht.
///      Ein Produktivsystem muss die Belohnung pro Tick mitschreiben, so wie Uniswap
///      es mit `feeGrowthOutside` fuer Gebuehren tut, und beim Tick-Crossing im Pool
///      einen Callback ausloesen. Dafuer muss man den Pool-Contract selbst anfassen.
///      Das ist der Punkt, an dem aus "Uniswap forken" echte Arbeit wird.
contract CLGauge is IERC721Receiver {
    using SafeERC20 for IERC20;

    IERC20 public immutable rewardToken;
    IUniswapV3PoolMinimal public immutable pool;
    INonfungiblePositionManagerMinimal public immutable nfpm;
    address public immutable voter;

    uint256 public rewardRate; // BSDR pro Sekunde in der laufenden Epoche
    uint256 public periodFinish;
    uint256 public lastUpdateTime;
    uint256 public rewardPerLiquidityStored; // skaliert mit 1e18

    /// @notice Summe der Liquiditaet aller gestakten Positionen, die beim letzten
    ///         Update in Range waren.
    uint256 public activeLiquidity;

    struct Stake {
        address owner;
        uint128 liquidity;
        int24 tickLower;
        int24 tickUpper;
        bool counted; // war die Position beim letzten Update als in-range gezaehlt?
        uint256 rewardPerLiquidityPaid;
        uint256 rewards;
    }

    mapping(uint256 nftId => Stake) public stakes;
    mapping(address user => uint256[]) public stakedIds;

    error NotVoter();
    error WrongPool();
    error NotStaker();
    error ZeroLiquidity();

    event Deposited(address indexed owner, uint256 indexed nftId, uint128 liquidity);
    event Withdrawn(address indexed owner, uint256 indexed nftId);
    event RewardPaid(address indexed owner, uint256 amount);
    event RewardAdded(uint256 amount, uint256 periodFinish);

    constructor(address _rewardToken, address _pool, address _nfpm, address _voter) {
        rewardToken = IERC20(_rewardToken);
        pool = IUniswapV3PoolMinimal(_pool);
        nfpm = INonfungiblePositionManagerMinimal(_nfpm);
        voter = _voter;
    }

    // ---------------------------------------------------------------------
    // Emissionen
    // ---------------------------------------------------------------------

    /// @notice Der Voter schiebt die Wochen-Emission dieses Gauges herein.
    function notifyRewardAmount(uint256 amount) external {
        if (msg.sender != voter) revert NotVoter();
        _updateGlobal();

        uint256 duration = 7 days;
        if (block.timestamp >= periodFinish) {
            rewardRate = amount / duration;
        } else {
            uint256 leftover = (periodFinish - block.timestamp) * rewardRate;
            rewardRate = (amount + leftover) / duration;
        }

        rewardToken.safeTransferFrom(msg.sender, address(this), amount);
        lastUpdateTime = block.timestamp;
        periodFinish = block.timestamp + duration;

        emit RewardAdded(amount, periodFinish);
    }

    function lastTimeRewardApplicable() public view returns (uint256) {
        return block.timestamp < periodFinish ? block.timestamp : periodFinish;
    }

    function rewardPerLiquidity() public view returns (uint256) {
        if (activeLiquidity == 0) return rewardPerLiquidityStored;
        uint256 elapsed = lastTimeRewardApplicable() - lastUpdateTime;
        return rewardPerLiquidityStored + (elapsed * rewardRate * 1e18) / activeLiquidity;
    }

    function earned(uint256 nftId) public view returns (uint256) {
        Stake memory s = stakes[nftId];
        if (s.owner == address(0)) return 0;
        if (!s.counted) return s.rewards;
        return s.rewards + ((rewardPerLiquidity() - s.rewardPerLiquidityPaid) * s.liquidity) / 1e18;
    }

    // ---------------------------------------------------------------------
    // Staking
    // ---------------------------------------------------------------------

    function deposit(uint256 nftId) external {
        (,, address t0, address t1, uint24 fee, int24 tickLower, int24 tickUpper, uint128 liq,,,,) =
            nfpm.positions(nftId);

        if (liq == 0) revert ZeroLiquidity();
        if (t0 != pool.token0() || t1 != pool.token1() || fee != pool.fee()) revert WrongPool();

        _updateGlobal();

        nfpm.safeTransferFrom(msg.sender, address(this), nftId);

        Stake storage s = stakes[nftId];
        s.owner = msg.sender;
        s.liquidity = liq;
        s.tickLower = tickLower;
        s.tickUpper = tickUpper;
        s.rewardPerLiquidityPaid = rewardPerLiquidityStored;

        stakedIds[msg.sender].push(nftId);
        _syncRange(nftId);

        emit Deposited(msg.sender, nftId, liq);
    }

    function withdraw(uint256 nftId) external {
        Stake storage s = stakes[nftId];
        if (s.owner != msg.sender) revert NotStaker();

        _updateGlobal();
        _accrue(nftId);

        if (s.counted) {
            activeLiquidity -= s.liquidity;
            s.counted = false;
        }

        uint256 owed = s.rewards;
        s.rewards = 0;
        address owner = s.owner;
        delete stakes[nftId];
        _removeId(owner, nftId);

        nfpm.safeTransferFrom(address(this), owner, nftId);
        if (owed > 0) {
            rewardToken.safeTransfer(owner, owed);
            emit RewardPaid(owner, owed);
        }
        emit Withdrawn(owner, nftId);
    }

    function claim(uint256 nftId) public {
        Stake storage s = stakes[nftId];
        if (s.owner != msg.sender) revert NotStaker();

        _updateGlobal();
        _accrue(nftId);
        _syncRange(nftId);

        uint256 owed = s.rewards;
        if (owed > 0) {
            s.rewards = 0;
            rewardToken.safeTransfer(s.owner, owed);
            emit RewardPaid(s.owner, owed);
        }
    }

    /// @notice Jeder darf den In-Range-Status einer Position nachziehen. Genau hier
    ///         steckt die Schwaeche der Vereinfachung: es braucht einen Aufruf von
    ///         aussen, damit der Contract eine Preisbewegung ueberhaupt bemerkt.
    function poke(uint256 nftId) external {
        if (stakes[nftId].owner == address(0)) revert NotStaker();
        _updateGlobal();
        _accrue(nftId);
        _syncRange(nftId);
    }

    function isInRange(uint256 nftId) public view returns (bool) {
        Stake memory s = stakes[nftId];
        if (s.owner == address(0)) return false;
        (, int24 tick,,,,,) = pool.slot0();
        return tick >= s.tickLower && tick < s.tickUpper;
    }

    // ---------------------------------------------------------------------
    // Intern
    // ---------------------------------------------------------------------

    function _updateGlobal() internal {
        rewardPerLiquidityStored = rewardPerLiquidity();
        lastUpdateTime = lastTimeRewardApplicable();
    }

    function _accrue(uint256 nftId) internal {
        Stake storage s = stakes[nftId];
        if (s.counted) {
            s.rewards += ((rewardPerLiquidityStored - s.rewardPerLiquidityPaid) * s.liquidity) / 1e18;
        }
        s.rewardPerLiquidityPaid = rewardPerLiquidityStored;
    }

    /// @dev Nimmt die Position in `activeLiquidity` auf oder heraus, je nachdem ob
    ///      der aktuelle Pool-Tick innerhalb ihrer Spanne liegt.
    function _syncRange(uint256 nftId) internal {
        Stake storage s = stakes[nftId];
        bool inRange = isInRange(nftId);

        if (inRange && !s.counted) {
            activeLiquidity += s.liquidity;
            s.counted = true;
            s.rewardPerLiquidityPaid = rewardPerLiquidityStored;
        } else if (!inRange && s.counted) {
            activeLiquidity -= s.liquidity;
            s.counted = false;
        }
    }

    function _removeId(address owner, uint256 nftId) internal {
        uint256[] storage ids = stakedIds[owner];
        for (uint256 i = 0; i < ids.length; i++) {
            if (ids[i] == nftId) {
                ids[i] = ids[ids.length - 1];
                ids.pop();
                return;
            }
        }
    }

    function stakedCount(address owner) external view returns (uint256) {
        return stakedIds[owner].length;
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }
}
