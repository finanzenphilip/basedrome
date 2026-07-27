# Content-Dossier: „Ich habe die größte DEX auf Base nachgebaut"

**Stand:** 27.07.2026 · **Quelle jeder Zahl unten ist belegt und im Repo reproduzierbar.**
Keine geschätzten Metriken. Was nicht verifiziert ist, steht unter „Nicht belegt".

---

## 1. Die Zahlen, alle selbst gemessen

### Volumen auf Base, 24 Stunden (DefiLlama-API, 27.07.2026)

| Protokoll            | Volumen 24h    |
| -------------------- | -------------- |
| Aerodrome Slipstream | 423,2 Mio. USD |
| Uniswap V4           | 156,5 Mio. USD |
| Uniswap V3           | 74,7 Mio. USD  |
| PancakeSwap AMM V3   | 66,1 Mio. USD  |
| Hanji Protocol       | 8,6 Mio. USD   |
| Aerodrome V1         | 6,9 Mio. USD   |

**Die Pointe:** Slipstream zu Aerodrome V1 steht 423,2 zu 6,9. Der Uniswap-abgeleitete
Teil macht **98,4 Prozent** des Aerodrome-Volumens. Der ursprüngliche Solidly-AMM,
also das, was Aerodrome angeblich ausmacht, ist als Handelsplatz tot.

### Aerodrome On-Chain, live gelesen (Base Mainnet, `cast call`)

| Kennzahl                                        | Wert             |
| ----------------------------------------------- | ---------------- |
| Registrierte Pools im Voter                     | **1.849**        |
| AERO Gesamtumlauf                               | 1.945.164.683    |
| veAERO Stimmkraft (verfallsbereinigt)           | 1.018.410.303    |
| Verhältnis Stimmkraft zu Umlauf                 | **52,35 %**      |
| WETH/USDC ts=100: Stimmenanteil                 | 4,63 % (463 Bps) |
| Derselbe Gauge: Emissionen je Woche             | **188.133 AERO** |
| WETH/USDC Pools in verschiedenen Gebührenstufen | 5                |

Verifizierte Adressen:
`AERO 0x9401…8631` · `veAERO 0xeBf4…e6B4` · `Voter 0x1661…80A5` ·
`CLFactory 0x5e7B…809A` · `NFPM 0x8279…5b72`

---

## 2. Der Fork-Stammbaum als Grafik-Beat

```
Solidly (Andre Cronje, Fantom)
   └─► Velodrome v2 (Optimism)
          └─► Aerodrome (Base)
                 └─► Slipstream  ◄──  Uniswap V3 Core
```

Kernsatz für die Kamera: „Aerodrome ist nicht eine DEX. Es sind zwei, die
zusammengeschraubt wurden. Der Motor kommt von Uniswap, das Lenkrad von Solidly."

---

## 3. Die Lizenz-Story, der stärkste Haken

Das ist der Teil, den außer dir vermutlich niemand im deutschsprachigen Raum erzählt.

| Codebasis              | Lizenz                      | Change Date                         | Heute forkbar? |
| ---------------------- | --------------------------- | ----------------------------------- | -------------- |
| Uniswap V3 Core        | BUSL-1.1 → GPL-2.0-or-later | **01.04.2023**                      | **Ja**         |
| Uniswap V4 Core        | BUSL-1.1 → MIT              | **15.06.2027**                      | Nein           |
| Aerodrome / Slipstream | BUSL-1.1 → GPL-2.0-or-later | ENS-Record, spätestens 4. Jahrestag | Nein           |

**Der Twist, den man nur beim Selberbauen findet:** Die `.sol`-Dateien von Uniswap V3
tragen im Kopf bis heute `SPDX-License-Identifier: BUSL-1.1`. Der Header stammt aus 2021
und wurde nie aktualisiert. Wer nur den Dateikopf liest, hält den Code für gesperrt.
Maßgeblich ist die `LICENSE`-Datei, und nach der ist er seit über drei Jahren GPL.

**Die zweite Schicht:** GPL-2.0 ist Copyleft. Wer V3 forkt, muss offenlegen. Aerodrome
hat V3 geforkt und Slipstream unter BUSL gestellt. Wie das zusammenpasst, ist eine
Anwaltsfrage. **Im Video nicht als Vorwurf formulieren**, sondern als offene Frage
stellen. Das ist der ehrlichere und der stärkere Move.

---

## 4. Der technische Beweis-Beat: Slipstream ist kein Uniswap V3

Im Repo als Test festgehalten, live gegen Mainnet:

- Uniswap V3 `slot0()` → **7 Felder, 224 Byte**
- Slipstream `slot0()` → **6 Felder, 192 Byte** (kein `feeProtocol`)
- Uniswap V3 indexiert Pools über `fee`, Slipstream über `tickSpacing`

Zeigbar als Terminal-Aufnahme: der Test schlägt mit dem V3-Interface fehl und läuft
grün, sobald man auf das Slipstream-Layout wechselt. Guter visueller Beat, weil man den
Unterschied auf dem Bildschirm rot und dann grün sieht.

---

## 5. Der Schluss-Loop: das Bootstrap-Paradox

Aufmachen am Anfang, schließen am Ende.

> Emissionen sind nur wertvoll, wenn der Token wertvoll ist.
> Der Token ist nur wertvoll bei Gebühren und Bribes.
> Die gibt es nur bei Volumen. Volumen gibt es nur bei Liquidität.
> Liquidität kommt nur wegen der Emissionen.

Der Kreis schließt sich nie von allein. Aerodrome hat ihn mit einem Airdrop an
bestehende veVELO-Locker und Rückenwind aus dem Base-Ökosystem aufgebrochen.

**Kernsatz:** „Ich habe in einem Abend nachgebaut, was Aerodrome ausmacht. 22 Tests
laufen grün. Und genau deshalb weiß ich jetzt, warum ich es nicht starten werde. Der
Code war nie das Problem."

---

## 6. Vorschlag Shorts-Auskopplung

Vier Stück aus einem Dreh, jeweils ein Beweis-Beat:

1. **„98 Prozent von Aerodrome sind eigentlich Uniswap"** — die 423,2 zu 6,9 Tabelle
2. **„Uniswap sagt BUSL, meint aber GPL"** — der veraltete Dateikopf
3. **„Diese DEX zahlt dir nichts, wenn dein Geld falsch liegt"** — der In-Range-Test
4. **„Warum ich meine eigene DEX nicht starte"** — das Bootstrap-Paradox

---

## 7. Nicht belegt, deshalb NICHT sagen

- Konkreter Marktanteil von Aerodrome an der gesamten Base-Liquidität. Ich habe
  Volumen gemessen, nicht TVL. Vor Verwendung auf DefiLlama nachsehen.
- Exakte Audit-Kosten für ein ve(3,3)-System. „Sechsstellig" ist eine Einordnung, keine
  Zahl aus einem Angebot.
- Die genauen Change Dates der Aerodrome-BUSL. Die stehen in ENS-Textrecords, die ich
  nicht sauber auflösen konnte. Belegt ist nur die Fallback-Regel aus dem Lizenztext:
  spätestens vier Jahre nach Erstveröffentlichung.
- Ob Aerodromes BUSL-Lizenzierung mit dem GPL-Copyleft von V3 vereinbar ist. **Offene
  Frage, kein Vorwurf.**
- Anteil des AERO-Airdrops an veVELO-Locker. Ich habe „ein großer Teil" belegt, keine
  Prozentzahl.
