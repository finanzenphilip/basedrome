# Basedrome

Ein ve(3,3)-DEX-Nachbau auf Basis von **Uniswap V3 Core**, gebaut um zu verstehen,
woraus Aerodrome auf Base tatsächlich besteht.

> **Dies ist ein Testnet- und Lernprojekt.** Nicht auditiert, kein Mainnet, kein Token
> mit Marktwert. Siehe [`LICENSE-CHAIN.md`](./LICENSE-CHAIN.md) für die Lizenzkette und
> die Gründe, warum bestimmter Code hier bewusst **nicht** verwendet wird.

---

## Was hier drin ist

| Contract         | Aufgabe                                                                                                            |
| ---------------- | ------------------------------------------------------------------------------------------------------------------ |
| `BasedromeToken` | Emissions-Token. Nur der Minter darf prägen, Rolle wird nach Deploy eingefroren.                                   |
| `VotingEscrow`   | Sperrt Token bis 4 Jahre, gibt eine NFT-Position mit linear verfallender Stimmkraft aus.                           |
| `Voter`          | Gauge-Register und wöchentliche Abstimmung. Steuert, welcher Pool wie viele Emissionen bekommt.                    |
| `CLGauge`        | **Der Kern.** Verteilt Emissionen an Uniswap-V3-Positionen, aber nur solange sie im aktiven Handelsbereich liegen. |
| `Bribe`          | Anreizmarkt pro Gauge. Wer Liquidität will, bezahlt die Voter dafür.                                               |
| `Minter`         | Wöchentliche Emission mit 1 Prozent Verfall, plus Ausgleich für Locker.                                            |

Der ve(3,3)-Teil ist eigenständig geschrieben. Aus Aerodrome oder Velodrome wurde
kein Code kopiert oder portiert.

---

## Der Fork-Stammbaum

```
Solidly (Andre Cronje, Fantom)
   └─► Velodrome v2 (Optimism)          ve(3,3): Locks, Gauges, Bribes
          └─► Aerodrome (Base)
                 └─► Slipstream  ◄────  Uniswap V3 Core (Concentrated Liquidity)
```

Aerodrome ist keine „erweiterte einfache DEX", sondern die Verschmelzung zweier
Codebasen: die Governance-Schicht aus Solidly, der Handelsmotor aus Uniswap V3.

---

## Schnellstart

```bash
forge build
forge test                                  # 15 Unit-Tests
forge test --match-contract AerodromeFork -vv   # 7 Fork-Tests gegen Base Mainnet
```

Die Fork-Tests brauchen keinen API-Key, sie laufen gegen `https://mainnet.base.org`.

### Deploy auf Base Sepolia

```bash
source .env
forge script script/Deploy.s.sol:Deploy \
  --rpc-url $BASE_SEPOLIA_RPC_URL --broadcast --verify
```

---

## Die drei Erkenntnisse aus dem Bau

### 1. Der Handelsmotor ist der Uniswap-Teil, nicht der Solidly-Teil

24-Stunden-Volumen auf Base, DefiLlama, 27.07.2026:

| Protokoll                                  | Volumen        | Anteil an Aerodrome |
| ------------------------------------------ | -------------- | ------------------- |
| Aerodrome **Slipstream** (Uniswap-V3-Fork) | 423,2 Mio. USD | 98,4 %              |
| Aerodrome **V1** (klassischer Solidly-AMM) | 6,9 Mio. USD   | 1,6 %               |

Der Solidly-AMM ist als Handelsplatz praktisch tot. Er lebt nur noch als
Governance-Schicht weiter. Wer Aerodrome nachbauen will, baut zu 98 Prozent Uniswap V3
nach.

### 2. Slipstream ist kein Drop-in-V3

Belegt durch `test_Fork_UniswapV3Slot0DecodeFailsOnSlipstream`:

- Uniswap V3 `slot0()` liefert **7 Felder** (224 Byte), inklusive `uint8 feeProtocol`
- Slipstream `slot0()` liefert **6 Felder** (192 Byte), ohne `feeProtocol`
- Slipstream indexiert Pools über **`tickSpacing`**, Uniswap V3 über **`fee`**

Ein V3-Interface auf einen Slipstream-Pool gelegt revertet. Der Fork sieht von außen
gleich aus und ist es im Detail nicht.

### 3. Die schwerste Stelle ist die In-Range-Buchführung

Der ganze Reiz eines CL-Gauges ist, dass nur handelbare Liquidität Emissionen bekommt.
Korrekt umgesetzt heißt das: Belohnungen müssen **pro Tick** mitgeschrieben werden, so
wie Uniswap es mit `feeGrowthOutside` für Gebühren tut, und der Pool muss beim
Tick-Crossing einen Callback auslösen.

`CLGauge` in diesem Repo tut das **nicht**. Es prüft den In-Range-Status nur beim
Aufruf und braucht ein `poke()` von außen. Das ist eine bewusste, im Code dokumentierte
Vereinfachung. Genau hier hört „Uniswap forken" auf und fängt echte Arbeit an, weil man
dafür den Pool-Contract selbst anfassen muss.

---

## Warum das trotzdem kein Mainnet-Projekt ist

Der Code ist der einfache Teil. Was fehlt:

- **Bootstrap-Paradox.** Emissionen sind nur wertvoll, wenn der Token wertvoll ist. Der
  Token ist nur wertvoll bei Gebühren und Bribes. Die gibt es nur bei Volumen, das gibt
  es nur bei Liquidität, die kommt nur wegen der Emissionen. Der Kreis schließt sich
  erst, wenn von außen Kapital oder Reichweite hineinkommt. Aerodrome hatte einen
  Airdrop an bestehende veVELO-Locker und Rückenwind aus dem Base-Ökosystem.
- **Audit.** ve(3,3) plus Concentrated Liquidity ist einer der komplexesten DeFi-Stacks
  überhaupt. Sechsstellig, plus Bug Bounty.
- **Wettbewerb.** Aerodrome hält den Löwenanteil der Base-Liquidität, und Dromos Labs
  bringt in Q2 2026 mit _Aero_ das eigene Nachfolgeprotokoll.
- **Regulierung.** Ein Emissions-Token ist unter MiCA einzuordnen, bevor eine Zeile
  Richtung Mainnet geht.

---

## Lizenz

GPL-2.0-or-later. Erzwungen durch das Copyleft von Uniswap V3 Core, siehe
[`LICENSE-CHAIN.md`](./LICENSE-CHAIN.md).
