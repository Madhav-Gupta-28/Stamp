<p align="center"><img src="brand/stamp-badge.svg" width="72" alt="Stamp"></p>

# Stamp

**A tokenised share can only be held or sold. Stamp is the third option: split one into a
floor and the upside, keep the half you want and sell the other. No borrowing, so nothing
can be liquidated.**

### The problem

A share is sold to you as one thing, so you hold all of the upside and all of the downside
bundled together. On X Layer there are three ways to change that, and every one takes
something away:

| What you can do with a share | What you keep | What it costs you |
| --- | --- | --- |
| **Hold it** | all of the upside | all of the downside, with no protection at any price |
| **Sell it** | cash, today | the position — you are out, and you cannot be half out |
| **Borrow against it** | the shares, plus cash | a debt that can be **liquidated**, and on X Layer not yet one that can be drawn |
| **Split it** *(Stamp)* | whichever half you want, and cash for the other | **the half you sold, and nothing beyond it** — there is no debt to liquidate |

Lending is not a straw man, and since 22 November it is not off X Layer either: **Levra**
deployed Morpho markets here against `0xa8ddb5Cd…50D5`, **the same wrapped NVIDIA series #4
escrows**, at a 62.5% liquidation threshold. All eight of them are empty — so the route exists,
cannot be drawn, and still liquidates once funded. Two `cast` calls and the full reckoning are
in [BUSINESS.md](./BUSINESS.md#the-demand-is-already-proven-by-the-thing-we-are-not). Off X Layer the same shape is
live and used: Kamino, NestUSD (65% LTV), Kraken's vaults, Bybit — every one liquidates.

And splitting is not a new trade, only a new way to settle one. Selling the upside is a
**covered call** — income on shares you were going to sit on anyway. Buying it is a **call** —
the rise, for a fraction of the price of a share. Both normally need a listed options market: a
venue, a market maker to quote it, and margin from whoever writes the option without owning the
stock. This needs a deposit and somebody on the other side. Splitting also does not hand you a
market, it hands you a **limit price on half your risk** — an offer at a price you name, open to
anyone, which is more than the float below will ever quote you.

And the thin float is not an obstacle to splitting — it is what removes the alternatives to it.
Depth would at least let a holder sell; without it there is nothing to sell into. Splitting
needs no depth at either end: the holder already has the asset, and the other half goes at a
price they name, to anyone who wants it — **one counterparty, not a market**
([§2.9](./ARCHITECTURE.md#29-a-counterparty-not-a-market)). What a thin float bounds is how
**large** a position can be unwound, not whether the instrument works.

So the shares sit there. Measured on chain, and measured again live on the
[landing page](https://xstamp.vercel.app/):

> **$71.8M** of tokenised NVIDIA exists on X Layer. **$4,076** of it is in a market —
> 26.37 shares across every Uniswap v4 pool combined. **0.006%.**

Floor + Upside = the deposit at **every** price, so the vault is solvent by construction.
There is no option writer, no counterparty and no debt — which is why there is nothing a
price move can liquidate.

That invariant is also what a market would need. An AMM for the two halves has to keep
`P(Floor) + P(Upside) = P(deposit)`, and `redeem` is what makes that an arbitrage rather than a
hope: one of each converts back to the deposit at any time, before settlement or after — there
is no phase guard on it. So a market is the next step rather than a new idea, and the
conservation it would rest on is already live and has already held to the unit on two settled
series.

### And nobody has to review the payoff

A structured product's payoff is normally Solidity you have to audit. A Stamp instrument's
payoff is a **taped-out logic circuit** on X Layer — a netlist NFT — proved on **all
16,777,216 inputs** before a transistor is spent. A netlist has no opcode that could read the
clock, see the caller or touch storage, and the interpreter that runs it has had its ownership
**renounced**. So "neither side can change the terms" stops being a promise backed by a team
and becomes a property of the chain.

That is what lets the vault accept an instrument written by a **stranger** — with no whitelist,
no review, no bond and no curator. Series #1 proves it: it settles against
[Cerebr's circuit 16](https://www.okx.com/web3/explorer/xlayer/address/0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF),
a circuit we did not write, cannot change and have never read.

### And the author gets paid

A strike is not a setting, it is a chip you own. Taping one out costs **0.0013 OKB** (about
eleven cents at the time of writing, and computed from Chainlink on the site rather than
written down), and everyone who ever mints an instrument against it pays the holder up to
**0.50%** — forever. **Stamp itself takes nothing:** no protocol fee, no owner, no treasury.
It earns the same way anyone else would, by authoring circuits other people choose to use.
The fee has already fired twice on mainnet, including against real tokenised NVIDIA.

**And 0.50% is the ceiling, not the price.** On a position where the upside sells for two
percent of notional, half a percent is a quarter of the premium — so a payoff that only one
instrument ever uses is worth a ceiling fee, and a payoff everybody uses is not. `min(x, K)` is
112 gates: anyone can tape out the identical netlist, or a different one computing the same
payoff, for the same eleven cents, point their own
instrument at it and charge a basis point, and nothing here can stop them — there is no
registry to be kept out of and no owner to appeal to. The cap makes the worst case knowable
before anyone deposits. Competition decides the rest, and it is competition we deliberately
cannot block.

---

## For judges — X Layer TapeOut Accelerate

| | |
| --- | --- |
| **Try it, no wallet** | <https://xstamp.vercel.app/app#try> — name a settlement price; TapeOut's own interpreter runs the netlist and returns the split. Nothing moves. |
| **Take a live offer** | <https://xstamp.vercel.app/orders> — **three** offers rest on mainnet, all at 1 sQUOTE a leg: **1,004.95 legs on series #3**, **0.0132 legs of a real NVIDIA collar on series #4**, and **100 legs on series #5**, the collar that settles against Chainlink. Every figure is read live on the site, so they move. The quote asset has a public faucet, so taking one costs you gas and nothing else. |
| **TapeOut processor** | [`0xCc42b53B967F341534F285010F4ffF67107B958a`](https://www.okx.com/web3/explorer/xlayer/address/0xCc42b53B967F341534F285010F4ffF67107B958a) — CPU #436, ours, created on mainnet |
| **Circuit IDs, and who each is for** | **#1** `min(x, 22000)` — the reference collar · **#2** the **$50,000 BTC collar**, for a holder who wants a floor through a drawdown; settles series #2 and #3 · **#3** `cmp24` and **#4** `mux24` — standard cells, for anyone composing a payoff rather than writing one · **#5** `min24`, REF-composed, for an author who wants a collar built from parts they did not pay to mint · **#6** the **$156.00 NVIDIA collar**, for someone holding tokenised NVDA through earnings who wants the floor but not the whole bet · **#7** the **$70.00 OKB collar**, for a holder of the chain's own asset — the one instrument whose price source we do not operate |
| **Instruments** | #1 [`0x7527…a903`](https://www.okx.com/web3/explorer/xlayer/address/0x752706fF54C93C2Bd699578b31D58c459138a903) settled · #2 [`0x865a…1cC6`](https://www.okx.com/web3/explorer/xlayer/address/0x865a6a7575fA788e4C591904E694a93F605e1cC6) settled · **#3 [`0xeB8A…8d70`](https://www.okx.com/web3/explorer/xlayer/address/0xeB8A7e010E725026a0d5D51545e139213FAC8d70) open** · **#4 [`0xEC10…04ad`](https://www.okx.com/web3/explorer/xlayer/address/0xEC10A1C759B7Ba6d292E2fa6DaBe08040f8c04ad) open, on real NVIDIA** · **#5 [`0xD1b9…99AD`](https://www.okx.com/web3/explorer/xlayer/address/0xD1b9a66A8f8377Ad2bbcc4F5c4a5Cb01028199AD) open, settles against Chainlink on 1 Dec** |
| **Served from the chain, with no host** | **`tape://2.2.436.tape`** — gateway [`2-2-436.tapekit.org`](https://2-2-436.tapekit.org/). **The whole application**, not a simplified copy: all **55 files and 1,862,980 bytes** of `DEWEB=1 next build` live in circuit #2's own ERC-6551 container — every page, every chunk, every instrument route — name paid to 2027-11-25. `deweb.json` lists each published path with its SHA-256, and `./verify.sh` takes the count from the manifest and compares every one against what the chain declares. |
| **TapeOut used** | **Circuits** — every settlement calls the processor's `eval` on chain, in the settling transaction. **Processor factory** — we bought BEM, created CPU #436 and taped out **seven** circuits. **Transistors** — **834** minted and burned. **REF composition** — circuit #5 burns 0 transistors and still reports its resolved 385 gates. **DeWEB (TAP-10)** — the page is published on chain and the name is activated. **ERC-6551 containers** — every series derives and records its circuit's container address, read back through the lens. Nothing is published into it: the term sheet is **rendered from the chain on every read** instead, so no stored artifact can disagree with what will settle ([§2.10](./ARCHITECTURE.md#210-why-the-term-sheet-is-derived-from-the-chain-not-published-to-it)). **TapeSend** — implemented to TAP-10 Part III, and refusing to send for the reason below. |
| **A real tokenised equity** | **Series #4 holds wNVDAx — real wrapped NVIDIA stock, not a stand-in.** Split at $156.00 by circuit #6, a chip we taped out for eleven cents and proved on all 16,777,216 inputs. `eval(6, 0x204e00)` returns `0xf03c00` on X Layer's own interpreter: 20,000 cents in, clamped to 15,600. |
| **And the oracle we run, said plainly** | Series #1–#3 **and #5** settle against **Chainlink** and need no trust in us. Series #4 cannot: **every third-party equity price on X Layer is paywalled or absent, and we measured all eight routes** ([/proof#oracle](https://xstamp.vercel.app/proof#oracle)). So it declares `StampPriceAttestor`, which names itself on chain — `description()` returns *"NVDA / USD (Stamp first-party attestation, **NOT a decentralised oracle**)"*. No owner, no pause, immutable publisher. The key chooses **which prices exist**, not **which one settles**: anyone may replace a settlement with a reading closer to the declared instant. |
| **And the instrument reachable today** | **It is built, and it is series #5.** A collar on OKB needs no equity market and no oracle of ours: Chainlink's `OKB / USD` is live on X Layer at [`0x4Ff3…e7BE`](https://www.okx.com/web3/explorer/xlayer/address/0x4Ff345b18a2bF894F8627F41501FBf30d5C5e7BE) — free to read, open to anyone, `description()` returning *"OKB / USD"* — which is the same path series #1–#3 already settle through. Series #5 observes on **1 December**, so it is also the only instrument that can complete a third full lifecycle inside the event. The NVIDIA series is the **hard case**, kept because it is the one that proves the design on a real tokenised equity; the oracle caveat above is the price of that choice, not a limit of the design. |
| **What nobody outside has done yet** | **No wallet outside this project has taken an offer.** Stated here rather than left to be noticed: the two settled lifecycles used two wallets, both ours, and on series #3 we hold circuit 2 so that fee returned to us — all of it disclosed in [BUSINESS.md](./BUSINESS.md). What *is* third-party is the **payoff**: series #1 settles against a circuit [Cerebr](https://www.okx.com/web3/explorer/xlayer/address/0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF) wrote, which we cannot change and have never read. The door to the rest is as cheap as we can make it — 1 sQUOTE a leg, quote asset with a public faucet, so taking one costs gas and nothing else. |
| **Business model** | [BUSINESS.md](./BUSINESS.md) — the author fee, **already running**: series #3 deposited 1,000 and minted 995, and the 5 went to whoever holds circuit 2. It fired again on **series #4, against real tokenised NVIDIA**: 13,241,584,659,653,276 in, 13,175,376,736,355,010 of claims out, the 66,207,923,298,266 difference being exactly 0.50% to `ownerOf(6)`. Capped at 0.50% in code, unchangeable, and Stamp itself takes nothing. |
| **If this site disappears** | Nothing stops, and this is no longer an argument — there is a copy of the page **on X Layer itself** at `tape://2.2.436.tape`, in a container bound to circuit #2's NFT. The page holds no keys, runs no backend and stores nothing; every figure on it is an `eth_call`, and taking, minting, cancelling and claiming are all callable straight from the chain with `cast`. Nothing in the protocol has an owner — not the factory, not a series, not the interpreter, whose beacon has had its ownership renounced. |
| **Upstreamed to the spec** | [TapeOutProtocol/TAPs#107](https://github.com/TapeOutProtocol/TAPs/pull/107) — TAP-02 says its X Layer contracts have not been read. We read them, and the **circuit beacon's ownership is renounced**, so evaluation there is already immutable. That contradicts the REF-targets bullet in its Security Considerations and splits its open question 1: *the factory is sealed* and *evaluation is immutable* are separable, and on X Layer only the second has happened — the factory still returns `owner() == 0xB3D85b…3138`. |
| **Verify everything** | `./verify.sh` re-runs every claim in this repository against live X Layer. |
| **Built during the event** | First commit 2026-11-19 — `git log --reverse` — with mainnet sessions on **20, 23, 25 and 27 November**. All of Stamp is event work. |
| 中文 | [README.zh.md](./README.zh.md) |

> **[ARCHITECTURE.md](./ARCHITECTURE.md) is the specification.** It is complete enough to build
> this project from an empty directory, every number in it was read from X Layer mainnet at a
> pinned block, and §16 lists **every claim this project got wrong** and how it was caught.

> *"So I deposit one token and get two, and then go sell one?"* No — that is a split-token
> vault, and it needs a market this chain does not have (**0.311 NVDAx** across every Uniswap
> v4 pool, measured). Stamp creates the two legs **as a trade**: a maker names a price, a taker
> pays it, and both sides hold the leg they chose. See
> [§2.9](./ARCHITECTURE.md#29-a-counterparty-not-a-market).

## Live on X Layer mainnet

| What | Address |
| --- | --- |
| **`StampFactory`** | [`0x162942242A8DFED144fD7a756AA8c6c6849f999C`](https://www.okx.com/web3/explorer/xlayer/address/0x162942242A8DFED144fD7a756AA8c6c6849f999C) |
| `SeriesDeployer` | [`0x58a446b2D88eD67ac4151C50756E80E64D5D8fE4`](https://www.okx.com/web3/explorer/xlayer/address/0x58a446b2D88eD67ac4151C50756E80E64D5D8fE4) |
| **Series #1** | [`0x752706fF54C93C2Bd699578b31D58c459138a903`](https://www.okx.com/web3/explorer/xlayer/address/0x752706fF54C93C2Bd699578b31D58c459138a903) |
| `StampLens` (read it with no wallet) | [`0xeC6dD80879aC41aDbC2e3c9d7a6f5DE4Fa669De7`](https://www.okx.com/web3/explorer/xlayer/address/0xeC6dD80879aC41aDbC2e3c9d7a6f5DE4Fa669De7) |

**One complete lifecycle has run on it, start to finish.** A series created, a two-party trade
between two distinct wallets, a settlement against the live Chainlink BTC/USD round, and both
legs claimed by the wallets that held them:

```
settled      $61,876  ->  w = 0.001956947162426614     settledByFallback: false
floor        100,000,000 burned  ->        195,694 paid
upside       100,000,000 burned  ->     99,804,305 paid
                                     ---------------
                                          99,999,999   against a 100,000,000 deposit
left behind  1 unit
```

**Conservation held to the unit**, and that one unit is the predicted dust: the two legs are
burned by different people at different times, so neither payout can be the other's remainder
and both floor independently ([§8.3](./ARCHITECTURE.md#83-rounding-has-exactly-one-safe-direction)).
There is no sweep function for it, because a sweep would be a privileged withdrawal and this
protocol does not have one. It stays there forever.

**The payoff is a circuit we did not write.** Series #1 settles against
[Cerebr's circuit 16](https://www.okx.com/web3/explorer/xlayer/address/0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF)
— 18 inputs, 9 outputs — which we have never reviewed and cannot change. The vault accepted it
because the pin and the conservation envelope make reviewing it unnecessary. That is the claim in
[§4.2](./ARCHITECTURE.md#42-the-separation-that-makes-an-open-instrument-set-safe), and settling
against a stranger's silicon demonstrates a permissionless instrument set better than settling
against our own would.

`StampLens` is deployed too, so the whole instrument is readable from the chain with **no
account at all** — terms, health, the circuit's pinout, and the payoff curve with each point
evaluated by TapeOut's own interpreter. The curve on series #1 comes back **jagged**, and that is
the honest result: circuit 16 is a logic circuit, not a financial payoff, so it has no business
looking like a collar. A lens that smoothed it into something plausible would be lying.

**The whole thing cost about three cents** (~23.7 M gas at 0.02 gwei). One caveat is stated
plainly in [DEPLOYMENTS.md](./DEPLOYMENTS.md): the collateral is an openly-mintable stand-in,
because WBTC has ~$126 of liquidity on this chain.

## And our own processor, with our own circuit on it

Series #1 settles against a stranger's circuit on purpose. But Stamp now also owns a processor:

| | |
| --- | --- |
| **Stamp processor** (CPU #436) | `0xCc42b53B967F341534F285010F4ffF67107B958a` |
| **Circuit #1** — the reference collar, `min(x, 22,000)` over 24 bits | nIn 24, nOut 24, nState 0, **112 gates** |

Compiled by `tools/compile_instruments.py`, proved correct on **all 16,777,216 inputs** against
TAP-02's reference implementation, then taped out and asked again on **X Layer's own frozen
interpreter**, which agrees at every probe. Total cost: 0.10 BEM for the processor, 0.01 BEM for
112 transistors (all of them burned by the tape-out, one per gate), 0.0013 OKB for the tape-out
— and 0.0172 OKB to buy the BEM.

**And a second series settles against it.** Circuit #2 on the same processor is the same collar at
a **$50,000 BTC floor**, and series `0x865a6a7575fA788e4C591904E694a93F605e1cC6` settled at
$59,425.28 → `w = 0.841392754060224873` — the floor leg worth 84.13% of the collateral, the upside
leg the rest. That weight is identical to the one the fork rehearsal produced before any money
moved, to the last digit. Both legs were then claimed by the people who held them —
84,139,275 to the floor and 15,860,724 to the upside, against a 100,000,000 deposit, leaving the
same single unit of dust the design predicts.

The deployed lens reports that series' netlist as **byte-identical to the fixture in this
repository**, behind the same interpreter whose beacon has had its ownership renounced. So the
bytes you can read here are the bytes that settled, evaluated by something nobody can swap — and
`interpreterFrozen()` is still true on a processor we own, because owning the CPU does not own the
beacon.

Its payoff curve, read from the chain with no account:

| BTC | weight | floor | upside |
| --- | --- | --- | --- |
| $40,000 | 1.000000 | 100.00% | 0.00% |
| $50,000 | 1.000000 | 100.00% | 0.00% |
| $60,000 | 0.833333 | 83.33% | 16.67% |
| $80,000 | 0.625000 | 62.50% | 37.50% |

Flat at the floor, then exactly `50,000 / price`. Series #1's curve over the same lens comes back
jagged, because circuit 16 really is jagged. **The lens flatters neither** — which is the claim,
now shown in both directions rather than asserted in one.

That last number is a correction. This README used to say a processor was unbuyable here because
BEM had not traded on X Layer in twelve hours. The scan behind that claim was broken: X Layer's
RPCs cap `eth_getLogs` at 100 blocks, and the error was being discarded as a zero. BEM trades in
a Uniswap v3 pool holding 2,734 BEM against 227 WOKB — 130 swaps in 3,000 blocks. Written up in
[§16.30](./ARCHITECTURE.md#1630-bem-cannot-be-bought-on-x-layer-wrong-and-both-measurements-that-said-so-were-the-same-broken-measurement),
because *two measurements agreeing is not corroboration when they share a failure mode.*

## Use it in a browser

**<https://xstamp.vercel.app>**

Five pages, no backend and no keys: the claim, [how it works](https://xstamp.vercel.app/how),
[the app](https://xstamp.vercel.app/app), [the orders](https://xstamp.vercel.app/orders)
and [proof](https://xstamp.vercel.app/proof). Every figure on them is an `eth_call` made from
your own browser against a public X Layer node: it finds the instruments by asking the factory,
reads them through the deployed lens, and reads each payoff out of the circuit's own answers.
Put series #1 and #2 side by side on `/app` and you can see the lens flatters nothing — #2's curve
is a clean collar, #1's is jagged, because circuit 16 really is jagged.

Reads go through Multicall3, so a page load is **one `eth_call`** however many instruments exist.
The payoff curves deliberately do not: series #1's 33-point curve costs 45,351,354 gas against the
node's 50,000,000 cap, so each curve is its own request with a measured budget, and degrades to a
coarser sweep rather than vanishing. Series #1 draws at 17 points and says so.

Three things on it are not reading:

- **Price it yourself** — type a settlement price. The page sends it to
  `StampLens.payoffCurve(series, price, price, 1)`, which runs the netlist on TapeOut's
  interpreter and returns the weight. That is the same call the vault makes when it settles, not
  a model of it. **No wallet, nothing moves, nothing to install.**
- **Take the live offer** — connect a wallet, mint the stand-in quote token from its own public
  faucet, approve, and take part of series #3. You end up holding a real upside claim on a real
  vault. `maxCost` is the exact quoted cost rather than a blank cheque, so a changed ask reverts
  instead of overpaying.
- **Verify it in the browser** — `/verify` re-runs **thirteen** of `verify.sh`'s assertions as
  live `eth_call`s from your own machine. Each states what it expects *before* it runs, reports
  `no answer` rather than a tick when a node is unreachable, and hands you the `cast` command that
  made it. If the two disagree, we are wrong.

The page never sees a key: every button builds one transaction and hands it to your wallet, and
it cannot be framed (`frame-ancestors 'none'`), which `verify.sh` checks. The front end lives in
[`web/`](./web) — [`web/FRONTEND.md`](./web/FRONTEND.md) is its brief. `site/index.html` is the
earlier single-file version, kept because `tools/site_check.mjs` drives its own JavaScript against
live X Layer in Node, and because the four bugs that check exists for were all invisible to a
syntax check. All four fixes are carried forward and pinned in `web/test/format.test.ts`. It is
**not** what is served anywhere: both the Vercel deployment and the copy on chain at
`tape://2.2.436.tape` are built from `web/`.

## There is no host

The site you are reading this about is **on X Layer**. Not a copy of the pitch, not a
screenshot — the application, served out of a circuit's own container, with no server, no DNS
and nobody to ask.

```
tape://2.2.436.tape          circuit #2 · area code 2 (X Layer) · processor #436
https://2-2-436.tapekit.org  the same thing, through a gateway, if your browser has no tape://
```

**55 files, 1,862,980 bytes** — every page, every JavaScript chunk, the stylesheet, and a
prerendered page for each instrument — written into circuit #2's ERC-6551 container through
TapeOut's `SiteRegistry` (TAP-10). [`deweb.json`](./deweb.json) lists each path with the SHA-256
of its bytes, and `./verify.sh` reads every one back from the chain and compares. The gateway does
the same thing in your browser before it renders a byte, and shows you the result at
[`/.tape/status`](https://2-2-436.tapekit.org/.tape/status).

### Why bother, when Vercel works

**1. It turns a promise into a thing you can test.** Every project in this hackathon says some
version of *"it keeps working without us."* Ours is a claim you can falsify: take our domain
away, take our account away, take us away — the page is in a container bound to an NFT we do not
need to be alive for, and a conforming client verifies each file against the chain rather than
trusting whoever served it.

**2. It travels with the asset, which is the whole business model.** This is the one DeWEB
property with no off-chain equivalent. The container is bound to the **circuit NFT** — and in
Stamp, the circuit NFT *is* the revenue-bearing asset: whoever holds it collects the author fee
on every deposit against that strike ([BUSINESS.md](./BUSINESS.md)). So when a strike is sold on
TapeOut's own market, the interface for every instrument built on it goes with it. The buyer
inherits a fee stream **and** the page that explains it, not a fee stream and a dead link.

**3. It removes the last thing we operate.** Series #5 took our oracle out of the price path —
it settles against Chainlink. This takes our host out of the delivery path. What is left that we
run? Nothing the protocol needs: no keys, no backend, no server, no domain.

### And what we deliberately did **not** publish

**The term sheet.** DeWEB attests the SHA-256 that a *publisher* declared, so a dishonest author
publishes a flattering term sheet with a perfectly correct hash and a conforming reader renders
it as verified. That is the wrong guarantee for a document of terms. Stamp's term sheet is
instead **rendered from the chain on every read**, anchored by `termsDigest`, so there is no
stored artifact that *could* disagree with what settles
([§2.10](./ARCHITECTURE.md#210-why-the-term-sheet-is-derived-from-the-chain-not-published-to-it)).

**DeWEB is a good host and a bad integrity anchor, and those are not the same job.** Publishing
the site uses the first; publishing the terms would have leaned on the second. Our own
specification argued both sides of that for a while, in three places, and
[§3.13](./ARCHITECTURE.md#313-deweb-is-live-free-to-activate-and-almost-unused) now settles it
as one table.

## A component library, paid for once

`cmp24` (circuit #3, 312 gates) and `mux24` (circuit #4, 73 gates) are on the Stamp processor, and
circuit #5 is `min(a, b)` over 24-bit operands **composed from them as two references and nothing
else** — 353 bytes, no gates of its own.

```
tapeout(composed, 48, 24)   ->  circuit #5
transistors burned                0      a reference burns nothing
BEM spent                         0      no mint was required
circuitInfo(5).gateCount        385      resolved through both references, not 0
```

Zero is what the author of a composed instrument pays, so a library's cost falls on whoever
published the components and on nobody after. 385 is what a counterparty is shown, so composition
cannot be used to understate how large a payoff function really is.

All 385 transistors were minted in one transaction for a single 0.01 BEM protocol fee, because
`mintPrice` is a parameter of `createCPU` and on our own processor we set it to zero.

## The paperwork

| | |
| --- | --- |
| [ARCHITECTURE.md](./ARCHITECTURE.md) | the specification, the reasoning, and every claim this project got wrong (§16) |
| [EVIDENCE.md](./EVIDENCE.md) | every claim mapped to the mainnet transaction or test that proves it |
| [AUDIT.md](./AUDIT.md) | the two audit passes: what was attacked, what was found, what was accepted and why |
| [DEPLOYMENTS.md](./DEPLOYMENTS.md) | the live record: addresses, settlements, costs, caveats |
| [BUSINESS.md](./BUSINESS.md) | who pays, what for, and what would have to be true for this to fail |

## Check it yourself, in one command

```sh
./verify.sh            # the repository's own proofs, plus every pinned X Layer fact
./verify.sh --offline  # the local proofs alone, no RPC
./verify.sh --full     # adds the every-processor census and TAP-02 conformance (~8 min)
```

It re-checks the **live deployment** too — thirteen of those checks are against mainnet: that the
factory and deployer are bound to each other and to the real TapeOut factory, that series #1
still pins an ownerless interpreter and an intact circuit, that both claim supplies are zero and
**exactly one unit of dust** remains, and that the lens still evaluates the payoff curve without
faults.

**101 checks, and it passes** (103 with `--full`). It exits non-zero on any divergence, so the claims in
the specification are assertions rather than prose: that the contracts fit the EVM,
that the suite passes, that every circuit computes what it claims on **every one of
its 16,777,216 inputs**, that the committed netlists are still the bytes the
compiler produces — and that the circuit beacon on X Layer still has no owner, the
interpreter is still the one every series pins, and the BTC/USD feed still answers.

Writing it falsified one of our own claims within the hour; that is in
[§16.20](./ARCHITECTURE.md#1620-a-nonexistent-chainlink-round-returns-160-bytes-of-zero-wrong-in-detail).

`make` is the shorter door — build, suite, size limits, exhaustive circuit proofs.
`make help` lists the rest.

## What exists

| File | What it does | Tested |
| --- | --- | --- |
| `src/ITapeOut.sol` | The processor and beacon interfaces. Every selector verified on chain 196. | — |
| `src/CircuitPin.sol` | Two orthogonal integrity pins on a circuit: interpreter and netlist. | 25 fork tests |
| `src/PayoffCircuit.sol` | Reads a numerator under a gas cap with strict decoding, then the conservation envelope: `w = min(num, den)·ONE/den`. | 25 fork tests |
| `src/Instrument.sol` | The instrument's terms, and the registration rules checked once before any money is in. | 26 fork tests |
| `src/Observation.sol` | The settler names a round, this checks it: existence, sign, a two-sided window, scaling, clamping, LSB-first packing. Never reverts. | 19 fork tests |
| `src/Decode.sol` | Strict, non-reverting decoding of returndata from untrusted contracts. `abi.decode` reverts on five shapes a hostile callee can produce; this reports instead. | 19 unit tests |
| `src/Types.sol` | The data an instrument is made of. | — |
| `src/StampSeries.sol` | The vault: open, take, cancel, mint, redeem, observe, challenge, settleFallback, claim. No owner, no pause, no upgrade, no privileged withdrawal. | 43 unit tests |
| `src/StampFactory.sol` | Permissionless, deterministic series creation. No owner, no registry approval. | — |
| `src/StampClaim.sol`, `src/StampTerms.sol` | The two halves, and the canonical terms digest a DeWEB term sheet is checked against. | — |
| `test/unit/` | An audit of the libraries, plus the vault end to end through the genuine beacon-proxy path. | 118 unit tests |
| `tools/compile_instruments.py` | Compiles `min(x, K)` to a TapeOut netlist — 112 gates, 784 bytes — and verifies it on **all 16,777,216 inputs**, against TAP-02's reference implementation, and against the deployed contract's own well-formedness check. | 3 Solidity + 5 tool checks |
| `tools/termsheet.py` | Renders a term sheet as a deterministic function of a series' on-chain terms, and verifies any copy someone else is showing you against the chain. | 5 differential tests |
| `src/StampLens.sol` | Read-only: terms, health with a live solvency check, the raw netlist, the offer book, a quote-token check, and two payoff curves — both evaluated by TapeOut's own interpreter. | 9 fork + 14 unit |
| `script/DeployXLayer.s.sol` | The mainnet deployment in three phases, each returning what the next needs. Refuses any chain but 196. | 5 fork tests |
| `test/invariant/` | 16,384 random call sequences per invariant, in two suites: one from before the observation instant, one from a settled fixture with the legs split across actors. | 10 invariants |
| `test/fork/Immutability.t.sol` | The chain facts the design rests on, so they cannot rot quietly. | 13 fork tests |
| `tools/census.py` | Every processor the factory lists — code size, embedded beacon, distinct code prefixes. The count is read from `cpuCount()`, never hard-coded. | all of them, 437/437 when last run |
| `tools/conform.py` | The TAP-02 conformance run, on X Layer, for the first time. | 37/37 |

```
forge test
372 passed, 0 failed          # against real X Layer mainnet state, nothing mocked
                             # except the tamper cases, which exist to prove the pins fire
                             # 69 of them are an audit of the libraries: see ARCHITECTURE.md 12.0
```

The vault settles a real collar: at `S = $250` against a `$220` strike it records
`w = 0.88`, and the floor and upside claims pay `0.88` and `0.12` of the collateral
with nothing stranded. That path has since run twice on mainnet, above. The
**DeWEB term sheet** is built and still unpublished — no longer for want of gas, which is what
this line used to say: the container was opened on 30 November and the whole application went
into it. It stays unpublished because DeWEB attests the hash its publisher declared rather than
the terms that will settle, which makes it a good host and a bad integrity anchor
([§2.10](./ARCHITECTURE.md#210-why-the-term-sheet-is-derived-from-the-chain-not-published-to-it)).
[§13](./ARCHITECTURE.md#13-build-order--the-18-day-map) is the order the rest goes in.

## What is not done

A list of what works is only worth anything beside one of what does not. The site links here
for this section, so it is kept current rather than written once.

- **No wallet outside this project has taken an offer.** Every lifecycle that has settled so far
  used our wallets, and the escrowed balance still equals the full junior supply on all three
  open series — which is the on-chain way of saying nobody else has taken one. What *is*
  third-party is the payoff: series #1 settles against a circuit
  [Cerebr](https://www.okx.com/web3/explorer/xlayer/address/0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF)
  wrote, which we cannot change and have never read. The door to the rest is 1 sQUOTE a leg
  against a quote asset with a public faucet, so being first costs a stranger gas.
- ~~The TAP-02 pull request.~~ **Made on 27 November:**
  [TapeOutProtocol/TAPs#107](https://github.com/TapeOutProtocol/TAPs/pull/107). Still open, and
  it is theirs to accept or reject. The X Layer **conformance run** was deliberately left out of
  it — a different claim and a much bigger diff — and is offered there as a follow-up.
- **The Chainlink Data Streams path is implemented, gated off, and cut for this event.** On
  X Layer `s_feeManager()` and `s_accessController()` are both zero, so verification is free and
  open to anyone — what is missing is a signed report to push through `verify` once, and fetching
  one needs credentials that never arrived. Registration refuses `DataStreamsV3` rather than ship
  a path that would always quietly take its fallback.
  [§13.1](./ARCHITECTURE.md#131-what-gets-cut-first-if-something-has-to-be) named it as the first
  thing to cut if something had to, because it is the only step with a dependency outside our
  control. It was.
- **Series #4 settles against a price we publish**, because every third-party equity feed on
  X Layer is paywalled or absent. Series #1–#3 and **#5** settle against Chainlink and need no
  trust in us — series #5 exists precisely so the mechanism has a live instrument with nothing of
  ours in its price path.

---

## The security model, in one line

> **The circuit chooses the split. The vault enforces that a split is all it can
> choose.**

A payoff circuit returns one number. The vault clamps it against a denominator the
instrument declared and does the division itself, with the junior leg as the
remainder:

```
w = min(num, den) * 1e18 / den      <= 1e18 for every number a circuit can return
```

So conservation is arithmetic outside the circuit, not a property the circuit is
trusted to have. The worst a malicious or simply broken netlist can do is
misallocate between two claim classes who both chose that instrument.

That is why there is no curator, bond, slashing or whitelist, and no owner on any
contract here.

## The instrument set

Four payoffs are built and settled against real X Layer state, and every one is a
**combinational circuit** — no latch, nothing monitoring a price:

| Instrument | Gates | Settled on |
| --- | --- | --- |
| Collar — `min(x, K)` | 112 | real WBTC, real BTC/USD feed |
| Digital — `x >= K` | 73 | both `w = 1` and `w = 0` |
| Two-asset minimum | 193 | two sources, `w = 0.7326` |
| **Barrier knock-out** | 975 | a **real four-point BTC path**: `$62,871 → $63,210 → $62,891 → $62,532` |

The barrier is the interesting one. A barrier looks stateful — "has the price *ever*
touched B" — and a stateful barrier needs something watching the price, which is a
keeper, which this design refuses to have. But an instrument's observation dates are
**terms**, and over a finite set of named moments the question is a pure function of
the readings at those moments. So the barrier is combinational, one transaction
settles it, and the two series in `test/fork/BarrierPath.t.sol` read the *same four
real rounds* and differ only in where the barrier sits: one pays `0.7996`, the other
pays nothing. See [§6.6](./ARCHITECTURE.md#66-a-barrier-needs-no-latch-it-needs-a-declared-schedule).

## The headline finding

TapeOut's processors are beacon proxies, and every published description of them —
including TapeOut's own TAP-02 and TAP-10, and Cerebr's README — says the
interpreter behind the beacon can be replaced.

**On X Layer that stopped being true on 22 October 2026.** Both circuit beacons had
their ownership renounced in one deliberate transaction, and the beacon address
inside every processor proxy is fixed at construction and nothing can rewrite it — the
proxy's 295-byte runtime holds one `DELEGATECALL` and one `CREATE2` and **no `SSTORE`
at all**, and the address is a literal in that runtime. (The ERC-1967 beacon slot is
also populated, which is why the stronger-sounding "not a storage slot" is not the
claim: the claim is that no code path can write it.) So
the interpreter is frozen for every processor on the chain, nobody can change it, and TAP-02's
one remaining open question — when stored netlists become immutable — is already
answered here, by a mechanism the specification does not mention.

```sh
cast call 0xf70d1ed4f62CF3780157B0b421b7E2F45bD0991C "owner()(address)" \
  --rpc-url https://rpc.xlayer.tech
# 0x0000000000000000000000000000000000000000
```

Full evidence, including the transaction and the bisected block,
in [§3.2](./ARCHITECTURE.md#32-the-interpreter-is-immutable--and-this-is-new).

## Attribution

The interpreter pin is the pattern used by **Stego** — MIT, Copyright (c) 2026 Stego
contributors, [github.com/kvzuobai/stego](https://github.com/kvzuobai/stego),
`contracts/src/PolicyRegistry.sol`. Our implementation is independent and adds the
netlist pin, but the idea of pinning TapeOut's beacon came from reading theirs, and
it belongs to them.

`tools/tap02/reference.py` and `tools/tap02/vectors.json` are TapeOut's own TAP-02
reference implementation and test vectors, MIT and CC0, kept **byte-identical** to
upstream so that a disagreement means the chain and the specification disagree
rather than that our decoder is wrong.

The payoff primitive, the conservation proof and the rounding discipline come from
**Aarka**, our own prior work, and are credited in
[§2.7](./ARCHITECTURE.md#27-honest-prior-art).
