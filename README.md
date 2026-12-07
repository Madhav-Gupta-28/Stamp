<div align="center">

<img src="brand/stamp-badge.svg" width="72" height="72" alt="Stamp">

# Stamp

### Hold it. Sell it. Or split it — on X Layer.

**A tokenised share can only be held or sold, so you own all of the upside and all of the downside bundled together.** Stamp is the third option: split one deposit into a **floor** and the **upside**, keep the half you want and sell the other for cash today. Nothing is borrowed, so there is nothing to liquidate. The payoff is not Solidity you have to audit — it is a **logic circuit taped out on TapeOut**, proved on all 16,777,216 inputs before a transistor is spent, behind an interpreter whose ownership is renounced.

![tests](https://img.shields.io/badge/tests-421%20passing-2ea44f)
![checks](https://img.shields.io/badge/verify.sh-101%20checks-2ea44f)
![mainnet](https://img.shields.io/badge/X%20Layer-5%20series%2C%203%20settled-1D4ED8)
![deweb](https://img.shields.io/badge/served%20from-tape%3A%2F%2F2.2.436.tape-1D4ED8)
![licence](https://img.shields.io/badge/licence-MIT-lightgrey)

🎬 **[Demo video](https://www.youtube.com/watch?v=lAz0nBTWDXI)** · 🌐 **[Live app](https://xstamp.vercel.app)** · ⛓️ **[The same app, from the chain](https://2-2-436.tapekit.org/)** · 📄 **[Architecture](ARCHITECTURE.md)** · ✅ **[Verify on-chain](https://xstamp.vercel.app/proof)**

</div>

---

## For judges — X Layer TapeOut Accelerate

| | |
|---|---|
| **Demo video** | **[youtu.be/lAz0nBTWDXI](https://www.youtube.com/watch?v=lAz0nBTWDXI)** — under three minutes |
| **Try it, no wallet** | [/app](https://xstamp.vercel.app/app) — name a price; TapeOut's interpreter runs the netlist and returns the split |
| **Take a live offer** | [/orders](https://xstamp.vercel.app/orders) — two rest on mainnet at 1 sQUOTE a leg, quote asset has a public faucet |
| **Processor + circuit IDs** | [`0xCc42b53B967F341534F285010F4ffF67107B958a`](https://www.oklink.com/x-layer/address/0xCc42b53B967F341534F285010F4ffF67107B958a) — CPU #436. Circuits **#1** reference collar · **#2** $50,000 BTC collar · **#3** cmp24 · **#4** mux24 · **#5** min24, REF-composed · **#6** $156.00 NVDA collar · **#7** $70.00 OKB collar. **834** transistors burned |
| **A real equity** | Series #4 escrows real **wNVDAx**, split at $156.00 by circuit #6 |
| **Served from the chain** | **`tape://2.2.436.tape`** — the whole app, 55 files, in circuit #2's container |
| **A stranger's silicon** | Series #1 settles against **Cerebr's circuit 16** — never written, never read by us |
| **Upstreamed** | [TAPs#107](https://github.com/TapeOutProtocol/TAPs/pull/107) — TAP-02 says its X Layer contracts have not been read. We read them |
| **Built during the event** | First commit **2026-11-19** — `git log --reverse` |
| **Check every claim** | `./verify.sh` — **101 checks** against live X Layer, non-zero exit on divergence |

## The problem

**X Layer has the assets. It does not have the instruments.**

There is $72.2M of tokenised NVIDIA on this chain and **$4,066 of it is in a market** — 26.30 shares across every Uniswap v4 pool combined, or one share in every eighteen thousand. So a holder can take the whole fall, or be entirely out, and nothing in between.

| What you can do with a share | What it costs you |
|---|---|
| **Hold it** | all of the downside, with no protection at any price |
| **Sell it** | the position — and you cannot be half out |
| **Borrow against it** | a debt that can be liquidated |
| **Split it** *(Stamp)* | only the half you sold — **there is no debt** |

Lending is not a straw man: Kamino, NestUSD, Kraken and Bybit all take tokenised stock, and on 22 November 2026 Levra deployed Morpho markets *on X Layer* against the exact token series #4 escrows, at a 62.5% liquidation threshold. All eight read zero supplied — so the debt route here exists, cannot be drawn, and still liquidates.

And TapeOut has the compute. Nobody had used it for the one thing a structured product most needs: **a payoff that neither side can change and a stranger can check before committing money.**

## What Stamp is

A vault that turns one deposit into **two bearer claims**, with no borrowing anywhere in it.

The maker calls `open` once: it mints both halves, hands the **floor** to the maker and puts the **upside** on the book at a price they name. A taker pays that price. At a named instant a circuit decides how the deposit divides, and each side burns its claim for its share.

- **Floor + Upside = the deposit at every price.** Solvent by construction. No option writer, no counterparty, no debt, so nothing a price move can seize.
- **The payoff is a chip, not a document.** A netlist has no opcode for the clock, the caller or storage, and the interpreter running it has had its ownership renounced.
- **The terms are in the address.** CREATE2 from a digest of the terms, so a different strike or fee is a different address.

> 🔓 **Try it** — [xstamp.vercel.app/app](https://xstamp.vercel.app/app). No login, no backend, no wallet needed to price one. Type a settlement price and TapeOut's interpreter answers — the same call the vault makes when it settles.

## The one invariant

```
w = min(num, den) · 1e18 / den     ≤ 1e18 for every number a circuit can return

floor pays  w · deposit            upside pays the rest
```

The circuit returns **one number**. The vault clamps it and does the division itself, so **conservation is arithmetic outside the circuit** rather than a property the circuit is trusted to have. That is what lets the vault accept a payoff written by a stranger with no whitelist, no review and no curator: the worst a broken netlist can do is misallocate between two claim classes who both chose it. Forty lines, [`src/PayoffCircuit.sol`](src/PayoffCircuit.sol).

## How it works

One instrument, from a chip nobody can change to two people being paid. **Amber is our contracts, blue is TapeOut and X Layer doing the work**, green is an ending.

```mermaid
---
config:
  flowchart:
    nodeSpacing: 30
    rankSpacing: 38
    padding: 6
    useMaxWidth: true
  themeVariables:
    fontSize: 12px
---
flowchart TD
    TAPE["🔲 <b>Tape out a payoff</b> — proved on all 16,777,216 inputs first<br/>0.0013 OKB once, and it pays its author forever"]
    TAPE --> CREATE
    CREATE["<b>create()</b> — CREATE2 from the terms digest<br/>the address <i>is</i> the terms"]
    CREATE --> OPEN
    OPEN["<b>open(amount, askPerLeg, quote)</b> — one deposit, two claims<br/>floor to the maker · upside on the book at their price"]
    OPEN --> TAKE
    TAKE{"someone takes<br/>the other half?"}
    TAKE -->|no| BACK["<b>redeem</b> — one of each, back into the deposit.<br/>Open in every phase, forever"]
    TAKE -->|yes| OBS
    OBS{"at <b>observeAt</b>, anyone calls <b>observe</b><br/>is the pin still intact?"}
    OBS -->|yes| EVAL["🔲 <b>the chip decides</b> — the contract reads the feed itself,<br/>then evaluates the netlist on chain, in this transaction<br/><b>w = min(num, den) · 1e18 / den</b>"]
    OBS -->|"no, or nobody came"| FB["<b>settleFallback()</b> — the weight the terms declared.<br/>No judgement, which is why there is no curator"]
    EVAL --> CHAL["⏱️ <b>one hour to challenge</b> — anyone may replace the reading<br/>with one strictly closer to the named instant"]
    CHAL --> PAY
    FB --> PAY
    PAY["✅ <b>claimSenior</b> → w · deposit &nbsp;·&nbsp; <b>claimJunior</b> → the rest"]

    style CREATE fill:#D97706,stroke:#B45309,color:#FFFFFF
    style OPEN fill:#D97706,stroke:#B45309,color:#FFFFFF
    style CHAL fill:#D97706,stroke:#B45309,color:#FFFFFF
    style FB fill:#D97706,stroke:#B45309,color:#FFFFFF
    style TAPE fill:#2563EB,stroke:#1D4ED8,color:#FFFFFF
    style EVAL fill:#2563EB,stroke:#1D4ED8,color:#FFFFFF
    style PAY fill:#059669,stroke:#047857,color:#FFFFFF
    style BACK fill:#059669,stroke:#047857,color:#FFFFFF
```

- **Proved before it is paid for** — `tools/compile_instruments.py` checks the netlist on all 16,777,216 of its inputs against TAP-02's reference implementation *before* a transistor is minted.
- **Nobody is trusted for the price.** A proof is just a round id. The contract `staticcall`s the feed itself and refuses a reading outside the declared window.
- **A broken pin does not strand the money.** If the interpreter or the netlist ever moved, `observe` refuses — and `settleFallback` still pays out at the weight the terms declared. There is no stuck state and nothing to appeal to.
- **A counterparty, not a market** — the maker names a price and one person takes it. No pool, no depth, no listing.
- **No owner, anywhere** — not the factory, not a series, not the interpreter. No pause, no upgrade, no privileged withdrawal.

## The trust ladder

A structured product normally asks you to trust five things. Each rung removes one.

| You'd normally trust | Stamp | How |
|---|---|---|
| 📜 **The terms document** | The terms are a **chip**. There is nothing to interpret | TapeOut netlist NFT |
| 🧑‍⚖️ **An auditor to read the payoff** | Proved on **all 16,777,216** inputs before it was taped out, and re-runnable in your browser | [`/proof`](https://xstamp.vercel.app/proof) |
| 🏦 **An issuer who stays solvent** | Floor + Upside = the deposit at every price. No borrow, nothing to liquidate | [`PayoffCircuit`](src/PayoffCircuit.sol) |
| 🔑 **An admin who could pause or seize** | There is no owner on any contract, and the interpreter's beacon is renounced | `owner() == 0x0` |
| 🤖 **A keeper to settle on time** | `observe` is permissionless; `settleFallback` covers a feed that never publishes | §4.5 |
| 🔮 **A price oracle** | Series #1–#3 and #5 settle against **Chainlink**. Series #4 cannot, and says so in the contract's own name | [the eight routes](https://xstamp.vercel.app/proof#oracle) |

## X Layer and TapeOut, used end-to-end

Take any one of these away and the design stops working.

| Capability | What Stamp does with it | Live |
|---|---|---|
| **TapeOut circuits** | Every settlement calls the processor's `eval` **on chain, in the settling transaction** — not a cached answer | [`PayoffCircuit`](src/PayoffCircuit.sol) |
| **TapeOut processor factory** | We bought BEM, created **CPU #436** and taped out seven circuits on it | [`0xCc42b53B…B958a`](https://www.oklink.com/x-layer/address/0xCc42b53B967F341534F285010F4ffF67107B958a) |
| **Transistors** | **834** minted and burned, one per gate — `mintPrice` is a `createCPU` parameter we set to zero | [EVIDENCE.md](EVIDENCE.md) |
| **REF composition** | Circuit #5 is `min(a,b)` from two references and nothing else — **0 transistors burned**, still reporting its resolved **385** gates | §3.21 |
| **A circuit we did not write** | Series #1 settles against Cerebr's circuit 16. No whitelist, no review, no permission asked | [`0x7527…a903`](https://www.oklink.com/x-layer/address/0x752706fF54C93C2Bd699578b31D58c459138a903) |
| **DeWEB (TAP-10)** | The **whole application** published into circuit #2's ERC-6551 container, name activated | [`2-2-436.tapekit.org`](https://2-2-436.tapekit.org/) |
| **Chainlink on X Layer** | `OKB / USD` is free and open — which is why series #5 has nothing of ours in its price path | [`0x4Ff3…e7BE`](https://www.oklink.com/x-layer/address/0x4Ff345b18a2bF894F8627F41501FBf30d5C5e7BE) |
| **A real tokenised equity** | Series #4 escrows real **wNVDAx**, bought on this chain — not a stand-in | [`0xEC10…04ad`](https://www.oklink.com/x-layer/address/0xEC10A1C759B7Ba6d292E2fa6DaBe08040f8c04ad) |
| **TapeSend** | Implemented to TAP-10 Part III, and **refusing to send** — the hub fails the spec's own §13.8 check here | [`tools/tapesend.py`](tools/tapesend.py) |

## Proven on X Layer mainnet

Everything below is mainnet. There is no testnet deployment of this project.

| | |
|---|---|
| Series created | **5** — 3 settled end to end, 2 open with legs resting on both |
| Circuits taped out | **7**, on our own processor |
| Settlements against a **stranger's** circuit | **1** — series #1, Cerebr's circuit 16 |
| Offers taken by a wallet **outside this project** | **1** — series #4's entire upside leg, 1 Dec 2026, by [`0x3078…5785`](https://www.oklink.com/x-layer/address/0x30785a75D4b27c97B2326a6880c9782286eb5785) |
| Legs minted, burned and paid | **600,000,000** units across three complete lifecycles |
| Conservation error | **1 unit** per settlement — the predicted dust, not a leak |
| Author fee paid by the contract | **3 times**, twice against real tokenised NVIDIA |
| Total spent building all of it | **0.130746 OKB ≈ $11.39**, and 0.15 BEM — three quarters of it hosting |

```bash
# count them yourself — no key, no account, no clone
cast call 0x162942242A8DFED144fD7a756AA8c6c6849f999C "seriesCount()(uint256)" \
  --rpc-url https://rpc.xlayer.tech                      # 5

cast call 0xf70d1ed4f62CF3780157B0b421b7E2F45bD0991C "owner()(address)" \
  --rpc-url https://rpc.xlayer.tech                      # 0x0 — the interpreter is frozen
```

### Series #4 — a real equity, and a fee that paid itself

Not a stand-in: series #4 escrows **real wrapped NVIDIA**, bought on this chain, split at $156.00 by circuit #6.

| | transaction | outcome |
|---|---|---|
| **created** | [`0xa56c35f9…`][n1] | deployed at the address `predict()` named, before it existed |
| **minted + offered** | [`0xac0b937c…`][n2] | `13,241,584,659,653,276` in → `13,175,376,736,355,010` of claims out |

The `66,207,923,298,266` difference is exactly **0.50% to `ownerOf(6)`** — the author fee, paid by the contract, unprompted, on a real tokenised equity. It observes on 2 March 2027.

### Series #1 — a complete lifecycle against a circuit we have never read

Nothing was whitelisted, reviewed or bonded, and no permission was asked for.

| | transaction | outcome |
|---|---|---|
| **minted + offered** | [`0x117ac815…`][t1] | one deposit → two claims, the upside on the book |
| **taken** | [`0xe20254ca…`][t2] | a **second wallet** paid for it |
| **observed** | [`0x0b7e1f74…`][t3] | Cerebr's circuit 16 evaluated on chain, in this transaction |
| **both legs claimed** | [`0xdb2623c7…`][t4] · [`0xdbec125e…`][t5] | by the wallets that held them |

```
settled      $61,876  ->  w = 0.001956947162426614     settledByFallback: false
floor        100,000,000 burned  ->        195,694 paid
upside       100,000,000 burned  ->     99,804,305 paid
                                     ---------------
                                          99,999,999   against a 100,000,000 deposit
left behind  1 unit
```

That unit is the **predicted** dust: the legs are burned by different people at different times, so neither payout can be the other's remainder and both floor independently. There is no sweep for it, because a sweep would be a privileged withdrawal and this protocol has none.

**Series #2 matched its rehearsal to the last digit** — the $50,000 BTC collar settled at $59,425.28 → `w = 0.841392754060224873`, identical to the fork run made before any money moved.

### Live on mainnet

| | Address | What |
|---|---|---|
| **StampFactory** | [`0x16294224…f999C`][f] | permissionless, deterministic series creation |
| **StampLens** | [`0xeC6dD808…9De7`][l] | read the whole instrument with no account |
| **Stamp processor** | [`0xCc42b53B…B958a`][c] | CPU #436 — ours, 7 circuits |
| **NVDA attestor** | [`0xeC6799AD…C4E8`][a] | author-operated, and says so in `description()` |
| Series **#1** | [`0x752706fF…a903`][s1] | settled — **a stranger's circuit** |
| Series **#2** | [`0x865a6a75…1cC6`][s2] | settled — the $50,000 BTC collar |
| Series **#3** | [`0xeB8A7e01…8d70`][s3] | open — 1,004.95 legs resting |
| Series **#4** | [`0xEC10A1C7…04ad`][s4] | open — **real wrapped NVIDIA** |
| Series **#5** | [`0xD1b9a66A…99AD`][s5] | open — settles against Chainlink |

The CREATE2 deployer is [`0x58a446b2…8fE4`](https://www.oklink.com/x-layer/address/0x58a446b2D88eD67ac4151C50756E80E64D5D8fE4); every address above is reachable from the factory with `seriesAt(i)`.

## Architecture

```mermaid
---
config:
  flowchart:
    nodeSpacing: 34
    rankSpacing: 76
    padding: 8
    useMaxWidth: true
---
flowchart LR
    subgraph anyone["Anyone can act"]
        MK["🧑 Maker<br/>names a price"]
        TK["🧑 Taker<br/>buys the other half"]
        UI["🌐 Front end<br/>no backend, no keys"]
    end

    subgraph stamp["Stamp · deployed, and ownerless"]
        FAC["<b>StampFactory</b><br/>CREATE2 from the terms digest"]
        SER["<b>StampSeries</b> — the vault<br/>open · take · observe<br/>challenge · claim · redeem"]
        CLM["<b>StampClaim</b> ×2 — floor and upside<br/>ordinary ERC-20s, yours to hold or move"]
        LENS["<b>StampLens</b> — read-only<br/>terms · health · payoff curves"]
    end

    subgraph xlayer["X Layer"]
        CPU["🔲 <b>TapeOut CPU #436</b><br/>our processor · 7 circuits"]
        BEA[("Circuit beacon<br/>ownership renounced")]
        CL["Chainlink feeds<br/>BTC/USD · OKB/USD"]
        DW["<b>DeWEB SiteRegistry</b><br/>the whole app, in circuit #2's container"]
    end

    MK -->|"open · cancel"| SER
    TK -->|"take · claim"| SER
    SER -->|"mints · burns"| CLM
    UI -->|"eth_call only"| LENS
    UI -.->|"served from"| DW
    FAC -->|"deploys"| SER
    SER -->|"eval, in the settling tx"| CPU
    CPU -.->|"delegatecalls"| BEA
    SER -->|"getRoundData(id)"| CL
    LENS -.-> SER

    style FAC fill:#D97706,stroke:#B45309,color:#FFFFFF
    style SER fill:#D97706,stroke:#B45309,color:#FFFFFF
    style CLM fill:#D97706,stroke:#B45309,color:#FFFFFF
    style CPU fill:#2563EB,stroke:#1D4ED8,color:#FFFFFF
    style BEA fill:#2563EB,stroke:#1D4ED8,color:#FFFFFF
    style DW fill:#2563EB,stroke:#1D4ED8,color:#FFFFFF
    style stamp stroke:#D97706
    style xlayer stroke:#2563EB
```

Everything that decides anything is in the amber box, and none of it has an owner. `CircuitPin`, `PayoffCircuit`, `Observation` and `Decode` are **libraries inside the vault**, not separate deployments — the conservation clamp is arithmetic in `StampSeries`, which is the whole point of it.

The front end is a convenience: it holds no keys, runs no backend and stores nothing, and every figure on it is an `eth_call` from your own browser. Taking, minting, cancelling and claiming are all callable straight from the chain with `cast`.

## User flows

### The maker — keep the floor

```
1. approve the collateral to the series
2. open(amount, askPerLeg, quote)      both legs minted; floor to you,
                                       upside escrowed at your price
3. walk away
4. cancel(amount) to pull the offer;   claimSenior(amount, to) after settlement
```

### The taker — buy the upside

```
1. approve the quote asset to the series
2. take(maker, amount, maxCost)        maxCost is the exact quoted cost,
                                       so a changed ask reverts
3. observe(proofs)                     anyone may call it, at the named instant
4. claimJunior(amount, to)
```

Neither side needs the other to be online, and neither needs us.

## There is no host

Not a copy of the pitch, not a screenshot — **the application**, served from a circuit's own container. No server, no DNS, nobody to ask.

```
tape://2.2.436.tape          circuit #2 · area code 2 (X Layer) · processor #436
https://2-2-436.tapekit.org  the same thing, through a gateway
```

**55 files, 1,861,820 bytes** written into circuit #2's ERC-6551 container through TapeOut's `SiteRegistry`. [`deweb.json`](deweb.json) lists every path with the SHA-256 of its bytes, and `./verify.sh` reads each one back from the chain and compares.

It is worth the gas for one reason that has no off-chain equivalent: **the container is bound to the circuit NFT, and the circuit NFT is the revenue-bearing asset.** Sell a strike on TapeOut's market and the interface goes with it — not a fee stream and a dead link.

**What we deliberately did not publish is the term sheet.** DeWEB attests the hash a publisher *declared*, so a dishonest author could publish a flattering one with a perfectly correct hash. Stamp renders its term sheet from the chain instead. Good host, bad integrity anchor ([§2.10](ARCHITECTURE.md#210-why-the-term-sheet-is-derived-from-the-chain-not-published-to-it)).

## The business

**A strike is not a setting. It is a chip you own.**

Tape one out for **eleven cents, once**. After that, everyone who ever builds an instrument on it pays you **up to 0.50% of every deposit**, forever, straight from the contract. It is an NFT, so you can sell it — and the interface goes with it.

**Stamp takes nothing.** No protocol fee, no owner, no treasury, and no key to add one. The only way we earn is by writing payoffs people choose to use.

| Who | What they pay | Why they come back |
|---|---|---|
| **Circuit authors** — the wedge | eleven cents, once | they get paid with no invoice and no permission, and the strike is sellable |
| **Holders of tokenised stock** | the author fee, and gas | the alternative is hold-all, sell-all, or a loan that can liquidate them |
| **Buyers of exposure** | the maker's ask | no margin call, because there is no margin |

**How we reach the authors, who are the only group that has to be reached:** **209** public projects are already building on TapeOut — measured 7 Dec, up from 119 on 29 Nov — every one of them already knows how to tape out a circuit, and two already pay their circuit's author. They are on GitHub and X today. The pitch is one sentence — *tape out a payoff, and everyone who builds on it pays you.*

Two things stated plainly: the fee has fired **three times on mainnet and every time it paid us**, because we wrote all three circuits — the point is that the path executes unprivileged. And **0.50% is a ceiling, not a price**: `min(x, K)` is 112 gates, so anyone can undercut us for the same eleven cents, and nothing here can stop them.

Market size, and what would have to be true for this to fail: [BUSINESS.md](BUSINESS.md).

## Build and run

Needs [Foundry](https://book.getfoundry.sh/getting-started/installation), Node 20+ and Python 3. `forge-std` is a submodule.

```bash
git clone --recurse-submodules https://github.com/Madhav-Gupta-28/Stamp && cd Stamp

forge build && forge test              # 372 tests, against real X Layer state
cd web && npm i && npm test            # 49 front-end tests
cd web && npm run dev                  # the app, on :3000
```

Then the one that checks this README against reality:

```bash
./verify.sh              # 101 checks — the repo's own proofs, plus every pinned X Layer fact
./verify.sh --offline    # the local proofs alone, no RPC
./verify.sh --full       # adds the every-processor census and TAP-02 conformance (~8 min)
```

It re-derives every number here and asks **live X Layer, anonymously**, whether the claims hold. Non-zero exit if anything disagrees.

<details>
<summary><b>Prove a circuit yourself — no key, no funds</b></summary>

```bash
python3 tools/compile_instruments.py        # compiles min(x,K), then checks all 16,777,216
                                            # inputs against TAP-02's reference implementation
python3 tools/conform.py                    # the TAP-02 conformance run on X Layer — 37/37
python3 tools/census.py                     # every processor the factory lists, 437/437
```

`make` is the shorter door — build, suite, size limits, exhaustive circuit proofs. `make help` lists the rest.

</details>

<details>
<summary><b>Take a live offer with cast</b></summary>

```bash
S=0xeB8A7e010E725026a0d5D51545e139213FAC8d70   # series #3
Q=0x2a3074DB80DC6E6B68ff88Ef0E56833bCEA52121   # sQUOTE — public faucet
M=0x3Db269371064CE030856778340E2053a2d77e5fa   # the maker resting the offer

cast send $Q "mint(address,uint256)" $YOU 10000000 …   # the token's own public mint
cast send $Q "approve(address,uint256)" $S 10000000 …
cast send $S "take(address,uint256,uint256)" $M 1000000 1000000 …
```

The front end builds exactly these calls. Nothing in it is privileged.

</details>

`tools/deweb_manifest.py --check` compares `deweb.json` to a local `DEWEB=1` build and `--chain` compares it to what `SiteRegistry` declares. `generateBuildId` is pinned, so an unchanged rebuild is byte-identical and the three copies can be compared at all.


## Tech stack

- **Contracts** — Solidity 0.8.28 · Foundry · `StampFactory` · `StampSeries` · `StampLens` · `CircuitPin` · `PayoffCircuit` · `Observation` · `Decode`
- **X Layer** — TapeOut (TAP-02 circuits, processor factory, transistors, REF composition) · DeWEB (TAP-10) · ERC-6551 containers · Chainlink push feeds · Multicall3
- **Tooling** — Python 3 for the circuit compiler, the exhaustive prover, the TAP-02 conformance run, the processor census and the DeWEB publisher
- **Front end** — Next.js 15 · wagmi v2 · viem · static export, no backend, no database, no indexer · CSP with `frame-ancestors 'none'`
- **Quality** — **421 tests**: 186 unit, 176 against real mainnet state, 10 invariants at 16,384 sequences each, 49 front-end. Plus **101 live checks** in `./verify.sh`, and `make sizes` fails the build on an EIP-170 overrun
- **Proving** — every circuit is checked on **all 16,777,216** inputs against TAP-02's reference implementation, against the deployed contract's own well-formedness check, and again on X Layer's frozen interpreter


## Security notes

- **The vault enforces that a split is all the circuit can choose.** The clamp is computed outside the circuit, so a malicious netlist can only misallocate between two claim classes who both chose it.
- **Two orthogonal pins** — the interpreter and the netlist bytes. Either one moving stops settlement instead of changing it.
- **Untrusted returndata never reverts.** `abi.decode` throws on five shapes a hostile callee can produce; [`Decode.sol`](src/Decode.sol) reports instead, so a hostile quote token cannot brick a read.
- **`maxCost` is the exact quoted cost**, re-read immediately before signing, so a changed ask reverts rather than overpaying.

Claims can be held shut about 25 days by repeated legitimate challenges — accepted and bounded both ways, pinned by `test/unit/ChallengeGrief.t.sol`. Both audit passes are in [AUDIT.md](AUDIT.md).

## Repository layout

```
src/              the protocol — vault · factory · lens · pins · conservation clamp
test/             unit · fork against real mainnet state · invariant · 372 in all
tools/            the circuit compiler and exhaustive prover · TAP-02 conformance ·
                  processor census · term-sheet renderer · the DeWEB publisher
web/              the front end — Next.js, reads the chain directly, 49 tests
site/             the earlier single-file page, kept because tools/site_check.mjs
                  drives its own JavaScript against live X Layer in Node
script/           the mainnet deployment, three phases, refusing any chain but 196
brand/            the mark — a payoff curve pressed into a DIP package
```

[`ARCHITECTURE.md`](ARCHITECTURE.md) — the specification, complete enough to build this from an empty directory. §16 lists every claim this project got wrong and how it was caught.
[`EVIDENCE.md`](EVIDENCE.md) — every claim mapped to the mainnet transaction or test that proves it.
[`AUDIT.md`](AUDIT.md) — the two audit passes. [`DEPLOYMENTS.md`](DEPLOYMENTS.md) — addresses, settlements, costs, caveats. [`BUSINESS.md`](BUSINESS.md) — who pays and what for.

## What it does not do

A build that hides its edges is not worth trusting. [`/proof`](https://xstamp.vercel.app/proof) says the same on the site.

- **No outside wallet has been through a full lifecycle yet.** One has taken an offer — [`0x3078…5785`](https://www.oklink.com/x-layer/address/0x30785a75D4b27c97B2326a6880c9782286eb5785) bought series #4's entire upside leg on 1 December and still holds it — but series #4 does not observe until 2027-03-02, so no stranger has yet settled or claimed. All three settled lifecycles were driven by two wallets, both ours.
- **Series #4 settles against a price we publish**, because all eight third-party equity feeds on X Layer are paywalled or absent. Series #1–#3 and #5 use Chainlink.
- **Series #1–#3 and #5 hold an openly mintable stand-in.** WBTC has about $126 of liquidity on this chain. Series #4 is the exception.
- **A mis-declared exponent settles plausibly rather than failing loudly.** The protection is disclosure, not detection.
- **Latched circuits are refused at registration** — a latch needs a keeper, and this design refuses to have one.
- **Chainlink Data Streams is implemented and gated off**, because a signed report needs credentials that never arrived.
- **The deployed factory is one commit behind `src/`**, and `verify.sh` does not compare bytecode to source.
- **TapeSend cannot be used on X Layer by its own specification**, so it is implemented in full and refusing.

## Roadmap

- **A market for the two halves.** The invariant an AMM would need is already live: `redeem` turns one of each back into the deposit at any time, before settlement or after, with no phase guard — which makes `P(Floor) + P(Upside) = P(deposit)` an arbitrage rather than a hope.
- **More strikes, and strikes somebody else wrote.** The fee path already pays `ownerOf(circuitId)`, so a third-party author needs nothing from us. The 209 projects already building on TapeOut all know how to tape out a circuit.
- **More assets.** The design is asset-agnostic; what it needs is a float deep enough that a position of size can be unwound, which is a chain problem rather than a protocol one.
- **The Data Streams path**, which is the only step whose dependency was ever outside our control.

## The headline finding

Every published description of TapeOut's processors — its own TAP-02 and TAP-10, and Cerebr's README — says the interpreter behind the beacon can be replaced. **On X Layer that stopped being true on 22 October 2026**: both circuit beacons had their ownership renounced, and the beacon address inside every processor proxy is fixed at construction, in a 295-byte runtime holding one `DELEGATECALL`, one `CREATE2` and no `SSTORE`.

So the interpreter is frozen for every processor on the chain, and TAP-02's one remaining open question is already answered by a mechanism the specification does not mention. Written up in [§3.2](ARCHITECTURE.md#32-the-interpreter-is-immutable--and-this-is-new), filed upstream as [TAPs#107](https://github.com/TapeOutProtocol/TAPs/pull/107).

## Licence and credit

[MIT](LICENSE). Three debts, kept because their licences require it and because they are real:

- The **interpreter pin** is [Stego](https://github.com/kvzuobai/stego)'s pattern — MIT, © 2026 Stego contributors. Ours is independent and adds the netlist pin, but the idea came from reading theirs.
- [`tools/tap02/`](tools/tap02/) is TapeOut's own TAP-02 reference implementation and vectors — MIT and CC0, kept **byte-identical to upstream**, so a disagreement means the chain and the specification disagree rather than that our decoder is wrong.
- The payoff primitive and the conservation proof come from **Aarka**, our own prior work ([§2.7](ARCHITECTURE.md#27-honest-prior-art)).

<div align="center">

🌐 **[Live app](https://xstamp.vercel.app)** · ⛓️ **[From the chain](https://2-2-436.tapekit.org/)** · 📄 **[Architecture](ARCHITECTURE.md)** · 🧾 **[Evidence](EVIDENCE.md)** · 💼 **[Business](BUSINESS.md)** · 🇨🇳 **[中文](README.zh.md)**

</div>

[t1]: https://www.oklink.com/x-layer/tx/0x117ac815ff5cb99a2ae2a57d6115ef3184fd13c440fb50ccbb518d9e2261a5f3
[t2]: https://www.oklink.com/x-layer/tx/0xe20254ca17d209f28057ec44ffbb7f5d9dca296c126302cf1f453906cf441415
[t3]: https://www.oklink.com/x-layer/tx/0x0b7e1f741adadebcb5433240c282f8e682693747129c0b2343f6b7d38546614c
[t4]: https://www.oklink.com/x-layer/tx/0xdb2623c77d37651929607badc1f6d7ef9eea96296cbab7933173964c5af9dc6e
[t5]: https://www.oklink.com/x-layer/tx/0xdbec125e557d4c5eeda58c86e35838c80046b5c0fb95e68aa46c328808b4716f
[f]: https://www.oklink.com/x-layer/address/0x162942242A8DFED144fD7a756AA8c6c6849f999C
[l]: https://www.oklink.com/x-layer/address/0xeC6dD80879aC41aDbC2e3c9d7a6f5DE4Fa669De7
[c]: https://www.oklink.com/x-layer/address/0xCc42b53B967F341534F285010F4ffF67107B958a
[a]: https://www.oklink.com/x-layer/address/0xeC6799ADF9779Ca3709c372bba507aFaeDAeC4E8
[s1]: https://www.oklink.com/x-layer/address/0x752706fF54C93C2Bd699578b31D58c459138a903
[s2]: https://www.oklink.com/x-layer/address/0x865a6a7575fA788e4C591904E694a93F605e1cC6
[s3]: https://www.oklink.com/x-layer/address/0xeB8A7e010E725026a0d5D51545e139213FAC8d70
[s4]: https://www.oklink.com/x-layer/address/0xEC10A1C759B7Ba6d292E2fa6DaBe08040f8c04ad
[s5]: https://www.oklink.com/x-layer/address/0xD1b9a66A8f8377Ad2bbcc4F5c4a5Cb01028199AD
[n1]: https://www.oklink.com/x-layer/tx/0xa56c35f9c9fe2c6b318dcb559fdae84cb85ccb21be2fe71ee45f07e2c062460d
[n2]: https://www.oklink.com/x-layer/tx/0xac0b937cc6635d7c894f0da7edd73e1e79b463b9c3673ad9c9a97ed89039df2b
