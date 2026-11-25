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

### What Stamp itself takes

**Nothing. There is no protocol fee, and there is no admin key to add one.** Three exits only —
`claimSenior`, `claimJunior`, `redeem` — plus the author fee, and
[§2.5](./ARCHITECTURE.md#25-a-refund-needs-no-judgement-which-is-why-there-is-no-curator)
explains why a curator would be pure downside. That is a deliberate trade: the protocol's
credibility *is* that it cannot reach the money, and a protocol fee would cost more in
assurance than it could earn. The business is the instrument set, and the way to own the
instrument set is to author the instruments in it.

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
pre-IPO tokens are counted — so the range reported across trackers in November 2026 is
roughly **$4.6B–$4.9B**. The direction is not in dispute and the ordering is the point: this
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

Every one of them takes the same shape — **keep the exposure, add a debt** — and every one
can be liquidated. **None of them is on X Layer.**

Splitting is the same demand with the debt removed. Floor + Upside = the deposit at every
price, so the vault is solvent by construction: there is no borrow, no margin, no counterparty
and nothing a price move can seize. That is not a better rate than Kamino's, it is a different
risk shape, and it is the one a holder who cannot stomach a liquidation actually wants.

### What is reachable today

| Segment | Size | Reachable how |
| --- | --- | --- |
| **TapeOut circuit designers** | ~55 public projects building on TapeOut ([§3.12](./ARCHITECTURE.md#312-the-competitive-field-on-tapeout-measured)) | They are on GitHub and X today. Every one already knows how to tape out a circuit; none of them has a way to earn from one |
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
**Series #4 does not**: it escrows real `wNVDAx`, bought from the only pool on the chain that
holds any, which is how we know how thin that pool is.

And the thinness is the opportunity rather than a caveat. Measured live on the landing page:

> **$71.8M** of tokenised NVIDIA exists on X Layer. **$4,076** of it is in a market — 26.37
> shares across every Uniswap v4 pool combined. **0.006%.**

Seventy-one million dollars of equity exposure is sitting on this chain with nothing to do.
The protocol is correct and the market is early, and that is the right order for
infrastructure: **the instrument set has to exist before there is anything to trade in it.**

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
- **Circuit designers do not want revenue enough to tape out a payoff.** Testable in two weeks
  by asking ten of them.
- **Someone ships the same separation with a better surface.** Of ~55 TapeOut projects, **zero**
  are instruments and **zero** settle against an unreviewed stranger's circuit today — but the
  idea is not patentable and the moat is execution and the author relationships in item 1.
