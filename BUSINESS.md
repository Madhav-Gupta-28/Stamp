# Business

Who Stamp is for, what they pay for, and why they would come back. Every mechanism described
here is **already deployed**; nothing in this file is a roadmap item. Where a number is a
projection it is labelled as one.

---

## 1. What is actually being sold

Stamp is not selling a vault. Vaults are commodities. It is selling the thing that does not
exist anywhere else on X Layer:

> **A payoff function that neither counterparty can change, that no one had to approve, and that
> a stranger can verify in full before committing money.**

A netlist has no opcode for the clock, the caller or storage. The interpreter that runs it has
had its ownership renounced ([§3.2](./ARCHITECTURE.md#32-the-interpreter-is-immutable--and-this-is-new)).
So "the terms cannot change" stops being a promise backed by a team and becomes a property of
the chain. That is the product, and the collar is just the first thing written in it.

## 2. The three parties, and which one pays

| Party | What they get | What they pay |
| --- | --- | --- |
| **Instrument author** | a payoff they wrote, usable by anyone, that pays them whenever it is used | one tape-out: **0.0013 OKB**, plus BEM for transistors — and **zero** transistors if the circuit is REF-composed from existing components ([§3.21](./ARCHITECTURE.md#321-the-component-library-on-mainnet-385-gates-paid-for-once)) |
| **Maker** | sells the half of a position they do not want, at a price they name | gas, and the author fee on what they deposit |
| **Taker** | buys exactly the exposure they want, from terms they read first | the ask the maker set, and gas |

**The author is the customer.** The maker and the taker are the demand that makes the author's
position worth holding.

## 3. The revenue line that already runs

`StampSeries` takes a fee on every deposit and pays it to **whoever holds the circuit's NFT**:

```solidity
// src/Types.sol
uint16 authorFeeBps;   // <= MAX_AUTHOR_FEE_BPS, taken on mint, paid to ownerOf(circuitId)

// src/Instrument.sol
uint256 internal constant MAX_AUTHOR_FEE_BPS = 50;   // 0.50%, a hard ceiling
```

It is **not** discretionary, not upgradeable and not ours to redirect. It is in the instrument's
terms, so it is in the terms digest, so it is in the series' address: an instrument with a
different fee is a different instrument at a different address.

**It is running on mainnet right now.** Series 3 was created with `authorFeeBps = 50`:

```
deposited   1,000.000000 sCOLL
legs minted   995.000000          <- the 5.000000 difference is the author fee
paid to       ownerOf(circuit 2)
```

Series 1 and 2 set it to zero, so series 3 is where the path is visible. Read it yourself:

```sh
cast call 0xeB8A7e010E725026a0d5D51545e139213FAC8d70 'authorFeeBps()(uint16)' \
  --rpc-url https://rpc.xlayer.tech     # 50
```

**Disclosed plainly: on series 3 we hold circuit 2, so this fee returns to us.** The point is not
that we earned 5 stand-in tokens. It is that the mechanism executes, unprivileged, and that on an
instrument whose circuit someone else taped out, the identical path pays them instead — with no
agreement, no invoice and no ability for us to interfere.

### Why 0.50% is the ceiling rather than the target

A fee is a tax on the counterparty who deposits, and the vault's one invariant is that it can
always pay what it owes. A high fee would push authors to write payoffs that are attractive to
*write* rather than attractive to *hold*. 0.50% is high enough to matter on a position of size
and low enough that it cannot be the reason an instrument exists.

That is the design reason. The market reason is stronger and less flattering, so it is written
down too. **0.50% of notional is a lot next to an option premium.** If the upside on a position
sells for two percent of notional, fifty basis points is a quarter of the premium — well above
what a venue charges to match the same trade off-chain. Circuit #6 charges the full ceiling, so
the live demonstration is deliberately the worst case rather than a flattering one.

What stops it staying there is not our restraint, it is that the fee is **contestable**.
`min(x, 15600)` is 112 gates. Anyone can tape out the identical netlist — or a different one
computing the same payoff — for 0.0013 OKB, point
their own instrument at it and charge a basis point, and nothing in Stamp can prevent it —
there is no registry to be excluded from and no owner to appeal to. So the expected price of a
*commodity* payoff tends to zero, and the ceiling only ever gets paid for a payoff that is hard
to design. The cap exists to make the worst case knowable before anyone deposits; competition
decides the rest, and it is competition we deliberately cannot block.

### What Stamp itself takes

**Nothing. There is no protocol fee, and there is no admin key to add one.** Three exits only —
`claimSenior`, `claimJunior`, `redeem` — plus the author fee, and
[§2.5](./ARCHITECTURE.md#25-a-refund-needs-no-judgement-which-is-why-there-is-no-curator)
explains why a curator would be pure downside. That is a deliberate trade: the protocol's
credibility *is* that it cannot reach the money, and a protocol fee would cost more in
assurance than it could earn. The business is the instrument set, and the way to own the
instrument set is to author the instruments in it.

### What the buyer of a strike actually buys

The author fee follows `ownerOf(circuitId)`, so a taped-out strike is a transferable
revenue-bearing asset and TapeOut already runs the market for it. Worth being precise about
what changes hands, because it is more than a cash flow:

| | |
| --- | --- |
| **The fee stream** | 0.50% of every deposit against that strike, for as long as anyone uses it, paid by `_tryPay` to whoever holds the NFT *at the time of the deposit* |
| **The evaluation** | the netlist is on chain behind an interpreter whose beacon is renounced, so the payoff the buyer bought is the payoff that settles |
| **The interface** | the circuit's **ERC-6551 container**, which since 30 November holds Stamp's entire front end at `tape://2.2.436.tape` |

The third row is the one that needs DeWEB and has no off-chain equivalent. A container is bound
to its circuit NFT, so when the strike is sold the site goes with it. Hosting the interface on a
domain we control would mean selling someone a fee stream and a link that stops working the day
we stop paying for it; hosting it in the container means the asset is **self-describing** — it
carries the thing that explains it and lets people use it.

That is the entire argument for publishing on DeWEB, and it is a business argument rather than
an integrity one. The integrity question goes the other way: a term sheet is **not** published
there, because DeWEB attests the hash its publisher declared rather than the terms that will
settle ([§2.10](./ARCHITECTURE.md#210-why-the-term-sheet-is-derived-from-the-chain-not-published-to-it)).
Good host, bad anchor.

## 4. The market, sized honestly

### The market this sits in

Tokenised equities are the fastest-growing category of real-world asset on chain, and the
most actively traded one by a wide margin.

| | | |
| --- | --- | --- |
| Tokenised equities, market value | **~$4.8B** | November 2026 |
| Growth over the preceding year | **~2,800%** | from ~$963M in January 2026 |
| Share of the RWA market by value | **8%** | of ~$34.5B total |
| Share of RWA **on-chain trading activity** | **93%** | 8% of the value, almost all of the trading |
| xStocks specifically | **$874M** | September 2026 |
| Share of the global equity market | **~0.003%** | of roughly $150T |

Figures vary between sources by methodology — market cap against AUM, whether ETFs and
pre-IPO tokens are counted — so the range reported across trackers in November 2026 runs
from **$3.7B** (RWA.xyz, tokenised *stocks* only) to **$4.9B** (stocks and ETFs together).
The $4.8B above is Binance Research on 10 November; OKX put it at $4.63B on 9 November.
The lower bound is named deliberately: it is the figure a reader checking rwa.xyz will
find, and a range that excluded it would be the flattering half of the evidence. The direction is not in dispute and the ordering is the point: this
is a small, fast-growing market whose holders trade more than any other RWA cohort.

### The demand is already proven, by the thing we are not

A tokenised share can be held or sold, and holders evidently want a third option, because
lending markets have been built to give them one:

| Venue | What it offers against NVDAx | The catch |
| --- | --- | --- |
| **Kamino** (Solana) | borrow against xStocks, Chainlink-priced | liquidation |
| **NestUSD** | mint nUSD at **65% LTV**, 3% APR | liquidation |
| **Kraken** vaults | ~1.8% net APY on NVDAx | liquidation, 3-day withdrawal |
| **Bybit** | margin, crypto loans, institutional loans | liquidation, and centralised |
| **Levra** (X Layer, 22 Nov 2026) | Morpho markets against the **same** wNVDAx series #4 holds, 62.5% LLTV | liquidation — and **zero supplied**, so nothing can be drawn yet |

Every one of them takes the same shape — **keep the exposure, add a debt** — and every one
can be liquidated.

This table used to end with "none of them is on X Layer", and that stopped being true while
this document said it. Levra deployed eight Morpho markets on X Layer mainnet on 22 November,
including NVDA long and short against `0xa8ddb5Cd…50D5`, the token series #4 escrows. All
eight read `0` supplied and `0` borrowed from Morpho
`0xeb00C490E888286357dC5B0a35D37D9260D11Ab5` at the time of writing, so the correct claim is
narrower and more useful than the one it replaces: **the debt route to X Layer now exists, is
unfunded, and still carries a liquidation.** A holder who wants out of the downside today
cannot use it at any size, and a holder who uses it once it is funded accepts a 62.5%
threshold on an asset whose reference market is shut two days a week.

Both halves of that are two `cast` calls against a public RPC. The market's parameters, which
name our own collateral token and the threshold:

```sh
cast call 0xeb00C490E888286357dC5B0a35D37D9260D11Ab5 \
  "idToMarketParams(bytes32)(address,address,address,address,uint256)" \
  0x198bc6185b1da4e17abc2eba61a01d60c07959cb9a31ac5ce6dc6985835871d9 \
  --rpc-url https://rpc.xlayer.tech
# 0xB6CEceAB302E2E4948951eE7843FC24E92933061   loan token, USDC
# 0xa8ddb5Cd96b5222AFe198316E9A57CAA642850D5   collateral -- the token series #4 escrows
# 0x6964d40b507c6da717334eAe7B775C9F365d576D   oracle
# 0x5688FF1aBC4089cB69dC0F56727E696A49D77E24   interest rate model
# 625000000000000000                            lltv, 62.5%
```

And its depth, which is the part that decides whether anyone can use it:

```sh
cast call 0xeb00C490E888286357dC5B0a35D37D9260D11Ab5 \
  "market(bytes32)(uint128,uint128,uint128,uint128,uint128,uint128)" \
  0x198bc6185b1da4e17abc2eba61a01d60c07959cb9a31ac5ce6dc6985835871d9 \
  --rpc-url https://rpc.xlayer.tech
# 0 0 0 0 1795305698 0
#   supplied, supply shares, borrowed, borrow shares, created at, fee
```

`1795305698` is 22 November 2026, so the market is real and dated. The four zeros before it are
why the row above says the loan cannot be drawn rather than that nobody offers one.

Splitting is the same demand with the debt removed. Floor + Upside = the deposit at every
price, so the vault is solvent by construction: there is no borrow, no margin, no counterparty
and nothing a price move can seize. That is not a better rate than Kamino's, it is a different
risk shape, and it is the one a holder who cannot stomach a liquidation actually wants.

### What is reachable today

| Segment | Size | Reachable how |
| --- | --- | --- |
| **TapeOut circuit designers** | **209** public projects building on TapeOut, measured 7 Dec (119 on 29 Nov, 100 on 26 Nov — the field is compounding) ([§3.12](./ARCHITECTURE.md#312-the-competitive-field-on-tapeout-measured)) | They are on GitHub and X today, and every one already knows how to tape out a circuit. Two — Fusebox and Sworn — already pay their circuit's author, so the market is proven rather than hypothetical; what neither pays for is a **payoff**, because their circuits decide whether money moves or how a fund allocates, not how a deposit divides between two bearer claims |
| **X Layer DeFi users** | the chain's existing OKB/USDT holders | A collar on OKB needs no equity market, only a Chainlink feed, and X Layer has one |
| **Structured-product desks** | the people who sell collars, barriers and autocallables off-chain today | Later. They need a real underlying with real depth, which is section 4.2 |

**The circuit designer is the wedge**, and the pitch is one sentence:

> *Tape out a payoff. Every time someone trades an instrument that uses your circuit, you get
> paid. You do not need our permission, we never review your circuit, and we cannot change your
> terms.*

That is a credible offer to a designer today because it is already true in deployed code, and
because the cost of accepting it is one tape-out.

### What is not reachable today, and why we say so

The headline use — selling the upside on a tokenised equity position — **does not work on X Layer
yet**, and we measured that ourselves rather than discovering it later:

- Uniswap v4's singleton holds **0.311 NVDAx** across every pool ([§3.10](./ARCHITECTURE.md#310-the-underlying-tokenised-equity-on-x-layer)).
- WBTC has roughly **$126** of liquidity on the chain ([§3.18](./ARCHITECTURE.md#318-what-x-layer-will-actually-sell-you-measured-on-20-november)).

Series #1–#3 therefore use an openly mintable stand-in, labelled as such everywhere it appears.
**Series #4 does not**: it escrows real `wNVDAx`, bought from the only pool we could find on
the chain holding any when we measured on 25 November, which is how we know how thin that pool
is.

And the thinness is the opportunity rather than a caveat. Measured live on the landing page:

> **$71.8M** of tokenised NVIDIA exists on X Layer. **$4,076** of it is in a market — 26.37
> shares across every Uniswap v4 pool combined. **0.006%.**

Seventy-one million dollars of equity exposure is sitting on this chain with nothing to do.
The protocol is correct and the market is early, and that is the right order for
infrastructure: **the instrument set has to exist before there is anything to trade in it.**

That is the honest answer to "correct and unused", but it is only half of one, because it
concedes more than it has to. **The thinness bounds the size of the market, not whether the
mechanism works.** Splitting needs no depth at either end: the holder already holds the asset,
and the other half is sold by naming a price anyone can take — one counterparty, not a market
([§2.9](./ARCHITECTURE.md#29-a-counterparty-not-a-market)). A design that routed through an AMM
could not function at $4,076 of depth; an RFQ needs one person on the other side. So the right
statement of the risk is narrower than "no liquidity": it is that a thin float caps how large a
position can be unwound. The adoption question — the one number this project cannot generate for
itself — was answered on **1 December 2026**, when
[`0x3078…5785`](https://www.oklink.com/x-layer/address/0x30785a75D4b27c97B2326a6880c9782286eb5785),
a wallet nobody here controls, bought **the entire upside leg of series #4** unprompted: the real
wrapped-NVIDIA collar, not a stand-in. One fill is not adoption, but it is no longer zero, and it
is a fact about the instrument finding a buyer rather than about us.

And the asset where both problems vanish is already on the chain. A collar on **OKB** needs no
equity market and no first-party oracle: Chainlink's `OKB / USD` feed is live on X Layer at
`0x4Ff345b18a2bF894F8627F41501FBf30d5C5e7BE`, free to read and open to anyone, the same path
series #1–#3 settle through. The equity series is the hard case and was chosen deliberately;
the reachable one is the native asset, and it is a series creation away at ~0.00015 OKB.

### What bounds this, beyond liquidity

The payoff interpreter is TapeOut's, and TapeOut today means X Layer. So the serviceable
market is not the $3.7–4.9B asset class above, it is the X Layer slice of it. That is the
largest bound on this business and it is named here rather than left for a reader to find,
because a bound a reader finds for themselves costs more than one we hand them.

What is *not* bounded is the design. TAP-02 is a specification rather than a single
deployment; `SourceKind` is an abstraction over price sources rather than a hard-wired feed —
it already carries two mechanisms (`AggregatorV3`, live, and `DataStreamsV3`, implemented and
deliberately gated until a signed report can be fetched, [§14 item
1](./ARCHITECTURE.md#14-open-items-and-known-limits)), and adding a third is an enum member and
a decoder rather than a redesign; and the vault's arithmetic — Floor + Upside = the
deposit at every price — has no chain in it. The instrument set ports wherever a netlist
interpreter and a price source both exist. The deployment does not port by itself, and today
there is exactly one.

## 5. Unit economics

Measured, from real mainnet receipts ([EVIDENCE.md §6](./EVIDENCE.md)):

| Line | Cost |
| --- | --- |
| Deploy the whole protocol | 0.000444 OKB, once, already paid |
| Create one series | ~0.00015 OKB |
| One full lifecycle (mint, take, observe, two claims) | ~0.00030 OKB |
| Tape out one payoff circuit | 0.0013 OKB + 0.01 BEM per 112 gates |
| Tape out a **REF-composed** payoff | 0.0013 OKB + **0 BEM** |
| **Everything built and run to date** | **0.029942 OKB ≈ $2.43** (plus 0.025 OKB that bought the wNVDAx series #4 escrows, which is an asset rather than a cost) |

Marginal cost per instrument is therefore within rounding of zero, and there is no server, no
keeper and no bot to fund ([§4.5](./ARCHITECTURE.md#45-why-there-is-no-keeper)). The page is a
static file. **Stamp has no operating cost that scales with use.**

That matters more than it sounds: a protocol with no running cost does not need volume to
survive, so the instrument set can sit on chain being correct until a market arrives, and the
instruments stay valid when it does because nobody can change them.

### Projection, labelled as one

At 0.50% on deposits, an author's revenue is `0.005 × notional minted against their circuit`.
Nothing here forecasts that notional; X Layer's current depth would not support a large one.
The structural point is the one worth making: the author's revenue scales with **use of their
payoff by strangers**, not with their relationship to us, because there is no relationship to
have.

## 6. Why a user comes back

- **A maker** comes back because the alternative is an OTC trade documented in a PDF, where the
  other side's lawyer and the price move together.
- **A taker** comes back because the terms were readable before they committed, the settlement
  was recomputable afterwards, and the one unit of rounding dust went nowhere rather than
  somewhere.
- **An author** comes back because their circuit is an asset that earns without their
  involvement, and because the next instrument costs them 0.0013 OKB and no transistors.
- **None of them** can be rugged, repriced or de-platformed, because there is no key that
  would do it.

## 7. Go to market, next 90 days

1. **Recruit authors by hand.** Ten TapeOut circuit designers, individually. Pay the tape-out
   for the first five. Each accepted offer is a third-party instrument on mainnet — the claim
   that strangers' payoffs settle here stops being a capability and becomes a record.
2. **One instrument on a liquid underlying.** An OKB collar needs only the Chainlink feed, which
   X Layer has. That removes the stand-in caveat for one product without waiting for the equity
   market.
3. **Give the findings away.** The beacon-renouncement proof, the 437-processor census, the
   REF-composition economics and the TAP-02 conformance runner are useful to everyone building
   on TapeOut and cost us nothing to publish. Infrastructure is adopted by people who already
   trust the author.
4. **Upstream to TAP-02.** The interpreter-is-frozen finding belongs in the specification, not
   only in ours.

## 8. What would have to be true for this to fail

Stated because a business case that cannot be falsified is marketing:

- **X Layer never gets a liquid underlying.** Then Stamp is correct and unused. This is the
  live risk and we are not able to retire it ourselves.
- **Tokenised equities consolidate onto the chains their issuers run.** The issuers have their
  own rails and every incentive to keep flow on them. If that happens, the supply sitting on X
  Layer is a bridge artifact rather than a market, and the instrument set has to follow the
  asset. The design ports (section 4); the deployment would have to be redone.
- **Circuit designers do not want revenue enough to tape out a payoff.** Testable in two weeks
  by asking ten of them.
- **Someone ships the same separation with a better surface.** Of **100** TapeOut projects,
  **zero** are instruments and **zero** settle against an unreviewed stranger's circuit today —
  but the idea is not patentable.
- **The circuit library turns out not to be a moat.** This one deserves to be stated precisely,
  because the obvious reading of it is wrong and flattering. Fees accrue to
  `ownerOf(circuitId)`, so owning the circuits people use looks like an asset that compounds.
  For a *commodity* payoff it is not: `min(x, 15600)` is 112 gates, anyone can tape out the
  identical netlist (or a different one computing the same payoff) for 0.0013 OKB and point
  their own instrument at it, and nothing in Stamp
  prevents that — nor should it, since the whole argument is that no one can be excluded. **So
  the library compounds only where the payoff is expensive to get right**: barriers with a
  declared schedule, multi-source payoffs, anything path-dependent
  ([§6.6](./ARCHITECTURE.md#66-a-barrier-needs-no-latch-it-needs-a-declared-schedule)). That is
  where authoring effort belongs, and it is the honest answer to "what stops a fork".
