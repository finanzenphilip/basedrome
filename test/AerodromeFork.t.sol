// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.20;

import {Test, console2} from "forge-std/Test.sol";

/// @title AerodromeForkTest
/// @notice Liest den ECHTEN Aerodrome-State auf Base Mainnet aus und prueft, ob die
///         Annahmen hinter dem Nachbau in `src/ve/` mit der Realitaet uebereinstimmen.
///
/// @dev Das ist kein Test unseres Codes, sondern ein Test unseres VERSTAENDNISSES.
///      Wenn Aerodrome sich anders verhaelt als hier behauptet, ist der Nachbau falsch
///      gedacht, nicht nur falsch implementiert.
///
/// @dev Alle Adressen wurden am 27.07.2026 per `cast call` gegen Base Mainnet
///      verifiziert (symbol/name/length geben plausible Werte zurueck).
contract AerodromeForkTest is Test {
    // --- verifizierte Adressen auf Base (chainId 8453) ---
    address constant AERO = 0x940181a94A35A4569E4529A3CDfB74e38FD98631;
    address constant VE_AERO = 0xeBf418Fe2512e7E6bd9b87a8F0f294aCDC67e6B4;
    address constant VOTER = 0x16613524e02ad97eDfeF371bC883F2F5d6C480A5;
    address constant CL_FACTORY = 0x5e7BB104d84c7CB9B682AaC2F3d509f5F406809A;
    address constant NFPM = 0x827922686190790b37229fd06084350E74485b72;

    address constant WETH = 0x4200000000000000000000000000000000000006;
    address constant USDC = 0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913;

    uint256 constant WEEK = 7 days;

    uint256 baseFork;

    function setUp() public {
        string memory rpc = vm.envOr("BASE_RPC_URL", string("https://mainnet.base.org"));
        baseFork = vm.createSelectFork(rpc);
    }

    /// @notice Grundcheck: sind wir wirklich auf Base und stehen die Contracts?
    function test_Fork_ContractsAreLive() public view {
        assertEq(block.chainid, 8453, "nicht auf Base Mainnet");

        assertEq(_symbol(AERO), "AERO");
        assertEq(_symbol(VE_AERO), "veNFT");
        assertEq(_symbol(NFPM), "AERO-CL-POS");

        uint256 poolCount = abi.decode(_call(VOTER, abi.encodeWithSignature("length()")), (uint256));
        console2.log("Aerodrome Voter: registrierte Pools =", poolCount);
        assertGt(poolCount, 1000, "Voter sollte vierstellig viele Pools fuehren");
    }

    /// @notice ANNAHME 1 unseres Minters: ein grosser Teil des Umlaufs ist gesperrt.
    ///         Genau das haelt ein ve(3,3)-System zusammen.
    function test_Fork_LargeShareOfSupplyIsLocked() public view {
        uint256 aeroSupply = abi.decode(_call(AERO, abi.encodeWithSignature("totalSupply()")), (uint256));
        uint256 vePower = abi.decode(_call(VE_AERO, abi.encodeWithSignature("totalSupply()")), (uint256));

        console2.log("AERO Umlauf        :", aeroSupply / 1e18);
        console2.log("veAERO Stimmkraft  :", vePower / 1e18);
        console2.log("Verhaeltnis in Bps :", (vePower * 10000) / aeroSupply);

        assertGt(aeroSupply, 0);
        assertGt(vePower, 0);
        // Stimmkraft ist bereits verfallsbereinigt und liegt daher unter dem Umlauf.
        assertLt(vePower, aeroSupply, "verfallende Stimmkraft muss unter dem Umlauf liegen");
        assertGt((vePower * 10000) / aeroSupply, 2000, "mindestens 20 Prozent Stimmkraft-Deckung erwartet");
    }

    /// @notice ANNAHME 2 unseres Voters: Emissionen folgen den Stimmen, und ein
    ///         einzelner Pool haelt nur einen Bruchteil des Gesamtgewichts.
    function test_Fork_GaugeWeightIsFractionOfTotal() public view {
        address pool = _clPool(WETH, USDC, 100);
        assertTrue(pool != address(0), "WETH/USDC ts=100 Pool nicht gefunden");

        address gauge = abi.decode(_call(VOTER, abi.encodeWithSignature("gauges(address)", pool)), (address));
        assertTrue(gauge != address(0), "kein Gauge fuer diesen Pool");

        uint256 weight = abi.decode(_call(VOTER, abi.encodeWithSignature("weights(address)", pool)), (uint256));
        uint256 total = abi.decode(_call(VOTER, abi.encodeWithSignature("totalWeight()")), (uint256));

        uint256 shareBps = (weight * 10000) / total;
        console2.log("WETH/USDC ts=100 Pool :", pool);
        console2.log("  Gauge               :", gauge);
        console2.log("  Stimmen             :", weight / 1e18);
        console2.log("  Gesamtstimmen       :", total / 1e18);
        console2.log("  Anteil in Bps       :", shareBps);

        assertGt(weight, 0, "Pool sollte Stimmen haben");
        assertLt(weight, total, "ein Pool darf nicht alles halten");
        assertGt(shareBps, 0);
    }

    /// @notice ANNAHME 3 unseres CLGauge: der Gauge zahlt in AERO aus und hat eine
    ///         laufende Rate pro Sekunde, genau wie unser `rewardRate`.
    function test_Fork_GaugeStreamsRewardPerSecond() public view {
        address pool = _clPool(WETH, USDC, 100);
        address gauge = abi.decode(_call(VOTER, abi.encodeWithSignature("gauges(address)", pool)), (address));

        address rewardToken = abi.decode(_call(gauge, abi.encodeWithSignature("rewardToken()")), (address));
        uint256 rate = abi.decode(_call(gauge, abi.encodeWithSignature("rewardRate()")), (uint256));

        console2.log("Gauge rewardToken     :", rewardToken);
        console2.log("Gauge rewardRate/sec  :", rate);
        console2.log("hochgerechnet je Woche:", (rate * WEEK) / 1e18, "AERO");

        assertEq(rewardToken, AERO, "Gauge muss in AERO ausschuetten");
        assertGt(rate, 0, "aktiver Gauge muss eine laufende Rate haben");
    }

    /// @notice ANNAHME 4, die wichtigste fuer unser CLGauge-Design: der Pool hat
    ///         genau einen aktiven Tick, und Positionen sind nur dann handelbar,
    ///         wenn dieser Tick in ihrer Spanne liegt.
    function test_Fork_PoolHasSingleActiveTick() public view {
        address pool = _clPool(WETH, USDC, 100);

        // ACHTUNG: Slipstreams slot0() hat SECHS Rueckgabewerte, Uniswap V3 hat SIEBEN.
        // Slipstream hat das Feld `uint8 feeProtocol` weggelassen, weil die Gebuehren
        // dort ueber die Factory und den Gauge gesteuert werden, nicht pro Pool.
        // Unser `IUniswapV3PoolMinimal` passt deshalb NICHT auf einen Slipstream-Pool.
        // Erster harter Beleg dafuer, dass ein V3-Fork kein Aerodrome-Klon ist.
        (, int24 tick,,,,) = abi.decode(
            _call(pool, abi.encodeWithSignature("slot0()")), (uint160, int24, uint16, uint16, uint16, bool)
        );
        uint128 liq = abi.decode(_call(pool, abi.encodeWithSignature("liquidity()")), (uint128));
        int24 spacing = abi.decode(_call(pool, abi.encodeWithSignature("tickSpacing()")), (int24));

        console2.log("aktueller Tick      :", vm.toString(tick));
        console2.log("aktive Liquiditaet  :", liq);
        console2.log("tickSpacing         :", vm.toString(spacing));

        assertTrue(tick != 0, "Tick sollte auf einem echten Preis stehen");
        assertGt(liq, 0, "Pool muss aktive Liquiditaet haben");
        assertEq(spacing, int24(100), "tickSpacing wie beim getPool-Aufruf angefragt");
    }

    /// @notice Haelt den Interface-Unterschied als eigenen Test fest: der
    ///         Uniswap-V3-Decode auf einen Slipstream-Pool MUSS scheitern.
    function test_Fork_UniswapV3Slot0DecodeFailsOnSlipstream() public view {
        address pool = _clPool(WETH, USDC, 100);
        bytes memory raw = _call(pool, abi.encodeWithSignature("slot0()"));

        // 6 Felder * 32 Byte = 192. Uniswap V3 waere 7 * 32 = 224.
        console2.log("slot0() Rueckgabelaenge in Byte:", raw.length);
        assertEq(raw.length, 192, "Slipstream liefert 6 Felder");
        assertTrue(raw.length != 224, "Uniswap V3 waere 7 Felder");
    }

    /// @notice Vergleicht mehrere Gebuehrenstufen desselben Paares. Slipstream nutzt
    ///         tickSpacing als Unterscheidungsmerkmal, nicht fee wie Uniswap V3.
    ///         Genau dieser Unterschied ist der Grund, warum unsere V3-Interfaces
    ///         nicht 1:1 auf Aerodrome passen.
    function test_Fork_SlipstreamKeysPoolsByTickSpacingNotFee() public view {
        int24[5] memory spacings = [int24(1), int24(50), int24(100), int24(200), int24(2000)];
        uint256 found;

        for (uint256 i = 0; i < spacings.length; i++) {
            address pool = _clPool(WETH, USDC, spacings[i]);
            if (pool == address(0)) continue;
            found++;

            uint128 liq = abi.decode(_call(pool, abi.encodeWithSignature("liquidity()")), (uint128));
            console2.log("  tickSpacing", vm.toString(spacings[i]), "->", pool);
            console2.log("      liquidity:", liq);
        }

        console2.log("gefundene WETH/USDC Pools:", found);
        assertGt(found, 1, "mehrere Gebuehrenstufen fuer dasselbe Paar erwartet");
    }

    // -----------------------------------------------------------------
    // Helfer
    // -----------------------------------------------------------------

    function _clPool(address a, address b, int24 tickSpacing) internal view returns (address) {
        (bool ok, bytes memory ret) =
            CL_FACTORY.staticcall(abi.encodeWithSignature("getPool(address,address,int24)", a, b, tickSpacing));
        if (!ok || ret.length < 32) return address(0);
        return abi.decode(ret, (address));
    }

    function _call(address target, bytes memory data) internal view returns (bytes memory) {
        (bool ok, bytes memory ret) = target.staticcall(data);
        require(ok, "staticcall fehlgeschlagen");
        return ret;
    }

    function _symbol(address t) internal view returns (string memory) {
        return abi.decode(_call(t, abi.encodeWithSignature("symbol()")), (string));
    }
}
