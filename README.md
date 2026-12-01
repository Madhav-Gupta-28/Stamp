<div align="center">

<img src="brand/stamp-badge.svg" width="72" height="72" alt="Stamp">

# Stamp

### Hold it. Sell it. Or split it — on X Layer.

**A tokenised share can only be held or sold, so you own all of the upside and all of the downside bundled together.** Stamp is the third option: split one deposit into a **floor** and the **upside**, keep the half you want and sell the other for cash today. Nothing is borrowed, so there is nothing to liquidate. The payoff is not Solidity you have to audit — it is a **logic circuit taped out on TapeOut**, proved on all 16,777,216 inputs before a transistor is spent, behind an interpreter whose ownership is renounced.

![tests](https://img.shields.io/badge/tests-421%20passing-2ea44f)
![checks](https://img.shields.io/badge/verify.sh-101%20checks-2ea44f)
![mainnet](https://img.shields.io/badge/X%20Layer-5%20series%2C%202%20settled-1D4ED8)
![deweb](https://img.shields.io/badge/served%20from-tape%3A%2F%2F2.2.436.tape-1D4ED8)
![licence](https://img.shields.io/badge/licence-MIT-lightgrey)

🌐 **[Live app](https://xstamp.vercel.app)** · ⛓️ **[The same app, from the chain](https://2-2-436.tapekit.org/)** · 📄 **[Architecture](ARCHITECTURE.md)** · ✅ **[Verify on-chain](https://xstamp.vercel.app/proof)** · 🇨🇳 **[中文](README.zh.md)**

</div>

---

## For judges — X Layer TapeOut Accelerate

| | |
|---|---|
| **Demo video** | *(paste the link here before submitting — the form and the judging criteria both ask for it)* |
| **Try it, no wallet** | [/app](https://xstamp.vercel.app/app) — name a price; TapeOut's interpreter runs the netlist and returns the split |
| **Take a live offer** | [/orders](https://xstamp.vercel.app/orders) — three rest on mainnet at 1 sQUOTE a leg, quote asset has a public faucet |
| **Processor + circuit IDs** | [`0xCc42b53B967F341534F285010F4ffF67107B958a`](https://www.okx.com/web3/explorer/xlayer/address/0xCc42b53B967F341534F285010F4ffF67107B958a) — CPU #436. Circuits **#1** reference collar · **#2** $50,000 BTC collar · **#3** cmp24 · **#4** mux24 · **#5** min24, REF-composed · **#6** $156.00 NVDA collar · **#7** $70.00 OKB collar. **834** transistors burned |
| **A real equity** | Series #4 escrows real **wNVDAx**, split at $156.00 by circuit #6 |
| **Served from the chain** | **`tape://2.2.436.tape`** — the whole app, 55 files, in circuit #2's container |
| **A stranger's silicon** | Series #1 settles against **Cerebr's circuit 16** — never written, never read by us |
| **Upstreamed** | [TAPs#107](https://github.com/TapeOutProtocol/TAPs/pull/107) — TAP-02 says its X Layer contracts have not been read. We read them |
| **Built during the event** | First commit **2026-11-19** — `git log --reverse` |
| **Check every claim** | `./verify.sh` — **101 checks** against live X Layer, non-zero exit on divergence |

## The problem

A share is sold to you as one thing. Hold it and you take the whole fall; sell it and you are out, because **you cannot be half out**.

On X Layer there are three ways to change that, and every one takes something away:

| What you can do with a share | What you keep | What it costs you |
|---|---|---|
| **Hold it** | all of the upside | all of the downside, with no protection at any price |
| **Sell it** | cash, today | the position — and you cannot be half out |
| **Borrow against it** | the shares, plus cash | a debt that can be liquidated |
| **Split it** *(Stamp)* | whichever half you want, cash for the other | the half you sold, and nothing beyond it — **there is no debt** |

Lending is not a straw man. Kamino, NestUSD (65% LTV), Kraken's vaults and Bybit all take tokenised stock, and on 22 November 2026 **Levra** deployed Morpho markets to X Layer against `0xa8ddb5Cd…50D5` — the exact token series #4 escrows — at a 62.5% liquidation threshold. All eight read **zero supplied**, so the debt route here exists, cannot be drawn, and still liquidates. Two `cast` calls prove it in [BUSINESS.md](BUSINESS.md).

And the shares themselves sit still. Measured live on the landing page, and again on 1 December 2026:

> **$72.2M** of tokenised NVIDIA exists on X Layer. **$4,066** of it is in a market — 26.30 shares across every Uniswap v4 pool combined. **One share in every eighteen thousand.**

## What Stamp is

Stamp is a vault that turns one deposit into **two bearer claims**, with no borrowing anywhere in it.

The maker calls `open` once. It mints both halves, hands the **floor** to the maker and puts the **upside** on the book at a price the maker names. A taker pays that price and holds the other half. At a named instant a circuit decides how the deposit divides, and each side burns its claim for its share.

Three things make that safe to do without trusting anybody:

- **Floor + Upside = the deposit at every price.** Solvent by construction — no option writer, no counterparty, no debt, so nothing a price move can seize.
- **The payoff is a chip, not a document.** A netlist has no opcode for the clock, the caller or storage, and the interpreter running it has had its ownership **renounced**. "Neither side can change the terms" is a property of the chain, not a promise.
- **The terms are in the address.** CREATE2 from a digest of the terms, so a different strike or fee is a *different address*. "Unchanged" is arithmetic.

> 🔓 **Try it** — [xstamp.vercel.app/app](https://xstamp.vercel.app/app). No login, no backend, no wallet needed to price one. Type a settlement price and TapeOut's interpreter answers — the same call the vault makes when it settles, not a model of it.

## The one invariant

```
w = min(num, den) · 1e18 / den          ≤ 1e18 for every number a circuit can return

floor pays  w · deposit
upside pays the rest
```

The circuit returns **one number**. The vault clamps it against a denominator the instrument declared and does the division itself, with the junior leg as the remainder — so **conservation is arithmetic outside the circuit**, not a property the circuit is trusted to have.

That is what lets the vault accept a payoff written by a stranger with no whitelist, no review, no bond and no curator. The worst a malicious or simply broken netlist can do is misallocate between two claim classes who both chose that instrument. It is 40 lines, [`src/PayoffCircuit.sol`](src/PayoffCircuit.sol).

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
| **TapeOut processor factory** | We bought BEM, created **CPU #436** and taped out seven circuits on it | [`0xCc42b53B…B958a`](https://www.okx.com/web3/explorer/xlayer/address/0xCc42b53B967F341534F285010F4ffF67107B958a) |
| **Transistors** | **834** minted and burned, one per gate — `mintPrice` is a `createCPU` parameter we set to zero | [EVIDENCE.md](EVIDENCE.md) |
| **REF composition** | Circuit #5 is `min(a,b)` from two references and nothing else — **0 transistors burned**, still reporting its resolved **385** gates | §3.21 |
| **A circuit we did not write** | Series #1 settles against Cerebr's circuit 16. No whitelist, no review, no permission asked | [`0x7527…a903`](https://www.okx.com/web3/explorer/xlayer/address/0x752706fF54C93C2Bd699578b31D58c459138a903) |
| **DeWEB (TAP-10)** | The **whole application** published into circuit #2's ERC-6551 container, name activated | [`2-2-436.tapekit.org`](https://2-2-436.tapekit.org/) |
| **Chainlink on X Layer** | `OKB / USD` is free and open — which is why series #5 has nothing of ours in its price path | [`0x4Ff3…e7BE`](https://www.okx.com/web3/explorer/xlayer/address/0x4Ff345b18a2bF894F8627F41501FBf30d5C5e7BE) |
| **A real tokenised equity** | Series #4 escrows real **wNVDAx**, bought on this chain — not a stand-in | [`0xEC10…04ad`](https://www.okx.com/web3/explorer/xlayer/address/0xEC10A1C759B7Ba6d292E2fa6DaBe08040f8c04ad) |
| **TapeSend** | Implemented to TAP-10 Part III, and **refusing to send** — the hub fails the spec's own §13.8 check here | [`tools/tapesend.py`](tools/tapesend.py) |

## Proven on X Layer mainnet

Everything below is mainnet. There is no testnet deployment of this project.

| | |
|---|---|
| Series created | **5** — 2 settled end to end, 3 resting with live offers |
| Circuits taped out | **7**, on our own processor |
| Settlements against a **stranger's** circuit | **1** — series #1, Cerebr's circuit 16 |
| Legs minted, burned and paid | **400,000,000** units across two complete lifecycles |
| Conservation error | **1 unit** per settlement — the predicted dust, not a leak |
| Author fee paid by the contract | **2 times**, once against real tokenised NVIDIA |
| Total spent building all of it | **0.129253 OKB ≈ $11.09**, and 0.15 BEM |

```bash
# count them yourself — no key, no account, no clone
cast call 0x162942242A8DFED144fD7a756AA8c6c6849f999C "seriesCount()(uint256)" \
  --rpc-url https://rpc.xlayer.tech                      # 5

cast call 0xf70d1ed4f62CF3780157B0b421b7E2F45bD0991C "owner()(address)" \
  --rpc-url https://rpc.xlayer.tech                      # 0x0 — the interpreter is frozen
```

### Series #1 — the whole thesis, in four transactions

A vault settled real money against a payoff **we have never read**. Nothing was whitelisted, reviewed or bonded, and no permission was asked for.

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

That one unit is the **predicted** dust: the two legs are burned by different people at different times, so neither payout can be the other's remainder and both floor independently ([§8.3](ARCHITECTURE.md#83-rounding-has-exactly-one-safe-direction)). There is no sweep function for it, because a sweep would be a privileged withdrawal and this protocol does not have one.

**Series #2 matched the rehearsal to the last digit** — the $50,000 BTC collar settled at **$59,425.28 → w = 0.841392754060224873**, identical to the fork run made before any money moved. **Series #4 carries a real equity and a real fee:** `13,241,584,659,653,276` units of wNVDAx in, `13,175,376,736,355,010` of claims out, the `66,207,923,298,266` difference being exactly **0.50% to `ownerOf(6)`** — paid by the contract, unprompted.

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

The CREATE2 deployer is [`0x58a446b2…8fE4`](https://www.okx.com/web3/explorer/xlayer/address/0x58a446b2D88eD67ac4151C50756E80E64D5D8fE4); every address above is reachable from the factory with `seriesAt(i)`.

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

Not a copy of the pitch, not a screenshot — **the application**, served out of a circuit's own container, with no server, no DNS and nobody to ask.

```
tape://2.2.436.tape          circuit #2 · area code 2 (X Layer) · processor #436
https://2-2-436.tapekit.org  the same thing, through a gateway
```

**55 files, 1,862,980 bytes** — every page, every JavaScript chunk, the stylesheet, and a prerendered page for each instrument — written into circuit #2's ERC-6551 container through TapeOut's `SiteRegistry` (TAP-10). [`deweb.json`](deweb.json) lists each path with the SHA-256 of its bytes, and `./verify.sh` reads every one back from the chain and compares.

Why it is worth the gas:

1. **It turns a promise into a thing you can test.** Take our domain, our account, or us away — the page is in a container bound to an NFT, and a conforming client verifies each file against the chain rather than trusting whoever served it.
2. **It travels with the asset, which is the business model.** The container is bound to the circuit NFT, and the circuit NFT is the revenue-bearing asset. Sell a strike on TapeOut's market and the interface goes with it — not a fee stream and a dead link.
3. **It removes the last thing we operate.** Series #5 took our oracle out of the price path; this takes our host out of the delivery path.

**And what we deliberately did not publish: the term sheet.** DeWEB attests the SHA-256 a publisher *declared*, so a dishonest author could publish a flattering term sheet with a perfectly correct hash. Stamp renders its term sheet from the chain on every read instead, anchored by `termsDigest`. **DeWEB is a good host and a bad integrity anchor** ([§2.10](ARCHITECTURE.md#210-why-the-term-sheet-is-derived-from-the-chain-not-published-to-it), [§3.13](ARCHITECTURE.md#313-deweb-is-live-free-to-activate-and-almost-unused)).

## The business

**A strike is not a setting, it is a chip you own.**

| | | |
|---|---|---|
| **to tape one out** | 0.0013 OKB | about eleven cents, once, and it exists forever |
| **you hold** | the NFT | `ownerOf(id)` — nobody can take it or dilute it |
| **you earn** | up to 0.50% | of everything anyone ever mints against your strike |
| **Stamp takes** | nothing | no protocol fee, no owner, no treasury, and no key to add one |

The fee is in the terms, so it is in the terms digest, so it is **in the series' address**. Not discretionary, not upgradeable, not ours to redirect — `_tryPay` sends it to whoever holds the NFT at the time of the deposit.

### Who pays, and why they come back

| Who | What they get | What they pay | Why they keep using it |
|---|---|---|---|
| **Circuit authors** — the wedge | a payoff anyone may build on, that pays them whenever it is used | one tape-out: **eleven cents** | the fee accrues with no invoice and no permission, and the strike is an NFT they can **sell** — with its interface attached |
| **Holders of tokenised stock** | the half of their position they actually want, and cash for the other | the author fee on what they deposit, and gas | the alternative is hold-all, sell-all, or a loan that can be liquidated |
| **Buyers of exposure** | the rise, for a fraction of the price of the share | the maker's ask | there is no margin call, because there is no margin |

**How we reach the first group, which is the only one that has to be reached.** There are **119 public projects building on TapeOut**, measured on 29 November, and every one of them already knows how to tape out a circuit. Two of them already pay their circuit's author, so the market is proven rather than hypothetical. They are on GitHub and X today, and the pitch is one sentence:

> *Tape out a payoff. Everyone who ever builds an instrument on it pays you. You do not need our permission, we never review your circuit, and we cannot change your terms.*

That is credible because it is already true in deployed code, and the cost of accepting it is eleven cents.

**It has fired twice on mainnet, and both times it paid us**, because we wrote both circuits. Disclosed rather than dressed up: the point is that the path executes unprivileged, and on an instrument whose circuit somebody else taped out the identical path pays *them*.

**0.50% is the ceiling, not the price.** `min(x, K)` is 112 gates; anyone can tape out the identical netlist for the same eleven cents and charge a basis point, and there is no registry to be kept out of and no owner to appeal to. The cap makes the worst case knowable before anyone deposits. Competition decides the rest — competition we deliberately cannot block.

Sized honestly, with the market data and what would have to be true for this to fail: [BUSINESS.md](BUSINESS.md).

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

## What it costs

Measured against the two wallets' live balances, not estimated.

| | |
|---|---|
| Deploy the protocol and run series #1 end to end | 0.000444 OKB |
| Seven tape-outs (circuits #1–#7, 0.0013 each) | 0.009100 OKB |
| Buy BEM for the processor and its transistors | 0.017200 OKB |
| Everything else — gas, the attestor, series #3–#5 and their offers | 0.004622 OKB |
| **Publishing the application to DeWEB** | **0.097887 OKB** |
| **Total** | **0.129253 OKB ≈ $11.09**, plus 0.15 BEM |

Three quarters of the bill is hosting — the 0.08 container fee once, and then every byte of every republish. **On this chain, publishing the interface costs three times as much as deploying the thing it is an interface to.** The protocol itself, all seven circuits and all five series, cost 0.031 OKB. Full reconciliation in [EVIDENCE.md](EVIDENCE.md).

## Tech stack

- **Contracts** — Solidity 0.8.28 · Foundry · `StampFactory` · `StampSeries` · `StampLens` · `CircuitPin` · `PayoffCircuit` · `Observation` · `Decode`
- **X Layer** — TapeOut (TAP-02 circuits, processor factory, transistors, REF composition) · DeWEB (TAP-10) · ERC-6551 containers · Chainlink push feeds · Multicall3
- **Tooling** — Python 3 for the circuit compiler, the exhaustive prover, the TAP-02 conformance run, the processor census and the DeWEB publisher
- **Front end** — Next.js 15 · wagmi v2 · viem · static export, no backend, no database, no indexer · CSP with `frame-ancestors 'none'`
- **Quality** — 421 tests · 101 live checks in `./verify.sh` · `make sizes` fails the build on an EIP-170 overrun

## Testing

| Suite | Tests | Covers |
|---|---|---|
| [`test/unit/`](test/unit/) | **186** | An audit of the libraries, plus the vault end to end through the genuine beacon-proxy path |
| [`test/fork/`](test/fork/) | **176** | Against **real X Layer mainnet state** — nothing mocked except the tamper cases, which exist to prove the pins fire |
| [`test/invariant/`](test/invariant/) | **10 invariants** | 16,384 random call sequences each, in two suites: one before the observation instant, one from a settled fixture with the legs split across actors |
| [`web/test/`](web/test/) | **49** | Money formatting, locale independence, the four defects that reached a live page once |
| **`./verify.sh`** | **101 checks** | Every claim in this repository, re-run against live X Layer |

Every circuit is proved on **all 16,777,216 inputs** — against TAP-02's reference implementation, against the deployed contract's own well-formedness check, and then asked again on X Layer's frozen interpreter.

## Security notes

- **The vault enforces that a split is all the circuit can choose.** `w = min(num, den)·1e18/den` is computed outside the circuit, so a malicious netlist can only misallocate between two claim classes who both chose it.
- **Two orthogonal pins.** A series pins the interpreter *and* the netlist bytes. Either one moving makes every path revert instead of settling against something else.
- **Untrusted returndata is decoded strictly and never reverts.** `abi.decode` throws on five shapes a hostile callee can produce; [`Decode.sol`](src/Decode.sol) reports instead, so a hostile quote token cannot brick a read.
- **`maxCost` is the exact quoted cost**, so a changed ask reverts rather than overpaying — and the offer is re-read immediately before signing, never from a cache.
- **Claims can be held shut about 25 days** by repeated legitimate challenges. Accepted and bounded both ways: the attack costs one transaction an hour, sustained, and anyone owed money ends it in exactly one. Pinned by `test/unit/ChallengeGrief.t.sol`.

The two audit passes — what was attacked, what was found, what was accepted and why — are in [AUDIT.md](AUDIT.md).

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

Stated plainly, because a build that hides its edges is not worth trusting. [`/proof`](https://xstamp.vercel.app/proof) says the same on the site, and §14 of ARCHITECTURE.md numbers every one.

- **No wallet outside this project has taken an offer.** Both settled lifecycles used two wallets, both ours, and the escrowed balance still equals the full junior supply on all three open series. What *is* third-party is the payoff. Being first costs a stranger gas.
- **Series #4 settles against a price we publish**, because every third-party equity feed on X Layer is paywalled or absent — eight routes, all measured. Series #1–#3 and #5 settle against Chainlink.
- **The collateral on series #1–#3 and #5 is an openly mintable stand-in.** WBTC has about $126 of liquidity on this chain. Series #4 is the exception and holds the real thing.
- **A mis-declared exponent settles plausibly rather than failing loudly**, and the lens cannot catch it. The protection is disclosure, not detection — `expo` is in the digest, hence in the address.
- **Latched (sequential) circuits are refused at registration.** A boundary, not a gap: a latch buys only unbounded history, which needs a keeper.
- **The Chainlink Data Streams path is implemented and gated off.** A signed report needs credentials that never arrived, so registration refuses `DataStreamsV3` rather than ship a path that would always take its fallback.
- **The deployed factory is one commit behind `src/`**, and `verify.sh` does not compare deployed bytecode to source. Not redeployed, because the live opener's code is fixed and cannot begin reverting.
- **TapeSend cannot be used on X Layer by its own specification** — the hub's implementation slot disagrees with TAP-10, and §13.8 says a client MUST NOT send. Implemented in full, and refusing.

## Roadmap

- **A market for the two halves.** The invariant an AMM would need is already live: `redeem` turns one of each back into the deposit at any time, before settlement or after, with no phase guard — which makes `P(Floor) + P(Upside) = P(deposit)` an arbitrage rather than a hope.
- **More strikes, and strikes somebody else wrote.** The fee path already pays `ownerOf(circuitId)`, so a third-party author needs nothing from us. The 119 projects already building on TapeOut all know how to tape out a circuit.
- **More assets.** The design is asset-agnostic; what it needs is a float deep enough that a position of size can be unwound, which is a chain problem rather than a protocol one.
- **The Data Streams path**, which is the only step whose dependency was ever outside our control.

## The headline finding

Every published description of TapeOut's processors — its own TAP-02 and TAP-10, and Cerebr's README — says the interpreter behind the beacon can be replaced. **On X Layer that stopped being true on 22 October 2026**: both circuit beacons had their ownership renounced in one transaction, and the beacon address inside every processor proxy is fixed at construction, in a 295-byte runtime holding one `DELEGATECALL`, one `CREATE2` and no `SSTORE` at all.

So the interpreter is frozen for every processor on the chain, and TAP-02's one remaining open question is already answered here by a mechanism the specification does not mention. The transaction and the bisected block are in [§3.2](ARCHITECTURE.md#32-the-interpreter-is-immutable--and-this-is-new); filed upstream as [TAPs#107](https://github.com/TapeOutProtocol/TAPs/pull/107).

## Attribution

- The **interpreter pin** is the pattern used by [Stego](https://github.com/kvzuobai/stego) — MIT, © 2026 Stego contributors. Ours is an independent implementation and adds the netlist pin, but the idea of pinning TapeOut's beacon came from reading theirs.
- [`tools/tap02/`](tools/tap02/) is TapeOut's own TAP-02 reference implementation and vectors — MIT and CC0, kept **byte-identical to upstream**, so a disagreement means the chain and the specification disagree rather than that our decoder is wrong.
- The payoff primitive, the conservation proof and the rounding discipline come from **Aarka**, our own prior work, credited in [§2.7](ARCHITECTURE.md#27-honest-prior-art).

## Licence

[MIT](LICENSE).

<div align="center">

🌐 **[Live app](https://xstamp.vercel.app)** · ⛓️ **[From the chain](https://2-2-436.tapekit.org/)** · 📄 **[Architecture](ARCHITECTURE.md)** · 🧾 **[Evidence](EVIDENCE.md)** · 💼 **[Business](BUSINESS.md)** · 🇨🇳 **[中文](README.zh.md)**

</div>

[t1]: https://www.okx.com/web3/explorer/xlayer/tx/0x117ac815ff5cb99a2ae2a57d6115ef3184fd13c440fb50ccbb518d9e2261a5f3
[t2]: https://www.okx.com/web3/explorer/xlayer/tx/0xe20254ca17d209f28057ec44ffbb7f5d9dca296c126302cf1f453906cf441415
[t3]: https://www.okx.com/web3/explorer/xlayer/tx/0x0b7e1f741adadebcb5433240c282f8e682693747129c0b2343f6b7d38546614c
[t4]: https://www.okx.com/web3/explorer/xlayer/tx/0xdb2623c77d37651929607badc1f6d7ef9eea96296cbab7933173964c5af9dc6e
[t5]: https://www.okx.com/web3/explorer/xlayer/tx/0xdbec125e557d4c5eeda58c86e35838c80046b5c0fb95e68aa46c328808b4716f
[f]: https://www.okx.com/web3/explorer/xlayer/address/0x162942242A8DFED144fD7a756AA8c6c6849f999C
[l]: https://www.okx.com/web3/explorer/xlayer/address/0xeC6dD80879aC41aDbC2e3c9d7a6f5DE4Fa669De7
[c]: https://www.okx.com/web3/explorer/xlayer/address/0xCc42b53B967F341534F285010F4ffF67107B958a
[a]: https://www.okx.com/web3/explorer/xlayer/address/0xeC6799ADF9779Ca3709c372bba507aFaeDAeC4E8
[s1]: https://www.okx.com/web3/explorer/xlayer/address/0x752706fF54C93C2Bd699578b31D58c459138a903
[s2]: https://www.okx.com/web3/explorer/xlayer/address/0x865a6a7575fA788e4C591904E694a93F605e1cC6
[s3]: https://www.okx.com/web3/explorer/xlayer/address/0xeB8A7e010E725026a0d5D51545e139213FAC8d70
[s4]: https://www.okx.com/web3/explorer/xlayer/address/0xEC10A1C759B7Ba6d292E2fa6DaBe08040f8c04ad
[s5]: https://www.okx.com/web3/explorer/xlayer/address/0xD1b9a66A8f8377Ad2bbcc4F5c4a5Cb01028199AD
