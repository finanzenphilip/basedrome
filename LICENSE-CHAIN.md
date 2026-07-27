# Lizenzkette: woher jede Zeile Code stammt

Stand der Prüfung: **27.07.2026**. Alle Angaben wurden direkt aus den `LICENSE`-Dateien
der jeweiligen Repositories gelesen, nicht aus Sekundärquellen.

Dieses Dokument ist die Begründung dafür, was in diesem Repo verwendet werden **darf**
und was bewusst **nicht** verwendet wird.

---

## 1. Was verwendet wird

### Uniswap V3 Core — `lib/v3-core` @ `v1.0.0`

| Feld            | Wert                                                                          |
| --------------- | ----------------------------------------------------------------------------- |
| Ursprungslizenz | Business Source License 1.1                                                   |
| Licensor        | Uniswap Labs                                                                  |
| Change Date     | **Der frühere Termin von 2023-04-01** oder `v3-core-license-date.uniswap.eth` |
| Change License  | **GNU General Public License v2.0 or later**                                  |
| Status heute    | Change Date liegt über drei Jahre zurück → **effektiv GPL-2.0-or-later**      |
| Nutzung hier    | Concentrated-Liquidity-Kern (Pool, Factory, Tick- und Swap-Mathematik)        |

**Stolperfalle, die man kennen muss:** Die einzelnen `.sol`-Dateien tragen im Kopf
weiterhin `// SPDX-License-Identifier: BUSL-1.1`. Diese Header stammen aus 2021 und
wurden nach der Lizenzumstellung nie aktualisiert. Maßgeblich ist die `LICENSE`-Datei
im Repo-Wurzelverzeichnis: Nach deren Wortlaut treten die Rechte der Change License
automatisch mit Erreichen der Change Date in Kraft, und die BUSL-Rechte enden.
Wer nur den Dateikopf liest, kommt zum falschen Ergebnis.

### Uniswap V3 Periphery — `lib/v3-periphery` @ `v1.3.0`

GPL-2.0-or-later von Anfang an, auch im SPDX-Header. Keine Wartefrist, keine Fußnote.

### OpenZeppelin Contracts — `lib/openzeppelin-contracts` @ `v5.6.1`

MIT.

---

## 2. Was bewusst NICHT verwendet wird

### Aerodrome Finance — `aerodrome-finance/contracts` und `aerodrome-finance/slipstream`

| Feld           | Wert                                                                                                                                                              |
| -------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Lizenz         | Business Source License 1.1                                                                                                                                       |
| Licensor       | **Perpetual Cyclist Services LLC**                                                                                                                                |
| Licensed Work  | "Velodrome Smart Contracts", (c) 2023                                                                                                                             |
| Change Date    | ENS-Textrecords `v2-license-date.velodrome.eth` bzw. `slipstream-license-date.velodrome.eth`, spätestens jedoch der **vierte Jahrestag der Erstveröffentlichung** |
| Change License | GNU General Public License v2.0 or later                                                                                                                          |
| Status heute   | **Noch gesperrt.** Produktivnutzung ohne Additional Use Grant ist nicht gestattet.                                                                                |

Aus Aerodrome und Velodrome wird in diesem Repo **kein Code kopiert, portiert oder
abgeleitet**. Die ve(3,3)-Schicht unter `src/ve/` ist eigenständig geschrieben. Das
Mechanik-Design (Vote-Escrow, Gauges, Epochen, Bribes) geht auf Solidly zurück und ist
ein Konzept, kein Code; Konzepte sind nicht urheberrechtlich geschützt.

### Uniswap V4 Core

BUSL-1.1 mit Change Date **15.06.2027**, danach MIT. Bis dahin sind kommerzielle
Deployments nur mit einem per On-Chain-Vote erteilten Additional Use Grant der Uniswap
Governance zulässig. Deshalb basiert dieses Repo auf V3, nicht auf V4.

---

## 3. Konsequenz für dieses Repo: Copyleft

GPL-2.0-or-later ist eine **Copyleft**-Lizenz. Ein Werk, das V3 Core ableitet, muss
seinerseits unter GPL-2.0-or-later stehen. Deshalb liegt dieses Repo unter
GPL-2.0-or-later (siehe `LICENSE`), und deshalb kann der Code hier nicht später
in eine geschlossene oder BUSL-lizenzierte Variante überführt werden.

Wie sich dieses Copyleft dazu verhält, dass Aerodrome Slipstream als V3-Ableitung
unter BUSL stellt, ist eine Frage für eine Anwältin oder einen Anwalt und wird hier
ausdrücklich **nicht** bewertet.

---

## 4. Geltungsbereich dieses Repos

Dieses Repo ist ein **Testnet- und Lernprojekt**. Es ist nicht auditiert, nicht für
Mainnet bestimmt und trägt keinen Token mit Marktwert. Vor jedem Gedanken an ein
Mainnet-Deployment sind zwingend zu klären:

1. Audit durch eine anerkannte Firma, plus Bug Bounty
2. Rechtliche Prüfung der Copyleft-Kette oben
3. Regulatorische Einordnung eines Emissions-Tokens unter MiCA

Keiner dieser drei Punkte ist erledigt.
