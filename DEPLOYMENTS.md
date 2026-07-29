# Deployments

> **Nur Testnetze.** Kein Mainnet-Deployment existiert und keines ist geplant.
> Gründe siehe [`README.md`](./README.md) und [`LICENSE-CHAIN.md`](./LICENSE-CHAIN.md).

## Base Sepolia (chainId 84532)

Deployed am **27.07.2026**. Alle vier Contracts sind **doppelt verifiziert**: Sourcify
mit `exact_match` und Basescan mit vollem Quelltext (nachgezogen am 29.07.2026).

| Contract         | Adresse                                                                                                                         | Sourcify      | Basescan |
| ---------------- | ------------------------------------------------------------------------------------------------------------------------------- | ------------- | -------- |
| `BasedromeToken` | [`0xc82691662EA72169fb0de68ee9F951aa70e8311A`](https://sepolia.basescan.org/address/0xc82691662EA72169fb0de68ee9F951aa70e8311A) | `exact_match` | ✅       |
| `VotingEscrow`   | [`0x99F9E46f5Cd8920597270874E2Fe5e737a975558`](https://sepolia.basescan.org/address/0x99F9E46f5Cd8920597270874E2Fe5e737a975558) | `exact_match` | ✅       |
| `Voter`          | [`0x8CDE0496A391FE7AE71bE0D95b86981B30f8CD1B`](https://sepolia.basescan.org/address/0x8CDE0496A391FE7AE71bE0D95b86981B30f8CD1B) | `exact_match` | ✅       |
| `Minter`         | [`0x97FA04438608A662F73c3FB816e1aC127B058F5b`](https://sepolia.basescan.org/address/0x97FA04438608A662F73c3FB816e1aC127B058F5b) | `exact_match` | ✅       |

Basescan-Status unabhängig über die Etherscan-V2-API gegengeprüft (`getsourcecode`),
nicht nur der Erfolgsmeldung von `forge` geglaubt. Compiler `v0.8.35+commit.47b9dedd`,
Optimizer an mit 200 Runs, Quelltextgrößen 25 kB bis 223 kB.

Ein kosmetischer Rest: Basescan zeigt bei `LicenseType` nichts an, weil `forge` das Feld
beim Verify nicht mitschickt. Der SPDX-Header `GPL-2.0-or-later` steht in jeder
hochgeladenen Quelldatei, die Lizenz ist also im Quelltext dokumentiert, nur nicht im
Metadatenfeld des Explorers.

Deployer: `0x302Bdd0173dbAB8CB893B500fc22f21feAADef22` (Wegwerf-Key, nur Testnet)

### Parameter

|                      |                                                                                              |
| -------------------- | -------------------------------------------------------------------------------------------- |
| Genesis Supply       | 50.000.000 BSDR                                                                              |
| Wochen-Startemission | 10.000.000 BSDR, minus 1 Prozent je Woche                                                    |
| MAXTIME              | 126.144.000 s (4 Jahre)                                                                      |
| NFPM                 | `address(0)` — auf Base Sepolia existiert kein Slipstream-NFPM, deshalb noch keine CL-Gauges |

### Wie die Mittel dorthin kamen

Jeder direkte Base-Sepolia-Faucet lehnt eine frische Adresse ab: QuickNode verlangt ein
Mainnet-ETH-Guthaben, CDP einen Coinbase-Login, ethfaucet.com eine ZK-Verifikation, die
im Browser hängen blieb. Funktioniert hat der Umweg über L1:

1. **PoW-Faucet** `sepolia-faucet.pk910.de` → 1,097 SepETH auf **Sepolia L1**
2. **Bridge** 0,5 ETH per `cast send` an den OptimismPortal auf L1
   `0x49f53e41452C74589E85cA1677426Ba426459e85` (v5.2.0)
   TX `0x85b156871c8e6f8d4c90aeb4453fcb4339ddf738e44e20fd93e36a245ab4f61c`
   → L2-Gutschrift nach 48 Sekunden, keine Browser-Wallet nötig
3. **Deploy** für 0,00004 ETH bei 0,011 gwei

### Smoke-Test nach Deploy

Gegen die Live-Contracts ausgeführt, nicht simuliert:

| Prüfung                    | Ergebnis                                   |
| -------------------------- | ------------------------------------------ |
| `BasedromeToken.symbol()`  | `BSDR`                                     |
| `totalSupply()`            | 50.000.000                                 |
| `minter()`                 | Minter-Adresse, `minterInitialised = true` |
| `VotingEscrow.voter()`     | Voter-Adresse                              |
| `Voter.ve()` / `.minter()` | korrekt verdrahtet                         |
| `Minter.weekly()`          | 10.000.000                                 |

**End-to-End-Test**, 4-Jahres-Lock über 1.000.000 BSDR
(TX `0x43d75823e33f8209e6a966ee740b86b6371272a9e8899097203579d693ca4059`):

|                   |                                               |
| ----------------- | --------------------------------------------- |
| veNFT #1          | Besitzer = Deployer                           |
| `balanceOfNFT(1)` | 998.692,02 veBSDR (**99,87 %** des Einsatzes) |
| `totalSupply()`   | 998.692,00 veBSDR                             |
| `totalLocked()`   | 1.000.000 BSDR                                |

Die 99,87 statt 100 Prozent sind kein Fehler: `createLock` rundet die Endzeit auf eine
Wochengrenze ab, der Lock ist also minimal kürzer als volle vier Jahre.

> **Stolperfalle für den nächsten Durchgang:** Direkt nach dem Deploy revertete
> `ownerOf(1)` mit `ERC721NonexistentToken`, während `locked(1)` und `balanceOfNFT(1)`
> bereits korrekte Werte lieferten. Kein Contract-Bug, sondern der Load-Balancer von
> `sepolia.base.org`, der Reads an Nodes ohne den frischen Block verteilt. Die
> `Transfer`-Logs der TX beweisen den Mint. Bei widersprüchlichen Reads immer erst die
> Event-Logs prüfen, bevor man einen Bug vermutet.

## Offen

- CL-Gauges brauchen einen NFPM auf Base Sepolia. Auf dem Testnetz existiert kein
  Slipstream-Deployment, also müsste ein eigener Uniswap-V3-Stack (Factory, Position
  Manager, Testpool) daneben deployed werden. Erst dann lässt sich der In-Range-Beweis
  live on-chain führen statt nur im Unit-Test gegen Mocks.
