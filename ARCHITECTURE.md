# Stamp — Architecture

**Sell the half of your position you don't want, under terms neither side can change.**

> You hold a tokenised stock. You want to keep the downside protection and sell
> the upside above a strike. Stamp lets you offer exactly that, at a price you
> set, to anyone — and settles it against a payoff that is a taped-out circuit:
> an artifact with no opcodes, which cannot read the clock, cannot see who is
> calling, and cannot answer differently tomorrow. Not because it was audited,
> but because there is nothing in it that could.
>
> There is no pool, no market maker and no liquidity assumption. There are two
> people who disagree about a price, and a chip that settles between them.

---

## §0 How to read this file

This is the complete specification. Someone with no prior context should be able to
build Stamp from this document alone, from an empty directory to a production
deployment on X Layer.

Every number, address, selector, revert string, gas figure and byte layout below was
**verified against X Layer mainnet (chain 196) or against a primary specification
document on 2026-11-18**, at pinned block **76,251,727** unless another block is
named. The command that produced each value is printed beside it so a reader can
re-check rather than trust. Where a claim is an assumption or could not be closed,
it is marked **ASSUMPTION** or **UNVERIFIED** in bold, and [§14](#14-open-items-and-known-limits)
lists every one in a single place.

Five conventions:

- **Corrections are kept, not deleted.** Where an earlier belief was wrong and
  measurement killed it, the wrong version is stated next to the right one.
  [§16](#16-corrections--claims-that-were-wrong-and-how-they-were-caught) is the
  ledger of every claim this project got wrong, and it is the most expensive part
  of this document.
- **Where published documentation disagrees with the network, the network wins**,
  and the disagreement is recorded. Three such disagreements are recorded in
  [§3](#3-verified-chain-facts); all three are in TapeOut's own specifications and
  all three are in our favour.
- **Nothing is asserted that a test does not cover.** [§12](#12-test-plan) is the
  audit: if a guarantee is claimed here, a named test enforces it.
- **No marketing.** Every sentence is a mechanism, a measurement, or a stated limit.
  [§15](#15-positioning) is the one section allowed to be prose, because it exists
  to be copied into a README and a landing page.
- **Prior work is named, including our own.** [§2.7](#27-honest-prior-art) is
  explicit about what Stamp inherits from Aarka, Stego, Cerebr and from fifty years
  of fixed-income practice.

| Section | What it answers |
| --- | --- |
| [1](#1-the-problem) | The problem, and the failure this design is a response to |
| [2](#2-why-this-mechanism-is-correct) | Why this mechanism is correct, from first principles |
| [3](#3-verified-chain-facts) | Verified chain facts, and how to reproduce every one |
| [4](#4-system-architecture) | System architecture and component boundaries |
| [5](#5-the-contracts) | The contracts, in full |
| [6](#6-the-instrument-abi-l0) | The instrument ABI — the part that makes this infrastructure |
| [7](#7-user-flows) | User flows |
| [8](#8-the-arithmetic) | The arithmetic, with the solvency proof |
| [9](#9-failure-modes) | Failure modes |
| [10](#10-threat-model) | Threat model |
| [11](#11-invariants) | Invariants |
| [12](#12-test-plan) | Test plan |
| [13](#13-build-order--the-18-day-map) | Build order, as an 18-day map with a cut list |
| [14](#14-open-items-and-known-limits) | Open items and known limits |
| [15](#15-positioning) | Positioning, the business model, and the scorecard |
| [16](#16-corrections--claims-that-were-wrong-and-how-they-were-caught) | Corrections |
| [17](#17-sources) | Sources |
| [A](#appendix-a--the-37-circuit-conformance-table) | The 37-circuit TAP-02 conformance table |
| [B](#appendix-b--the-collar-netlist) | The collar netlist, and how it is verified |
| [C](#appendix-c--the-field-measured) | The competitive field, enumerated on chain and on GitHub |

---

## 1. The problem

### 1.1 The bottleneck is the instrument set, not the settlement

Every on-chain derivatives venue ships a **menu**. Opyn had European options.
Ribbon had covered calls. Pendle has PT and YT. Aarka — our own prior work — has a
floor and an upside. The menu is short because each item on it is Solidity that
somebody wrote, deployed, audited and now maintains. Adding an item is a protocol
upgrade.

Traditional finance does not work this way. A structured-products desk writes a
term sheet. The term sheet is a document; the desk does not redeploy its settlement
system to add an autocallable. The payoff is **data** the settlement system
consumes, not code the settlement system *is*.

The reason on-chain venues cannot do this is specific and worth stating precisely:

> **A payoff written by a stranger, which a settlement path calls, is a security
> hole.**

Not a risk to be managed — a hole. A contract you invoke to decide who gets paid
can re-enter you, can read `block.timestamp`, can read `msg.sender`, can
`delegatecall` somewhere else, can answer one way in simulation and another way in
the transaction, and can be replaced tomorrow by whoever holds its proxy admin.
This is why every venue that lets third parties define a payoff puts a human in
front of it: a curator, a committee, a whitelist, a bond, a review queue. The
whitelist is not timidity. It is the correct response to calling code you did not
write.

### 1.2 A netlist is not a contract

TapeOut stores circuits on chain as **netlists**: a byte string of records drawn
from an element set of exactly three opcodes — `0x00` NAND, `0x01` LATCH, `0x02`
REF ([§3.4](#34-tap-02-conformance-on-x-layer-run-for-the-first-time)). A netlist
is not executed. It is *interpreted*, by one fixed interpreter, through a
`view` function.

So the list of things a payoff written by a stranger can do changes completely:

| A Solidity payoff can | A netlist payoff can |
| --- | --- |
| read `block.timestamp`, `block.number` | — there is no opcode for it |
| read `msg.sender`, `tx.origin` | — there is no opcode for it |
| `SLOAD` anything | — there is no opcode for it |
| `CALL` / `DELEGATECALL` anywhere | REF only, and only to another TapeOut circuit on the same immutable interpreter |
| be replaced through a proxy admin | — `tapeout` has no setter; stored netlists have no write path |
| return one answer in `eth_call` and another in the transaction | — the function is the same pure function either way |

That table is the whole project. It is not a claim about how careful the author
was. It is a claim about the *expressive power of the artifact*, and it is why
Stamp's vault can accept an instrument written by someone it has never heard of,
with no whitelist, no review, no bond and no curator.

### 1.3 The honest counter, and the rebuttal

The honest counter is: you could scan a Solidity payoff's bytecode yourself and
prove it is pure. Reject `TIMESTAMP`, `CALLER`, `SLOAD`, `DELEGATECALL`,
`SELFDESTRUCT`, and refuse anything that does not pass.

You can. We tried. It fails for a reason that is not about effort:

- A bytecode purity checker has to be sound against **dynamic jumps**, so it has to
  reconstruct the control-flow graph of arbitrary EVM bytecode, which is
  undecidable in general and in practice requires a solver.
- It has to be sound against `DELEGATECALL` into code chosen at runtime.
- It has to be sound against a `CREATE2` metamorphic redeploy: the address you
  checked is not the code that will answer.
- And then the safety of every instrument in the venue rests on **a verifier we
  wrote**, which nobody else has audited, against an adversary who only has to be
  right once.

Stamp would be swapping a protocol-enforced property for our own homework. A judge,
an auditor and a user would all be right to trust the protocol over us. We do not
ask them to.

### 1.4 What makes this possible on X Layer specifically, and not elsewhere

Three measured facts, each verified below, and each one a hard requirement:

1. **The interpreter cannot be replaced.** TapeOut renounced ownership of both
   circuit beacons on X Layer on 22 October 2026, and the beacon address inside
   every processor proxy is fixed at construction: the proxy runtime holds no `SSTORE`
   at all, so no code path can rewrite it. There is no admin
   key over the interpreter. This is *not* true on BNB Smart Chain, where the same
   beacon is still owned by the factory ([§3.2](#32-the-interpreter-is-immutable--and-this-is-new)).
2. **Interpretation is cheap enough to settle in a transaction.** 2,303 gas per
   gate against a **210,000,000** block gas limit that runs 1.5–3.5% full
   ([§3.5](#35-the-cost-model-measured-on-37-live-circuits)).
3. **Composition is free.** A REF-composed circuit burns **zero** transistors.
   Proven from four live tape-out receipts
   ([§3.11](#311-tapeout-economics-measured-from-four-live-receipts)). The first
   author of a divider pays for it; every instrument that uses it afterwards pays
   0.0013 OKB and nothing else.

### 1.5 The concrete failure this design is a response to

A holder of 100 tokenised NVDA wants to keep the downside protection and sell the
upside above $220 for the next quarter. Today, on any chain, they have three
options:

1. **Sell a call on a centralised venue.** Requires an account, KYC, margin, and
   the venue's permission to trade that underlying at all.
2. **Use an on-chain options protocol.** None of them list tokenised equities,
   because listing an underlying is a governance action and the long tail is not
   worth a vote.
3. **Borrow against the position and buy protection.** Introduces a loan, a
   liquidation price, and a keeper that can fail.

Option 3 is the one that actually gets built, and it is the one that fails.

Stamp's answer is none of the three. The holder posts an **offer**: 100 units of
the upside leg of a published instrument, at 5 USDC each. Anyone can take it, in
part or in whole. When someone does, the holder has 500 USDC and a floor, the
taker has the upside, and the terms of the trade are a netlist that neither of
them can alter afterwards. There is no loan, so there is no liquidation price.
There is no venue listing, so there is no governance. There is no keeper, so
there is nothing to fail.

### 1.6 What this is not, said at the start

A design in this shape invites one specific and fair suspicion, so it is worth
disposing of before the mechanism: *"you deposit one token and get two, and then
you have to go and sell one somewhere."*

That describes a split-token vault, which is 2020-era DeFi and is not what this
is. The distinction is [§2.9](#29-a-counterparty-not-a-market), and it is
load-bearing rather than cosmetic:

- **A split-token vault needs a market.** It mints both legs to the depositor and
  assumes a venue exists where the unwanted leg can be sold. On X Layer no such
  venue exists — Uniswap v4's singleton holds **0.311 NVDAx** across every pool
  ([§3.10](#310-the-underlying-tokenised-equity-on-x-layer)) — so a design that
  depends on one is a design that does not work here.
- **Stamp needs a counterparty.** The two legs are created *as a trade*, at a
  price the maker names, and the two sides hold them by construction. No pool, no
  market maker, no auction, no liquidity.

The product is a term sheet, not a farm. Nothing in it offers a yield, and
[§2.6](#26-what-is-explicitly-not-claimed) says so in the protocol's own words.

## 2. Why this mechanism is correct

### 2.1 The one invariant

> **The circuit chooses the split. The vault enforces that a split is all it can
> choose.**

A payoff circuit returns one unsigned integer `num`. The vault turns it into a
weight and does the division itself:

```
w      =  min(num, den) * ONE / den      ONE = 1e18, den declared by the instrument
senior =  collateral * w / ONE           floored
junior =  collateral - senior            the remainder, never recomputed
```

`den` is the instrument's declared denominator ([§6.1](#61-the-contract-in-one-rule)).
`min(num, den)` makes `w <= ONE` unconditionally, and the junior leg is the
*remainder*, never an independent division. So

```
senior + junior == collateral
```

is an identity the compiler enforces, at every `num`, with no rounding dust created
or destroyed anywhere. Conservation is arithmetic that happens **outside** the
circuit, so it is not a property the circuit is trusted to have.

The consequence is the reason there is no curator. The worst thing a malicious or
simply broken netlist can do is **misallocate between two claim classes who both
chose that instrument**. It cannot mint, cannot drain, cannot reach another series,
cannot touch another token, and cannot take more than the collateral that was
deposited against it.

### 2.2 Three layers of containment, each sufficient against a different adversary

The containment is not one argument, it is three independent ones. Each holds even
if the other two are wrong.

| Layer | Enforced by | Holds even if |
| --- | --- | --- |
| **1. Purity** | We `STATICCALL`. The EVM reverts any `SSTORE`, `LOG`, `CALL` with value, `CREATE` or `SELFDESTRUCT` inside the frame. | the interpreter is malicious, or is replaced |
| **2. Blindness** | The netlist element set is `{NAND, LATCH, REF}`. There is no opcode that reads the environment; a circuit's only inputs are the bytes we pass. | the netlist author is malicious |
| **3. Bounded damage** | The conservation envelope ([§2.1](#21-the-one-invariant)) | both of the above are wrong |

Layer 1 is worth dwelling on, because it is the one people assume is a
declaration. It is not. `eval` and `step` are declared `view`, but we do not rely
on the declaration: we reach them through `STATICCALL`, so the *EVM* forbids state
change in that frame regardless of what the callee's code says. A non-`view`
implementation would revert, not succeed.

Layer 2 is the one that needs the interpreter to be honest, since the interpreter
is the only place an environment read could enter. [§3.2](#32-the-interpreter-is-immutable--and-this-is-new)
is why that reduces to "audit 12,562 bytes once, at a fixed address, forever"
rather than "trust an admin key".

### 2.3 Why `step` matters, and why it is safe

`step(uint256 id, bytes state, bytes inputs) → (bytes newState, bytes outputs)` is
**pure**: the caller passes the state in and gets the next state back. Nothing is
written to the processor. TapeOut also exposes a state-changing `beat(...)` which
keeps state on chain; Stamp never calls it.

This matters because it makes **path-dependent** instruments possible — a barrier
that knocks out if the price ever traded through a level, an autocallable, an
Asian average — with the state living in Stamp's own storage and the circuit
remaining a pure function. Path dependence is where a menu-based venue stops and a
term sheet keeps going.

### 2.4 The oracle is a property of the instrument, not of the protocol

Stamp does not have an oracle. It has an **observation socket**.

An instrument declares, at registration and immutably: what it observes, how the
answer is scaled, and how many bits of it are fed to the circuit. The vault reads
exactly that and nothing else. There is no protocol-level feed address, no
governance over price sources, and no admin who can repoint one.

The reference observation source is **Chainlink Data Streams**, which on X Layer is
live and permissionless to **verify**, though a report costs $150/month to **fetch** ([§3.9](#39-chainlink-data-streams-on-x-layer-the-verifier-is-free-the-data-is-not)).
That shape is unusually good for this design, because the price arrives as a
**report the settler supplies and Chainlink's own verifier checks**:

```
settler -> Stamp: (seriesId, signedReport)
Stamp   -> Chainlink VerifierProxy: verify(signedReport)      <- Chainlink checks the signature
Stamp   -> circuit: eval/step(packed observation)             <- STATICCALL, pure
Stamp   -> itself: senior = collateral * w / ONE              <- arithmetic
```

Read the trust in that sequence: the signature is checked by Chainlink's contract,
the payoff is computed by an immutable interpreter over a netlist with no opcodes,
and the division is arithmetic. **Nothing in the settlement path is privileged code
we wrote, and nothing in it is an admin key.**

**The honest counter.** "No oracle" would be a lie, and we do not say it. A buyer
of an instrument is accepting that instrument's declared observation source. What
is true, and is the whole of the claim, is narrower and checkable: the choice is
the *instrument's*, it is visible before purchase, it is immutable after
registration, and nobody — including us — can change it afterwards. If a source
lies, the damage is bounded by [§2.1](#21-the-one-invariant) to misallocation
between the two claim classes of that one series.

### 2.5 A refund needs no judgement, which is why there is no curator

Stego — the closest prior work on TapeOut, and the project we learned the
interpreter pin from — gates its registry behind an owner: `addSlot`, `approve`
and `repin` are all `onlyOwner`, and `propose()` reverts while the processor is
upgraded. That is the correct design *for Stego*, and the reason is structural:
Stego's circuit authorises an **action**. When its trust chain breaks, somebody has
to decide whether the next action may proceed, and a decision needs an authority.

Stamp's circuit settles a **ratio**, once, at one declared observation. When our
trust chain breaks, nothing needs deciding: the series degrades to
*redeem-as-a-set* and every depositor takes back exactly what they put in. Nobody
loses principal; only the structured payoff voids.

```
pin intact at settlement  ->  settle at w, both claims pay out
pin broken at settlement  ->  settlement is permanently refused;
                              redeem(senior + junior) stays open forever
```

A refund requires no judgement. A permission does. That asymmetry, and not an
ideological preference, is why Stamp has no owner, no pause, no upgrade path and no
privileged withdrawal.

### 2.6 What is explicitly not claimed

- **Not** that tranching is new. It is not; see [§2.7](#27-honest-prior-art).
- **Not** that there is no oracle; see [§2.4](#24-the-oracle-is-a-property-of-the-instrument-not-of-the-protocol).
- **Not** that a netlist payoff is *correct*. It is incapable of misbehaving; it is
  perfectly capable of being wrong. An author can tape out a circuit that computes
  nonsense, and buyers of that instrument will get nonsense, bounded by
  [§2.1](#21-the-one-invariant). Stamp's answer to "is this payoff right?" is that
  the netlist is public, the interpreter is immutable, and the payoff is therefore
  exhaustively checkable off-chain by anyone, for all inputs
  ([Appendix B](#appendix-b--the-collar-netlist)) — not that someone vouched for it.
- **Not** that the instrument is a security, or that it is not. Stamp is a
  settlement mechanism; the legal character of any particular instrument is the
  author's problem and the user's, and nothing in this design opines on it.
- **Not** that Stamp is cheaper than a centralised desk. It is slower and more
  expensive per trade than an exchange matching engine. What it is, is open.
- **Not** that TapeOut is audited. It is not; see [§10.2](#102-what-is-deliberately-trusted).

### 2.7 Honest prior art

| Prior work | What it did | What Stamp takes, and what it changes |
| --- | --- | --- |
| **Treasury STRIPS** (US, 1985) | Split one bond into independently tradable principal and coupon claims | The idea that one instrument becomes two claims that sum to it. Fifty years old. |
| **Structured credit tranching** (1980s onward) | Senior/junior claims on one pool | Same. Not new, and we do not say it is. |
| **BarnBridge SMART Alpha, Tranchess, Pendle** | On-chain senior/junior and PT/YT splits | The on-chain form. All three ship a fixed menu; the payoff is Solidity. |
| **Aarka** (ours, 2026) | `floor = min(S,K)/S`, `upside = max(0,S−K)/S`, in-kind, no debt, no liquidation, no auction. 213 unit + 92 fork tests, 5 audit rounds | The primitive, the conservation proof ([§8](#8-the-arithmetic)) and the rounding discipline, carried over directly and credited. Aarka proved it **with an oracle and a closed menu of three products**. Stamp drops the protocol-level oracle and opens the menu to anyone. |
| **Stego** (MIT, 2026) | A vault on TapeOut whose circuit gates an action; pins TapeOut's beacon implementation; streams 25% of mint proceeds to circuit authors | **The interpreter pin is theirs** and is credited in `src/CircuitPin.sol` and the README. Stamp adds the netlist pin, and removes the curator for the reason in [§2.5](#25-a-refund-needs-no-judgement-which-is-why-there-is-no-curator). |
| **Cerebr** (2026, prior TapeOut hackathon winner) | Neural circuits on TapeOut; first contracts to call `eval` from inside a transaction; disclosed TapeOut's upgradeability honestly in its own README | The demonstration that `eval` is reachable in a transaction. Its stated caveat — "upgradeable and unaudited, and their owner can change code and fees" — was true when written and is now **half false**, which [§3.2](#32-the-interpreter-is-immutable--and-this-is-new) documents with evidence. |
| **Morpho on X Layer** (2026) | Lending markets, including loans against tokenised stocks | The nearest live competitor for the same user. It is a loan: there is a liquidation price and a keeper. Stamp has neither, and cannot offer leverage. Different products for the same holder. |

### 2.8 Design ledger — what was tried and killed

| Tried | Killed because |
| --- | --- |
| A Solidity `IPayoff` interface with a bytecode purity verifier | [§1.3](#13-the-honest-counter-and-the-rebuttal). Soundness against dynamic jumps, `delegatecall` and metamorphic redeploys is our homework against a protocol-enforced alternative. |
| Letting the circuit return **both** legs | Two independently floored divisions can sum to `ONE − 1`, which strands dust and makes conservation a property to reason about rather than an identity. The junior leg is the remainder. Inherited from Aarka §6.1. |
| A curator who re-pins after a TapeOut upgrade (Stego's model) | [§2.5](#25-a-refund-needs-no-judgement-which-is-why-there-is-no-curator). A refund needs no authority, so introducing one would be pure downside. |
| Hard-coding the processor proxy code hash as an admission check | TapeOut did exactly this in its own DeWEB hub and it broke: the factory was recompiled, 43 of 430 processors fell outside the constant, and the dependent contract had to be replaced ([§3.8](#38-two-proxy-code-variants-and-what-tapeouts-own-hub-got-wrong)). Stamp pins per instrument at registration instead, so a recompile cannot orphan anyone. |
| Reading the ERC-1967 beacon slot on chain | A contract cannot read another contract's storage. The beacon is recovered from the proxy's **code** instead, where it is a `PUSH32` immutable at byte offset 36 ([§3.3](#33-all-430-processors-exhaustively)). |
| Deriving circuit size from `circuitInfo`'s fourth field and refusing large ones | The field is the flat gate count and is honest ([§16.1](#161-circuitinfos-fourth-field-is-an-element-count-not-a-gate-count-wrong)), but it still does not bound cost, because a REF adds ~31,600 gas of its own on top of the gates inside it. Cost is bounded with a **gas cap** on the staticcall, not with a size check. |
| Approximating the payoff with a piecewise-linear lookup to avoid an in-circuit divider | A financial instrument that is approximately right is wrong. |
| An **in-circuit 20-bit divider** — designed, costed at ~11,000 gates and ~26 M gas, then deleted | The denominator of every ratio payoff is something the vault already has: a declared observation. Letting the instrument *name* its denominator and having the vault do the one division ([§6.1](#61-the-contract-in-one-rule)) makes the collar **171 gates instead of 11,000**, and makes the payoff **exact** instead of quantised to the output width. The envelope is preserved by `min(num, den)`, so the vault still only ever divides. The divider survives as an optional REF component for payoffs whose denominator is not an observation. |
| Rule 3 as a hard **requirement** that the interpreter be provably frozen | It rejected instruments that are safe. The Pin already detects any interpreter change and the series falls back to returning principal, so "frozen" buys a stronger *claim*, not safety. And gating admission on a code hash is the §3.8 mistake. It is now a recorded flag, and the conjunction of both conditions rather than the disjunction. |
| `ONE = 10_000` (basis points), the first choice | With the vault doing the division, the scale costs the circuit **nothing**, so there is no reason to pay for precision in gates. `ONE = 1e18` matches Aarka and removes quantisation from the payoff entirely. |
| The names Plinth, Kavach, Coverage, Collar, Carve, Hundi, Bench, Deed, Scrip, Ledge, Etch, Ingot, Arca | Recorded in `naming-doctrine`. Carve collided with CARV, an OKX investment. Arca collides with NYSE Arca and with Arca Labs, both in this exact sector. Ingot means the unformed blank, and reads as bullion. Etch's most famous referent is a toy whose whole function is being erasable. |

### 2.9 A counterparty, not a market

This is the decision that changed the design, and it came from a measurement that
contradicted an earlier draft of this document.

**The measurement.** On X Layer, NVDAx has real supply (363,255 tokens on
2026-11-19, growing 7.8% in a day) and real movement (~10,000 transfers a day,
with a $2.1M wrapper vault behind it). But across *every pool in Uniswap v4's
singleton* there are **0.311 NVDAx**. The liquidity on this chain is in the stock
itself, not in anything derived from it, and eighteen days is not long enough to
create a market in a new claim token.

**What that kills.** The first version of this design minted both legs to the
depositor and left them to sell the one they did not want. That is only a product
if a venue exists. Here it is a product with one working half, and
"single-sided bootstrap" — true, and inherited from Aarka — papers over it:
being able to *mint* with one user is not being able to *sell* with one user.

**What replaces it.** Creation becomes the trade:

```
maker:  open(100e18, ask = 5 USDC per leg, quote = USDC)
            100 senior legs  -> the maker
            100 junior legs  -> escrowed in the series, offered at 5 USDC each
taker:  take(maker, 40)
            40 × 5 = 200 USDC  -> the maker, directly
            40 junior legs      -> the taker
maker:  cancel(60)             -> the unsold 60 junior legs return to the maker
```

Six properties, and each one is the answer to an objection:

| Property | Why it matters |
| --- | --- |
| The maker names the price | No oracle for the premium, no pricing model in the protocol, nothing to manipulate |
| The quote asset goes **maker ↔ taker directly** | The series never holds or routes a second asset. Inherited from Aarka §2 and preserved exactly |
| Partial fills | A 100-unit offer can be taken 40 at a time by different people |
| `cancel` returns the unsold legs | The maker then holds both legs, which **is** the old design. So this change is strictly additive: the previous behaviour is now the "nobody took it" branch |
| No pool, no AMM, no auction, no schedule | Nothing to bootstrap, nothing to seed, no inventory risk |
| Both legs are held by people who chose them | The claims never need a secondary market to have been worth creating |

**The honest tension.** Aarka's architecture says, in its own §1, that there is no
auction — because every on-chain options protocol that died (Ribbon, Lyra, Dopex)
sold inventory through a scheduled auction into a handful of market makers. A
fixed-price offer is not an auction: there is no schedule, no clearing price, no
privileged taker and no inventory held by the protocol. It is a limit order with
one side. But the family resemblance is close enough that it should be named here
rather than discovered by a reader.

**What is still not solved.** The claims remain illiquid *after* creation. A taker
who changes their mind before settlement has no venue to exit into, and must hold
to settlement or find a bilateral buyer. That is a real limit, it is listed in
[§14](#14-open-items-and-known-limits) item 3, and the design's answer is only
that holding to settlement is a complete outcome rather than a trap: both legs
pay at settlement, and `redeem` is open to anyone holding a matched pair.

### 2.10 Why the term sheet is derived from the chain, not published to it

The terms of a Stamp instrument are canonical on chain, in the series' own immutables
([§5.1](#51-instrument--what-the-author-commits-to-once)). That is the truth of what will
settle. But nobody can read a struct, and the gap between "the terms are on chain" and "a person
can see the terms" is exactly where mis-selling lives.

**The term sheet is therefore not a published document at all. It is rendered from the chain,
every time it is read**, by a pure function of the series' own state — in the browser for a
reader, or by `tools/termsheet.py` for anyone who wants to check a copy somebody else is
showing them.

That removes the problem rather than solving it. There is no stored artifact that *could*
disagree with the chain, so there is no question of whether a published page is honest. The
cost is archival permanence: if our site disappears, the renderer is in the repository and
anyone can regenerate the page from chain.

`StampTerms` still computes `termsDigest = sha256(canonical terms)` on chain at registration,
and that stays load-bearing: it is how a reader checks a term sheet they were handed *by
someone else* — re-render from chain, compare bytes. The digest is the anchor, and it works
wherever the page came from.

#### Why not DeWEB — kept here because it is the obvious v2

TapeOut's DeWEB (TAP-10) would host the page in the circuit's own ERC-6551 container, served on
chain by `SiteRegistry` with a SHA-256 per file. It was specified into this document and then
taken out. The measurements are in [§3.13](#313-deweb-is-live-free-to-activate-and-almost-unused)
and remain valid; the decision not to use it for v1 rests on three things:

1. **DeWEB's integrity guarantee is not the one that matters.** It proves the bytes match the
   SHA-256 the *publisher* declared. A dishonest author publishes a flattering term sheet with a
   perfectly correct hash, and a conforming reader renders it as verified. The claim that
   matters — *these bytes are the terms that will settle* — can only come from `termsDigest`,
   and that is free.
2. **The rendering approach has no artifact to attack**, so DeWEB's takedown resistance protects
   something that no longer needs protecting.
3. It costs **0.08 OKB** per container, which cannot be avoided: `putFile` to an unopened
   container reverts, verified by simulation from the real circuit holder. The same fee gates
   TapeSend, and TapeKit is a reader with nothing to read without it.

**What would bring it back.** One property has no off-chain equivalent: the container is bound
to the circuit NFT, so a term sheet published there **travels with the circuit when it is sold**
on TapeOut's market. The moment instruments are traded as assets rather than merely used, that
stops being decoration. The publishing path in `tools/termsheet.py` is kept and tested for that
reason, and the renderer stays hosting-agnostic so the decision can be revisited without
rework.

The terms of a Stamp instrument are canonical on chain, in the `Instrument` struct
([§5.1](#51-instrument--what-the-author-commits-to-once)). That is the truth of
what will settle. But nobody can read a struct, and the gap between "the terms are
on chain" and "a person can see the terms" is exactly where mis-selling lives.

DeWEB (TAP-10) closes it. Every circuit NFT has an ERC-6551 container, and
TapeOut's `SiteRegistry` serves files from that container, on chain, with a
SHA-256 for every file. So an instrument's human-readable term sheet can live at

```
tape://<circuitId>.2.<processorNumber>.tape        2 is X Layer's area code
```

hosted by the circuit itself, with no server, no domain and no gateway that can
lie. **Verified on X Layer**, and cheaper than expected
([§3.13](#313-deweb-is-live-free-to-activate-and-almost-unused)): opening a
container costs **0.08 OKB** once, activating the name costs **nothing**, and
writing the file costs gas.

The part that makes this more than decoration is that the page is **checkable
against the chain**:

1. Stamp computes `termsDigest = sha256(canonical encoding of the Instrument)`
   on chain, with the SHA-256 precompile, at registration. It is a pure function
   of the pinned terms.
2. `tools/termsheet.py` renders the canonical term sheet deterministically from
   those same terms, and the rendering carries the digest.
3. The page is published to the container with `putFile(..., sha256Hash, data)`.
4. Anyone — a buyer, a judge, the lens — reads `fileInfo(container, path)` and
   compares. **If the published page is not the canonical rendering of the
   on-chain terms, the comparison fails and the lens says so.**

So the author cannot publish a term sheet that flatters their instrument. They can
publish the true one, or a page that is visibly not the true one. This is the same
move as the rest of the design: replace a promise with something that cannot
answer differently.

---

---

## 3. Verified chain facts

Every value in this section was read from X Layer mainnet on **2026-11-18**, at
block **76,251,727** unless stated, through the public endpoint
`https://rpc.xlayer.tech`. Reproduce any of them with the command printed beside
it. Nothing here is modelled, estimated, remembered or quoted from a dashboard,
except where explicitly marked *estimated* or *secondary*.

### 3.1 Network

| | Value | How it was read |
| --- | --- | --- |
| Chain ID | **196** | `cast chain-id --rpc-url https://rpc.xlayer.tech` |
| Stack | **OP Stack** (migrated from a Polygon CDK zkEVM) | X Layer developer docs |
| Native gas token | **OKB** | X Layer developer docs |
| Block time | **exactly 1.000 s** | measured over 100, 900, 9,000 and 90,000-block windows; all four give 1.000 |
| Block gas limit | **210,000,000** | `cast block <n>` — constant across every block sampled |
| Observed block utilisation | **1.5 – 3.5 %** of the limit; max 3,268,413 in a 200-block sample | sampled every 20th block over 200 blocks |
| Transactions per block | 19 – 29 in the same sample | |
| Base fee | **20,000,000 wei** (0.02 gwei) | `cast gas-price` returned 20,000,001 |
| Finality | optimistic rollup, **7-day challenge period**; the sequencer's latest blocks can be reorganised until posted to L1 | X Layer docs; corroborated by TAP-10, which uses the `safe` tag on X Layer for this reason |
| Public RPC rate limit | 100 requests/sec per IP; `eth_getLogs` is capped at a **100-block range** | documented, and the log cap was hit and confirmed |

```sh
cast chain-id --rpc-url https://rpc.xlayer.tech                 # 196
cast block 76251727 --rpc-url https://rpc.xlayer.tech | grep gasLimit   # 210000000
```

The 7-day challenge period and the 1-second block time together set the settlement
design: an observation is a point-in-time read on an L2 whose recent history is not
final. [§9](#9-failure-modes) and [§5.3](#53-stampseries--settlement) handle it with
a challenge window rather than by pretending the sequencer is trustworthy.

The utilisation figure is load-bearing and is the reason this design is possible
here and not on Ethereum. A 23,000,000-gas settlement is 11% of one X Layer block
and competes with nothing. The same transaction does not fit in an Ethereum block
at all.

### 3.2 The interpreter is immutable — and this is new

This is the single most important fact in this document, it was found by reading
storage rather than documentation, and **it contradicts every published description
of TapeOut, including TapeOut's own.**

TapeOut processors are ERC-1967 **beacon proxies**. The usual conclusion — and the
one Cerebr's README states honestly, and TAP-02 and TAP-10 both state — is that the
interpreter behind the beacon can be replaced by whoever owns the beacon, so a
stored netlist's meaning is not permanent.

On X Layer that stopped being true on **22 October 2026**.

```sh
B=0xf70d1ed4f62CF3780157B0b421b7E2F45bD0991C   # the circuit beacon
cast call $B "owner()(address)"       --rpc-url https://rpc.xlayer.tech
# 0x0000000000000000000000000000000000000000
cast call $B "implementation()(address)" --rpc-url https://rpc.xlayer.tech
# 0x977f217887E085D298Cb3819cDAD5A0ee35F29B2
cast storage $B 0 --rpc-url https://rpc.xlayer.tech   # slot 0 = owner
# 0x0000000000000000000000000000000000000000000000000000000000000000
```

The beacon's ownership has been **renounced**. `upgradeTo` is `onlyOwner`, the
owner is `address(0)`, and `address(0)` cannot originate a transaction, so the
implementation address can never change again. Simulated from two plausible
administrators, both revert with `OwnableUnauthorizedAccount`:

```sh
cast call $B "upgradeTo(address)" 0x...01 \
  --from 0xB3D85b42A045c1A88D800CAD0F55d2566a4D3138 --rpc-url https://rpc.xlayer.tech
# execution reverted, data: 0x118cdaa7...b3d85b42a045c1a88d800cad0f55d2566a4d3138
#                           ^ OwnableUnauthorizedAccount(address)
```

**There is no escape hatch in the beacon.** Its runtime is 619 bytes with exactly
five selectors — `upgradeTo`, `implementation`, `renounceOwnership`, `owner`,
`transferOwnership` — and an opcode census of the whole body finds **6 × SLOAD and
3 × SSTORE and nothing else**: no `DELEGATECALL`, no `CALL`, no `CREATE`, no
`CREATE2`, no `SELFDESTRUCT`. It is a plain Ownable beacon that can no longer be
owned.

**Nor is the implementation itself a proxy.** All three standard proxy slots on
`0x977f21…29B2` read zero, and it has no `owner()`:

```sh
I=0x977f217887E085D298Cb3819cDAD5A0ee35F29B2
cast codesize $I --rpc-url https://rpc.xlayer.tech                  # 12562
cast storage  $I 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc ...   # 0x00..0
cast storage  $I 0xa3f0ad74e5423aebfd80d3ef4346578335a9a72aeaee59ff6cb3582b35133d50 ...   # 0x00..0
cast call     $I "owner()(address)" ...                             # execution reverted
```

**When, and by whom.** Bisecting slot 0 of the beacon over all of history:

| Block | Timestamp | `beacon.owner()` |
| --- | --- | --- |
| 70,995,047 | beacon deployed | `0x1f09…0761` — the processor factory |
| 73,915,512 | | `0x1f09…0761` |
| **73,915,513** | **2026-10-22 15:55:49 UTC** | **`0x0000…0000`** |

The transaction is
[`0x1a534cc3b4e46394430823f429df152e7fe741656641523bcade5773599f6fe3`](https://www.oklink.com/x-layer/tx/0x1a534cc3b4e46394430823f429df152e7fe741656641523bcade5773599f6fe3),
sent to `0xB3D85b42A045c1A88D800CAD0F55d2566a4D3138` with selector `0x6a761202`
(`execTransaction` — a Safe multisig), 114,061 gas, status 1. Its seven logs decode
to one deliberate sequence:

1. `Upgraded(0xb41c1e7602eb5734be2430b72178ccb814a5293d)` on the factory — a new
   factory implementation;
2. `OwnershipTransferred(factory → 0x0)` on beacon `0x1059ad62…a51b`;
3. `OwnershipTransferred(factory → 0x0)` on beacon `0xf70d1ed4…991c`;
4. two matching factory events naming each renounced beacon.

So TapeOut upgraded its factory specifically in order to renounce both beacons in
the same transaction. **This was intentional, not an accident.**

There are exactly **two** beacons and they are **byte-identical** code
(codehash `0xc7cc9854e1465f48d6d8d6d220c04efa6509939832930be4b04ee7fe86575362`),
both now ownerless:

| Beacon | Implementation | Governs |
| --- | --- | --- |
| `0xf70d1ed4f62CF3780157B0b421b7E2F45bD0991C` | `0x977f217887E085D298Cb3819cDAD5A0ee35F29B2` | the **circuits** / processor interpreter (ERC-721) |
| `0x1059ad62cabb6a6925bb65aa617300556c60a51b` | `0x265bf10faB9ddEC0eE0A649C6B9DB845f1b9a06b` | the **transistor** token (ERC-1155) |

**Contrast with BNB Smart Chain.** TAP-02's own deployment table records the BSC
circuit beacon as `0xf8D6d8EB894d6971c8976Ad8b4971cbEFE028156` with
`owner() == the factory`, and TAP-02's one remaining *Open question* is "when the
processor factory will be sealed, after which stored netlists and their evaluation
become immutable."

**On X Layer that question is already answered, and not by sealing the factory.**
Renouncing the beacon achieves the same immutability for every circuit, and the
factory remains unsealed. This is an X Layer-specific property that TapeOut's own
specification has not yet caught up with, and it is the strongest single reason to
build this on X Layer rather than BSC.

> **Scope of the claim, stated precisely.** Every processor that exists today is
> frozen forever. The factory is still upgradeable and `isSealed()` is still
> `false`, so a future factory implementation could deploy *new* proxies pointing at
> a *new*, owned beacon. That would not affect any existing circuit, and Stamp pins
> each instrument's beacon and implementation at registration anyway
> ([§5.2](#52-circuitpin)), so a new beacon would simply be a different pin.

### 3.3 All 430 processors, exhaustively

Not a sample. Every processor the factory has ever created, enumerated with
`cpuCount()` / `cpuAt(i)` and its code fetched. At the pinned block 76,251,727 there
were 430 of them:

```
resolved                        430 / 430
code sizes                      {295: 430}
embedded beacon at bytes 36..55 {0xf70d1ed4f62cf3780157b0b421b7e2f45bd0991c: 430}
distinct executable prefixes    1
  keccak256(code[0:242]) = 0xf5c0b3bfe077f68ecc401f4a93a1ad3dcb509597dd58981e2a0c662f0f29dc6c
anomalies                       []
```

**And re-run at `latest` after we created our own, the same result holds over 437** —
identical byte length, the identical renounced beacon, and the identical prefix hash:

```
cpuCount at latest = 437
resolved                        437 / 437
code sizes                      {295: 437}
embedded beacon at bytes 36..55 {0xf70d1ed4f62cf3780157b0b421b7e2f45bd0991c: 437}
distinct executable prefixes    1
  keccak256(code[0:242]) = 0xf5c0b3bf...0f29dc6c   (the same hash)
```

That is not a decoration. It means the **Stamp processor**
([§3.19](#319-the-stamp-processor-bought-created-and-taped-out-on-mainnet)) embeds the
same ownership-renounced beacon as every other processor on the chain, so
[§3.2](#32-the-interpreter-is-immutable--and-this-is-new)'s frozen-interpreter claim
covers our own circuit **by measurement rather than by assumption**.

Reproduce with `tools/census.py`, which takes its bound from `cpuCount()` at the block
being censused rather than from a constant — a census of a fixed 430 stops being a
census of *every* processor the moment someone creates the 431st, and we created the
437th ([§12.4](#124-the-reproduction-script-is-part-of-the-deliverable)).

Two structural facts fall out of this, and both are used by the design:

**The beacon pointer is in code, not storage.** The 295-byte proxy begins:

```
6080 6040 81 90 52 63 5c60da1b 60e0 1b 81 52 6020 81 6004 81
7f 000000000000000000000000 f70d1ed4f62cf3780157b0b421b7e2f45bd0991c
                            ^ bytes 36..55 of the runtime code
```

`PUSH32` sits at byte 23; its immediate occupies bytes 24–55; the beacon address is
its low 20 bytes, at **bytes 36–55**. An opcode census of the proxy finds exactly
`{STATICCALL: 1, DELEGATECALL: 1}` — **no `SSTORE`, no `SLOAD`**. The ERC-1967
beacon slot is also populated for standards compliance, but the runtime never reads
it. So a processor cannot be re-pointed at a different beacon by anyone, under any
circumstances, including by rewriting its storage.

**The CBOR metadata trailer is 53 bytes**, its length is in the last two bytes
(`0x0033` = 51, plus the 2 length bytes), so the executable prefix is bytes
`[0, 242)`. Hashing the prefix rather than the whole code is what makes the
identity check stable across recompiles — see [§3.8](#38-two-proxy-code-variants-and-what-tapeouts-own-hub-got-wrong)
for why that distinction is not academic.

### 3.4 TAP-02 conformance on X Layer, run for the first time

TAP-02 (*Circuit Netlist Format and Evaluation Semantics*, Draft, CC0) is the
normative spec for the netlist format. Its conformance suite was run against **BNB
Smart Chain**, and the TAP says so explicitly:

> "**Base (8453) and X Layer (196).** … This TAP has not compared them with the
> text, and has not read their source. Until that is done, the Test Cases and the
> verified-source statements of this TAP apply to BNB Smart Chain only."

We ran it on X Layer. Using TAP-02's own reference implementation
(`assets/tap-02/reference.py`, MIT, 153 lines, unmodified) against all 37 circuits
of the Cerebr processor `0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF`, resolving
every REF target from chain:

| Check | Result |
| --- | --- |
| netlist decodes and re-encodes to the identical bytes | **37 / 37** |
| `circuitInfo`'s `nState` and `gateCount` match the decoded netlist | **37 / 37** |
| `eval` matches the reference evaluator, bit for bit | **280 / 280** |
| `step` matches the reference evaluator (new state **and** outputs) | **16 / 16** |
| unknown opcodes encountered | **0** |

The full per-circuit table is [Appendix A](#appendix-a--the-37-circuit-conformance-table).
The script is `tools/conform.py`.

**So the element set is exactly three opcodes, confirmed against live data rather
than against a README**, and X Layer's interpreter agrees with the specification
and with BSC's. The format, verbatim from TAP-02 §2:

| Opcode | Name | Record after the opcode byte | Length | Signals produced |
| --- | --- | --- | --- | --- |
| `0x00` | NAND | `a:u24 b:u24` | 7 bytes | 1: `NOT (a AND b)` |
| `0x01` | LATCH | `d:u24` | 4 bytes | 1: the stored state bit |
| `0x02` | REF | `cpu:20 bytes, id:u64, nIns:u8, nOuts:u8, ins:u24 × nIns` | **31 + 3·nIns** bytes | nOuts |

Signal numbering: `0` is constant 0, `1` is constant 1, `2 … 2+nIn−1` are the
inputs, and element outputs follow in record order. **The circuit's outputs are the
last `nOut` signals**, in index order. There is no header, no padding and no
terminator. Multi-byte integers are big-endian; `u24` is 3 bytes.

Bit packing (TAP-02 §5): bit `i` of a vector is bit `i mod 8` of byte
`floor(i / 8)` — **least significant bit first**. Outputs and new state are exactly
`ceil(n / 8)` bytes with the unused high bits of the last byte zero.

### 3.5 The cost model, measured on 37 live circuits

`eth_estimateGas` against every Cerebr circuit, at the pinned block. The 34
circuits with no REF give a clean two-parameter fit:

```
gas = 47,023 + 2,303.3 × gateCount          (34 circuits, max absolute residual 5,116)
```

Each REF adds a large constant **on top of** the gates inside it:

| Circuit | Composition | gateCount | Measured gas | NAND-model | Extra | Extra / REF |
| --- | --- | --- | --- | --- | --- | --- |
| #5 | 3 REF | 6 | 178,944 | 60,842 | 118,102 | **39,367** |
| #12 | 11 REF | 47 | 533,080 | 155,277 | 377,803 | **34,346** |
| #37 | 108 REF | 108 | 3,711,755 | 295,778 | 3,415,977 | **31,629** |
| #16 | 590 NAND | 590 | 1,405,707 | 1,406,970 | −1,263 | — |

So: **~2,303 gas per gate, ~31,600–39,400 gas per REF.** A REF costs 14–17 gates'
worth of gas, which is the number that matters when choosing between inlining a
component and referencing it.

Two independent corroborations, neither of which we produced:

- TAP-02 measured **2,317 gas per gate** on BNB Smart Chain (a 1,204-gate circuit,
  2,789,919 gas). Our X Layer figure is **0.6% away** from it.
- Our own earlier, independent measurement from raw `step` calls on circuit #14
  gave 91,593 gas against a model prediction of 92,257 — **0.7%**.

**What this buys.** Against a 210,000,000 block limit that runs under 3.5% full:

| Circuit size | Gas | % of one X Layer block |
| --- | --- | --- |
| 100 gates | 277,353 | 0.13% |
| 1,000 gates | 2,350,323 | 1.1% |
| 3,328 gates (a 16-bit divider) | 7,710,400 | 3.7% |
| 10,000 gates | 23,080,023 | 11.0% |
| 90,000 gates | 207,344,023 | 98.7% — the practical ceiling |

At the measured base fee of 0.02 gwei, a 10,000-gate settlement costs
`23,080,023 × 2.0 × 10^7 wei ≈ 4.6 × 10^14 wei = 0.000462 OKB` in gas.

**Settlement is not gas-bound on X Layer.** The binding constraint is the number of
REFs, not the number of gates.

### 3.6 Lenient inputs: the length check the chain does not do

TAP-02 §5 states that inputs and state are read **leniently** — a bit beyond the
end of the byte string reads as 0, and extra bits and bytes are ignored. "The
contracts never reject an input or state because of its length or padding."

This is true, and it is a trap. Circuit #16 has `nIn = 18`, so a correct input is 3
bytes. Every one of these returns the same answer:

```sh
P=0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF
cast call $P "eval(uint256,bytes)(bytes)" 16 0x           ...   # 0x1000
cast call $P "eval(uint256,bytes)(bytes)" 16 0x00         ...   # 0x1000
cast call $P "eval(uint256,bytes)(bytes)" 16 0x000000     ...   # 0x1000
cast call $P "eval(uint256,bytes)(bytes)" 16 0x0000000000 ...   # 0x1000
```

A caller that passes a short observation gets a silent answer computed over
zero-filled high bits, and a caller that passes a long one gets its tail ignored.
Neither reverts.

**Stamp must therefore assert the observation width itself.** Invariant
[I-6](#11-invariants): `observation.length == ceil(pin.nIn / 8)`, checked before the
staticcall, every time. The chain will not do it for us.

### 3.7 `eval` reverts on a latched circuit, with a string

```sh
cast call $P "eval(uint256,bytes)(bytes)" 14 0x00 ...
# execution reverted: has latch: use step
cast call $P "circuitInfo(uint256)" 999 ...
# execution reverted: no circuit
```

Circuit #14 has `nState = 2`. `eval` refuses it; `step` is required. So the vault
must branch on the **pinned** `nLatch`, not discover the failure at settlement:
`nLatch == 0 → eval`, `nLatch > 0 → step`. The revert strings are
`"has latch: use step"` and `"no circuit"`, both plain `Error(string)`.

### 3.8 Two proxy code variants, and what TapeOut's own hub got wrong

Across the 430 processors there are **two** distinct full code hashes, differing in
exactly 32 bytes — the IPFS digest inside the CBOR metadata trailer. The executable
prefix is identical in all 430.

| Full codehash | Count | Group |
| --- | --- | --- |
| `0x57aa306fd0be97087da3534e03398f5ff4efd533b5be4e45a405ce86fa6717d5` | **387** | created before the 22 Oct factory upgrade |
| `0x8c799a18cd8e0d5f5f3c0cec4fbc145e2daf79f70c2b131c09d0f380921db545` | **43** | created after it |

387 + 43 = 430, and the boundary is exactly at index 387 — which matches a
third-party published observation of the factory's CPU count going **387 → 388**
across blocks 73,915,245 → 73,947,001, the same window as the upgrade.

Now the consequence. TAP-10 publishes, for X Layer, a "Processor proxy code hash"
of `0x57aa306f…` and specifies that the DeWEB hub checks, on every write:

> "2. the code hash of the processor contract equals `circuitCodehash`, otherwise
> `NotCPU`;"

`circuitCodehash` is an **immutable constructor argument** of the hub
implementation. A recompile of the factory therefore put 43 real, factory-registered
processors permanently outside a constant that could not be changed without
replacing the contract. Live state shows that this is what happened:

```sh
H=0xe61A9C7213a6Aa616C246a2B569e555B417b25ee          # the DeWEB hub proxy
cast call $H "circuitCodehash()(bytes32)" ...          # execution reverted  <- getter is gone
cast call $H "circuitBeacon()(address)"   ...          # 0xf70d1ed4...991c   <- still there
cast storage $H 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc ...
# 0x...f6b86f44bd039bacc8d3670971d556202d579261        <- NOT TAP-10's "Current" 0xdCC57797...
F=0x1f09daefa827f02cbb40967cc91b259763760761
cast call $F "isCPU(address)(bool)" 0x192e074521a6ef0da110e08a9d78561d1b2c7f55 ...   # true
```

So: the hub has been replaced since TAP-10 was written, the `circuitCodehash()`
getter no longer exists on the live implementation, and `factory.isCPU()` returns
`true` for processors in both groups. **VERIFIED:** the two code-hash groups, the
counts, the stale TAP-10 constants, and the missing getter. **INFERENCE, clearly
marked as such:** that the hub was replaced *because* a hard-coded code hash became
wrong. We cannot prove motive from state.

**What Stamp does instead.** No code-hash allowlist anywhere. Admission uses
`factory.isCPU(processor)`, which is authoritative and recompile-proof, and change
detection uses a **per-instrument snapshot taken at registration**
([§5.2](#52-circuitpin)): `EXTCODEHASH(processor)`, `EXTCODEHASH(beacon)`,
`beacon.implementation()`, `EXTCODEHASH(implementation)`, `keccak256(netlist(id))`
and the pinout. A recompile cannot orphan an existing series, and a new processor
needs no governance to be usable.

The prefix hash from [§3.3](#33-all-430-processors-exhaustively) is recorded in this
document as a **fact**, not compiled into a contract as a **dependency**. That
distinction is the whole lesson.

### 3.9 Chainlink Data Streams on X Layer: the verifier is free, the data is not

> **Corrected 2026-11-25.** This section used to be titled *"live, free and
> permissionless"*, and that was wrong by half. Everything below about the **verifier**
> still holds and was re-checked on the date above: it takes no fee, has no allowlist, and
> rejects a forged report by routing. What we never checked was the other half — getting a
> report at all. Chainlink's self-service portal prices a single stream at **$150 per
> month with no free tier**, so "free" described the half we had measured and silently
> generalised to the half we had not. The gate in `Instrument.sol` was always the honest
> part; the heading was not.

```sh
V=0xcE73c8ad08CBDEaCa6078BF0627C8fe0a9a536E7
cast codesize $V ...                               # 7009
cast call $V "typeAndVersion()(string)" ...        # "VerifierProxy 2.0.0"
cast call $V "s_feeManager()(address)" ...         # 0x0000000000000000000000000000000000000000
cast call $V "s_accessController()(address)" ...   # 0x0000000000000000000000000000000000000000
cast call $V "verify(bytes,bytes)(bytes)" 0x00 0x ...
# execution reverted, data: 0xb151802b0000...0000   <- VerifierNotFound(bytes32 configDigest)
```

Three properties, each of which the design depends on:

- **`s_feeManager() == address(0)`** — no fee manager is configured, so report
  verification charges **no LINK and no native fee**. On most chains it does.
- **`s_accessController() == address(0)`** — **no allowlist**. Any address may
  verify a report. Settlement can therefore be permissionless.
- The dispatch table contains `verify(bytes,bytes)` = `0xf7e83aee` and
  `verifyBulk(bytes[],bytes)` = `0xf873a61c`, and a garbage report reverts with
  `VerifierNotFound` carrying a zero config digest — i.e. the proxy decoded the
  envelope, looked up the digest and found none. **The verification path is
  reachable and working.**

Coverage, from OKX's and Chainlink's own announcements (**secondary**, not read from
chain): Data Streams went live on X Layer mainnet in June 2026 with 24/5 equities
including **TSLA, NVDA and AAPL**, plus tokenised treasuries and metals.

**UNVERIFIED, and the one real gap:** we have not pushed a live signed equity report
through `verify` end to end, because fetching one requires Data Streams API
credentials. [§14](#14-open-items-and-known-limits) item 1 names the exact step that
closes this, and it is a prerequisite for mainnet, not for the architecture.

Also live on X Layer, verified, and relevant as fallbacks:

| Contract | Address | `description()` |
| --- | --- | --- |
| Chainlink L2 sequencer uptime feed | `0x45c2b8C204568A03Dc7A2E32B71D67Fe97F908A9` | `"L2 Sequencer Uptime Status Feed"` |
| Chainlink BTC/USD push feed | `0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4` | `"BTC / USD"` |

The sequencer uptime feed matters: on an optimistic L2 a push feed stops updating
while the sequencer is down but keeps answering with a stale price and does not
revert. Aarka hit exactly this and it is why that guard exists there. Stamp's
primary path is pull-based and carries its own timestamp, which sidesteps the
problem rather than guarding against it.

### 3.10 The underlying: tokenised equity on X Layer

```sh
N=0xc845b2894dBddd03858fd2D643B4eF725fE0849d
cast call $N "name()(string)"        ...   # "NVIDIA xStock"
cast call $N "symbol()(string)"      ...   # "NVDAx"
cast call $N "decimals()(uint8)"     ...   # 18
cast call $N "totalSupply()(uint256)"...   # 336889204948861868225887   = 336,889.20 NVDAx
cast call $N "minter()(address)"     ...   # 0x0A934Bc9c64309C9654451f23D8331C2DAD34C2a
cast call $N "owner()(address)"      ...   # 0x49754062E35f7591B93cc4F9915965be89643a65
```

NVDAx is a plain 18-decimal ERC-20 with real supply. USDC on X Layer is
`0x74b7F16337b8972027F6196A17a631aC6dE26d22`, **6 decimals**, supply 774,972.65.

Two findings about it, one of which kills an attractive design:

- It does **not** implement ERC-8056 (`uiMultiplier()` reverts), unlike Robinhood
  Chain's stock tokens. So the corporate-action signalling Aarka relies on is not
  available here. [§9](#9-failure-modes) treats a corporate action as an
  instrument-level risk disclosed to the buyer, not a guard the vault can run.
- **There is effectively no local DEX liquidity.** The Uniswap v4 PoolManager on X
  Layer (`0x360E68faCcca8cA495c1B759Fd9EEe466db9FB32`, 24,009 bytes) holds
  **0.311 NVDAx** against 11,369 USDC across all its pools. A v4 TWAP on NVDAx is
  therefore **not** a usable observation source today, and the oracle-free
  "observe the local market" design was killed by this measurement rather than by
  argument.

X Layer's overall tokenised-stock market capitalisation is reported at roughly
**$259–304 M** as of late October 2026, up from zero at launch on 15 June 2026
(**secondary**, from press coverage; we did not measure it, and
[§14](#14-open-items-and-known-limits) item 5 says what measuring it would take).

### 3.11 TapeOut economics, measured from four live receipts

This is the fact that makes Stamp infrastructure rather than an app, and it is
proven from transactions, not from a specification.

TAP-02 states that `tapeout` "burns the caller's top-level NAND and LATCH count in
transistor tokens (REF'd gates are not burned again)". Four real tape-out receipts
on X Layer, decoding the ERC-1155 `TransferSingle` burns:

| Circuit | Composition | Flat `gateCount` | **Transistors burned** | `TAPEOUT_FEE` paid | tx gas |
| --- | --- | --- | --- | --- | --- |
| #4 | 6 NAND | 6 | **6** | 0.0013 OKB | 223,740 |
| #11 | 37 NAND | 37 | **37** | 0.0013 OKB | 311,563 |
| #5 | 3 REF | 6 | **0** — no burn event at all | 0.0013 OKB | 254,761 |
| #12 | 11 REF | **47** | **0** — no burn event at all | 0.0013 OKB | 423,242 |

**A REF-composed circuit with 47 flat gates burns zero transistors.** Composition
is free. The gate cost is paid once, by whoever first tapes out the component;
every instrument that references it afterwards pays the flat 0.0013 OKB fee and
nothing else.

There is no Solidity analogue of this. Deploying a library does not make dependents
free — each one pays for its own bytecode — and calling a library is a trusted
external call to code that can be replaced.

The other measured fees:

| Fee | Value | Read from |
| --- | --- | --- |
| `TAPEOUT_FEE` on the processor | **1.3 × 10^15 wei = 0.0013 OKB**, still **native** | `cast call $P "TAPEOUT_FEE()(uint256)"`; confirmed as the `value` of all four receipts above and of a tape-out on 16 Nov, after the fee migration |
| Cerebr transistor `mintPrice()` / `protocolFee()` | 1 × 10^13 / 6.6 × 10^14, **in OKB** | Cerebr's CPU predates the migration |
| **Minting transistors on a CPU created today** | **in BEM, not OKB** | established by rehearsal, [§3.15](#315-creating-a-processor-and-what-it-costs-rehearsed-against-the-real-contracts) |
| Factory `protocolFee()` | 1 × 10^6 wei | `cast call $F "protocolFee()(uint256)"` |
| Circuit market `feeBps()` | **100** (1.00%) | `cast call 0xd89f…75DB "feeBps()(uint256)"` |
| Factory `cpuCount()` | **430** | |
| Factory / market `owner()` | `0xB3D85b42A045c1A88D800CAD0F55d2566a4D3138` (a Safe) | |
| Factory / market `isSealed()` | **false** — both | |
| Market `nextListingId()` | 4 | |

So a 3,328-gate divider costs `3,328 × 0.00001 + 0.0013 = 0.0346 OKB` to tape out
once, and every collar that REFs it costs **0.0013 OKB**.

### 3.12 The competitive field on TapeOut, measured

Re-measured on **23 November 2026** by sweeping GitHub for every repository naming
this hackathon or TapeOut on X Layer, and reading each one's README and on-chain
footprint. The earlier version of this section counted **five** projects; there are
about **fifty-five** public ones. That error is retracted in
[§16.33](#1633-the-tapeout-field-is-five-projects-wrong-by-an-order-of-magnitude).

**The directly comparable work:**

| Project | What it does with a circuit | Overlap with Stamp |
| --- | --- | --- |
| **Cerebr** | Neural circuits, an arena, an autonomous agent | None in product. It proved `eval` is callable from inside a transaction, which Stamp depends on. Its circuit 16 is what series #1 settles against. |
| **Stego** | A vault whose circuit **gates an action**; curator-managed registry | The closest in shape. Shares purity, exhaustive enumeration, immutability and paying circuit authors. Differs in the three things in [§15.1](#151-the-essence-in-one-paragraph). |
| **Lathe** | An escrow that runs all 64 cases of a truth table through `eval` and pays the builder only on a clean sweep | Shares the conviction that a circuit should be checked on **every** input rather than sampled. Settles a *commission*, not an instrument. |
| **Gavelock** | Tender scoring frozen as a circuit before bidding opens, re-derivable by anyone | Shares "the rule is a circuit and it is load-bearing". No price, no collateral, no counterparty. |
| **Fusebox** | Circuits as fuses on an agent wallet's payment line; each fuse pays its designer | Shares paying the circuit's author per evaluation. Authorises a payment rather than computing a payoff. |
| **Tape Pool** | A BEM lending pool whose credit policy is a taped-out circuit | Nearest in finance. A loan book with no oracle, rather than a bilateral instrument. |
| **Darwin** | Index baskets where a trade-policy circuit judges every leg | Nearest in markets. The circuit constrains execution; it does not define the payoff. |
| **Voxro** | A paid inbox whose price is a **sequential** circuit: 3 LATCH bits hold the queue, and each unread message steps the quote from 1× to 4× | The strongest product in the field. Uses state where Stamp's circuits are purely combinational, and settles with no oracle by reading its own reply record. No collateral and no payoff — the circuit prices access, it does not divide value |
| **Payproof** | Tax and payout rules (China bonus, Nigeria PAYE) as circuits, proved by **two independent tools** with mutation testing, every result attested on chain including the failures | The deepest verification work in the field, and deeper than Stamp's on *method*: Stamp sweeps 2²⁴ inputs with one algorithm cross-checked against a second evaluator; Payproof runs two separate provers and publishes what did not hold. Its circuits compute money, but from inputs a user types — no market price, no expiry, no two-sided claim |
| **Bylaw** | Plain-English money rules compiled, proved over every input, locked as circuits; a savings circle, a payroll and a rule-gated wallet live on mainnet | Nearest in *posture*: ownerless, exhaustively proved, "nobody can change it, not even us". Three shipped products against Stamp's one. Its circuits authorise a transfer; none of them prices anything |
| **Fusebox** | Circuits as fuses on an agent wallet's payment line; **9 fuses live, 4 of them by rival designers**, each paid per check | Shares Stamp's business model and has executed it further: third-party authors are already earning. Pays 90% of a per-check fee; Stamp pays up to 0.50% of notional. A fuse returns yes or no — it does not compute a quantity that divides a deposit |
| **Cada Caso** | 23 circuits for legal and compliance logic, served entirely from DeWEB | The broadest ecosystem footprint: more circuits than Stamp and a page with no host at all |
| **CircuitWill** | A money will: daily limits, trusted recipients, approvals, a freeze, each a circuit | Nearest in intent to an instrument, and **not deployed to mainnet** — built and tested on a fork only |
| **Forgeout**, **PinCheck**, **Netlist**, **TapeProof** | Compiler, upgrade-diff, REF pre-flight, offline prover | Tooling beneath the instrument layer rather than competition in it. |
| **OpenGate**, **Covenant**, **TapeRNG**, **Latch**, **StockRun** | Staking, tax routing, randomness, DCA vaults, supplier payouts | A circuit decides *whether* money moves. None computes *how much*. |

**Re-measured again on 29 November 2026, and the count moves fast enough to matter:**
the identical query returns **119** repositories, up from 100 three days earlier; 249
if the search includes READMEs, of which **94 were pushed in the last four days and 44
publish a live link**. So the serious denominator is roughly **44 entries for 11
slots**, and it is still rising a week before the deadline. Any sentence in this
document of the form "nobody has done X" is therefore the first thing to re-check
before submitting — one of them was already made false by a rival shipping, and the
correction is in [§16.38](#1638-no-lender-on-x-layer-takes-tokenised-equity-wrong-within-six-days-because-a-rival-shipped).

**What the sweep establishes, and it is the claim that matters:** across those **119**
public projects — GitHub repositories whose description names both X Layer and
TapeOut — **zero are derivatives, structured products or instruments**, and **zero
settle against a payoff written by a stranger and never reviewed**. Every other
project tapes out its own circuit and trusts it.

Two entries now come close enough to name. **Sworn** (`neromtoobad`) launches
tokenised-stock funds whose rebalancing rules are sealed in a TapeOut chip, and pays
the chip's holder through `ownerOf` with a royalty to a forked chip's parent — our
revenue model, with inheritance on top. A fund is still not a derivative: there is no
two-sided claim, no expiry and no price-contingent split, so the circuit chooses an
allocation rather than dividing a payoff between two bearer instruments. **Levra**
(`wngstnr-code`) is margin on tokenised stocks, deployed to X Layer on 22 November,
and is the closest thing on this chain to an alternative a holder would actually
weigh — which is why it is now named in the problem table rather than abstracted into
"lending". Series #1 settling against Cerebr's
circuit 16 — a circuit we did not write, cannot change and have never read — appears
to be unique in the field, and it is the whole point of
[§4.2](#42-the-separation-that-makes-an-open-instrument-set-safe).

**What the sweep also establishes, and it is uncomfortable:** seven or eight projects
ship a transactable application, a demo video, a page served from DeWEB through
TapeKit, and a named revenue model. Stamp ships the application and the revenue
model, and **not the video**. The DeWEB edition is a different case and should not be
counted with it: it is absent by argument rather than by ordering. §2.10 sets out why —
DeWEB proves that bytes match the hash their *publisher* declared, which is not the claim
that matters here, and `termsDigest` gives the claim that does, for free. The publishing
path is kept and tested for the day instruments are traded as assets rather than merely
used. That is recorded here because this document's rule is that measurements are written
down whether or not they flatter the design.

### 3.13 DeWEB is live, free to activate, and almost unused

Every address TAP-10 lists for X Layer was re-read today, and — unlike the DeWEB
hub ([§3.8](#38-two-proxy-code-variants-and-what-tapeouts-own-hub-got-wrong)) —
the site layer's implementations **match the specification exactly**:

| Contract | Address | ERC-1967 implementation | Matches TAP-10 |
| --- | --- | --- | --- |
| `SiteRegistry` (proxy) | `0xd6EFb7adCc9c83dC4924Ad56f6a8E4e969b9ADB6` | `0xa85c4143d1D4A77f54b8e4ecC9E6D1418Afea45f` | **yes** |
| `DomainBinding` (proxy) | `0x68809Fd2fb343aA57D0aeB7f33Defe477c9666f9` | `0x5eBF29b80789e548907C707530C3C7607C4347Df` | **yes** |
| Container opener | `0x536adD8F30f03b69f6fbF29d425A816A0dC50106` | not a proxy, 2,604 bytes | **yes** |
| Container implementation | `0xAC4F791353eE9F06e2C50Ae4C34680D28Ea52a57` | — | **yes** |
| Container payments table | `0x13b8AFa4Fd1b29B09D23A57A75ba8D3078d44858` | — | **yes** |
| ERC-6551 registry | `0x000000006551c19487814612e58FE06813775758` | — | **yes** |

All twelve `SiteRegistry` functions TAP-10 documents are present in the live
implementation at the documented selectors, checked by extracting the dispatch
table: `fileInfo` `0x6c609107`, `read` `0xccaa7afb`, `readRange` `0x15a4cae2`,
`putFile` `0xfab2ed82`, `appendChunk` `0xe2b51347`, `removeFile` `0x0a9c1871`,
`setFallback` `0x4dc21ad0`, `setOperator` `0xc88cb026`, `pathCount` `0xb554782b`,
`pathsRange` `0xb056072c`, `isOpenedContainer` `0x8951bab2`, `fallbackPath`
`0xa76c7713`.

**The costs, measured rather than quoted:**

```sh
OP=0x536adD8F30f03b69f6fbF29d425A816A0dC50106
cast call $OP "FEE()(uint256)" --rpc-url https://rpc.xlayer.tech
# 80000000000000000            = 0.08 OKB, one-time, per container

cast call $OP "open(address,uint256)" <processor> 16 --from <holder> --rpc-url ...
# reverts 0xf04f3db2 0000..0000 011c37937e080000
#                    ^ sent 0   ^ required 0.08 OKB     -- the fee, confirmed by simulation

cast call 0x68809Fd2fb343aA57D0aeB7f33Defe477c9666f9 "monthlyFee()(uint256)" ...
# 0                            = activating an on-chain name is FREE on X Layer
```

So the whole DeWEB cost of publishing an instrument's term sheet is **0.08 OKB
plus gas**, once. TAP-10 requires that a client read `monthlyFee()` at payment
time and never hard-code it, which `tools/termsheet.py` does.

**And it is essentially unused** — though as of 30 November one of the opened containers is
ours, holding the page at `tape://2.2.436.tape`. Cerebr's circuit #5 is one of the few others
that has been opened at all:

```sh
cast call $OP "isOpened(address,uint256)(bool)" <cerebr> 5   ...   # true
cast call $OP "accountOf(address,uint256)(address)" <cerebr> 5 ... # 0x9E1d3eC3B3D0fe84997df0E065a96a7c93c13166
cast call <SiteRegistry> "pathCount(address)(uint256)" 0x9E1d…3166  # 0
cast call <DomainBinding> "isContainerLive(address)(bool)" 0x9E1d…3166  # false
```

Opened, zero files, name not activated. (The account address independently matches
Cerebr's own README, which records "brain wallet of circuit #5 opened → account
`0x9E1d…3166`" — a useful cross-check that `accountOf` is the right derivation.)

Criterion 3 of the judging rubric names DeWEB explicitly
([§15.5](#155-how-this-scores-against-the-published-criteria)).

**This section used to end by concluding that an on-chain term sheet was "the right home for an
instrument's terms", which [§2.10](#210-why-the-term-sheet-is-derived-from-the-chain-not-published-to-it)
then refuted — and both sentences were left standing.** Together with the superseded §16.10 that
made three places in this document arguing two different answers to one question, which is
exactly how a decision gets re-litigated instead of made. The position, stated once:

| Artifact | Where it lives | Why |
| --- | --- | --- |
| **The term sheet** | **Not published.** Rendered from the chain on every read, anchored by `termsDigest` | DeWEB attests the hash a *publisher* declared. For a term sheet that is the wrong guarantee: a dishonest author publishes a flattering page with a perfectly correct hash. Rendering from chain leaves no artifact that could disagree — §2.10 |
| **The site** (`web/`, the real one) | **Published, 30 November** — `tape://2.2.436.tape` | A different artifact with a different purpose. The **whole application**: 55 files, 1,861,820 bytes, built with `DEWEB=1 next build` so that the copy on chain is the site people actually use rather than a reduced stand-in. The README already promised *"if this site disappears, nothing stops"*; there is now a copy on X Layer that makes it checkable, and `deweb.json` plus six checks in `./verify.sh` keep the two from drifting apart |

§2.10 governs the first row and says nothing about the second. The distinction is the whole
resolution: *DeWEB is a bad integrity anchor and a good host*, and those are not the same job.

The publication is recorded transaction by transaction in
[DEPLOYMENTS.md](./DEPLOYMENTS.md), with the three things that had to be measured before
anything was signed: the stored path must carry **no leading slash** (§7.2 step 3 strips it, and
`tools/termsheet.py` had `"/index.html"`, which would have published a page nobody could open);
the declared SHA-256 covers the **whole reassembled file**, established by reading another
entry's 30-chunk, 697,389-byte bundle back and hashing it; and `appendChunk`'s selector
`0xe2b51347` matches `appendChunk(address,string,uint256,bytes)` and none of the three shapes
worth guessing. Six checks in `./verify.sh` now re-read the published file, one of them hashing
the copy in this repository against the hash the chain declares.

---

---
### 3.14 A Chainlink round that does not exist answers with zeros

Pinned at block 76,307,305, against the live BTC/USD feed
`0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4` (`description()` = `"BTC / USD"`,
8 decimals, `version()` 6):

| Round id | Answer | USD | `updatedAt` |
| --- | --- | --- | --- |
| `18446744073709567755` (phase 1, round 16139) | `6376277000000` | 63,762.77 | 1,795,071,693 |
| `18446744073709567754` | `6342075200000` | 63,420.75 | 1,795,061,067 |
| **`18446744073709567760`** (does not exist) | **`0`** | — | **`0`** |

That last row is the trap, and it is the same shape as the empty-returndata trap
in [§3.3](#33-all-430-processors-exhaustively):

```sh
cast call 0x4D6f…05c4 "getRoundData(uint80)" 18446744073709567760 --rpc-url …
# answer 0, startedAt 0, updatedAt 0.  Status: SUCCESS.  It does not revert.
```

So a caller that checks only for a revert reads a **price of zero** from a round
that was never published. `Observation` refuses it on `updatedAt == 0`, and
`test_read_refusesANonexistentRound` asserts both halves: that the feed really
does answer, and that we really do refuse it.

**There are two behaviours here, not one, and the difference matters.** A round
**past the latest within an existing phase** succeeds as above — and the
`roundId` and `answeredInRound` words come back **echoed from the request**, not
zeroed, so the return is a well-formed answer carrying a zero price rather than
"160 bytes of zero". A round in a **phase that does not exist** *reverts*, which
`Observation` reports as `CallFailed`. Both are refused, by different checks, and
`tools/round_zero_check.py` asserts both still behave that way on every
`./verify.sh` run. An earlier version of this section described the first case as
all-zero returndata, which was wrong in detail though not in substance — see
[§16.20](#1620-a-nonexistent-chainlink-round-returns-160-bytes-of-zero-wrong-in-detail).

A practical note that cost a bug in `verify.sh` itself: the round id is
**phase-encoded**, `(phase << 64) | aggregatorRoundId`. The live id above is phase
1, round 16,139. It does not fit a signed 64-bit integer, so shell arithmetic
truncates it silently and a probe built that way asks for a nonsense round and
sees a revert. Stamp never does arithmetic on a round id — the settler names one
and `Observation` passes it straight through — so this is a hazard for tooling,
not for the vault.

Note also that the gap between consecutive rounds here was **10,626 seconds**
(about 3 hours). A design that assumed a round exists near any given instant would
be wrong on this feed, which is why the window is a declared, two-sided tolerance
rather than a freshness assumption.

### 3.15 Creating a processor, and what it costs, rehearsed against the real contracts

Step 6 spends money and signs transactions, so the whole sequence was run first against a fork
of X Layer with the real factory, the real transistor token and the real interpreter.
`test/fork/MainnetSequence.t.sol` is that rehearsal, and it corrected three things a reading of
the receipts had got wrong.

**`createCPU(string name, string symbol, string story, uint256 cap, uint256 mintPrice)`**,
selector `0x47f9b5fd`. It costs **0.1 BEM** and `value = 0`.

| What a reading of the receipts suggested | What the rehearsal established |
| --- | --- |
| `createCPU` returns the processor | It returns the **transistor token**. The processor is `factory.cpuAt(cpuCount - 1)`. Taking the return value for the processor is silent and wrong. |
| Minting transistors costs OKB — Cerebr paid 7.6 × 10^14 native for 10 | Minting is **priced in BEM** on any CPU created after the November migration. Paying native reverts with no reason; paying nothing reverts with `ERC20InsufficientAllowance(transistorContract, 0, n × mintPrice)`, which is what named the token. |
| `mintPrice` is TapeOut's to set | `mintPrice` is a **parameter of `createCPU`**, so on our own processor we choose it. Setting it to **0** makes a mint cost only `protocolFee()`, which is **0.01 BEM per transaction** regardless of quantity. |

So the whole of step 6, measured:

| | Cost |
| --- | --- |
| Create the Stamp processor | **0.10 BEM** |
| Mint 112 transistors (`mintPrice = 0`) | **0.01 BEM** |
| Tape out the collar | **0.0013 OKB** |
| Gas, all three | ~1.9M ≈ 0.00004 OKB |

**And the part no off-chain tool could establish.** The rehearsal tapes out the netlist that
`tools/compile_instruments.py` produced and then evaluates it **on X Layer's own interpreter**, at
every probe the exhaustive verification recorded:

```
circuitInfo -> nIn 24, nOut 24, nState 0, gateCount 112   (the chain counts what the compiler emitted)
eval(19,000) = 19,000      below the strike, min is x
eval(25,000) = 22,000      above it, min is K
measured eval gas 275,284  against the cost model's 304,959
```

Step 5 proved the netlist correct against TAP-02's reference implementation and well-formed by
simulating `tapeout`. Neither of those is the deployed evaluator. This is, and it agrees.

### 3.16 The full trade, rehearsed on real WBTC and the real feed

`test/fork/FullTrade.t.sol` runs the whole product against X Layer mainnet state with nothing
mocked but balances. The collateral is **WBTC** (`0xEA03…08e1`, 8 decimals), the observation is
the **live Chainlink BTC/USD feed**, and the payoff is the collar `tools/compile_instruments.py`
compiled, verified on all 16,777,216 inputs, and taped out onto a real TapeOut processor.

The instrument is economically coherent, which matters for the demo: a WBTC holder keeps the
floor below **$50,000** and sells everything above it.

```
BTC price            6,376,277 cents   ($63,762.77, from the live feed)
w                    0.784156648150637119   = min(S,K)/S
floor paid              78,219,625 sats
upside paid             21,530,374 sats
dust left in vault               1 sat
floor value          4,987,499 cents   against a 5,000,000-cent strike
```

Four cases pass: the full trade; the floor being worth `min(S,K)` in dollars; the fallback
returning the floor when nothing can be observed; and a broken pin refusing settlement while
`redeem` returns principal in full.

**The 8-decimal collateral matters.** Every earlier test used an 18-decimal token. WBTC exercises
`claimScale`, the ask arithmetic and the claim rounding at a different scale, and it is where the
dust in [§8.3](#83-rounding-has-exactly-one-safe-direction) became visible as a concrete
satoshi rather than a theoretical wei.

### 3.17 What sequential support costs, measured not estimated

`SeriesDeployer` carries `type(StampSeries).creationCode` inside its own runtime —
that is the whole reason it exists
([§16.17](#1617-a-passing-test-suite-said-nothing-about-whether-the-code-could-be-deployed)) —
so **every byte added to `StampSeries` is a byte added to `SeriesDeployer`**, which
sits against EIP-170's 24,576. `./verify.sh` prints the margin on every run so it
can never be a word.

The experiment: add to `StampSeries` the minimum a sequential series needs — one
`bytes` state variable and one write to it at settlement — and build.

```
            StampSeries initcode      20,858
            SeriesDeployer runtime    25,055      limit 24,576
            -> OVER BY 479 BYTES
```

**The first line of sequential support already overshoots by 479 bytes**, before
any state threading, any `step` loop, or any sequential read path.

**And then this measurement turned out to be answering the wrong question.** It
established what a latch would *cost*, and never asked what a latch was *for*. The
answer is memory across an unbounded sequence of inputs — and a latched barrier
therefore has to be stepped as the price moves, which means something has to be
watching the price, which means a **keeper**. [§4.5](#45-why-there-is-no-keeper) is
the design's central promise that no bot need be alive. So the four path-dependent
instruments were never 479 bytes away from working; they were architecturally
incompatible in that form, and the tractable-looking size problem was standing in
front of it.

They do not need that form.
[§6.6](#66-a-barrier-needs-no-latch-it-needs-a-declared-schedule) builds a barrier
with **`nLatch = 0`**, settling on a real four-point BTC path, because an
instrument's observation dates are **terms** and a finite set of named moments makes
every one of those payoffs combinational. The cost was one field, not an
architectural rewrite.

So this section stands as a true measurement of a thing not worth buying, and
[§16.24](#1624-the-barrier-needs-nlatch--1-wrong-and-it-was-hiding-a-worse-problem)
records why. `SequentialNotYetSupported` remains, and now means what it should: a
**design boundary** around genuinely unbounded history — "the lowest price in any
block over a year" cannot be a declared schedule of any practical length, needs a
keeper, and this protocol will not have one.

The 252-byte margin that prompted the experiment is now **399 bytes**, because the
drift comparison that per-source instants required is cheaper code than the two
distance calls it replaced.

---
### 3.18 What X Layer will actually sell you, measured on 20 November

The mainnet session was planned around a cost estimate and ran into a liquidity
problem instead. Three measurements, all taken before anything was broadcast, and
all of which changed the plan:

| Asset | Liquidity on X Layer | Consequence |
| --- | --- | --- |
| **BEM** (buys a processor) | ~~zero transfers in 22,000 blocks~~ — **wrong, and the scan that said so was broken.** A Uniswap **v3** pool holds **2,734 BEM / 227 WOKB** and took 130 swaps in 3,000 blocks | a processor costs **0.0125 OKB** and was bought ([§3.19](#319-the-stamp-processor-bought-created-and-taped-out-on-mainnet)) |
| **WBTC** (the collateral the collar wants) | **0.002 WBTC** across every v4 pool — about **$126** | a real position would move the market |
| USDC | 11,367 in the v4 PoolManager | fine |
| OKB (native) | 549 in the v4 PoolManager | fine |

**BEM — this row was wrong, and [§16.30](#1630-bem-cannot-be-bought-on-x-layer-wrong-and-both-measurements-that-said-so-were-the-same-broken-measurement)
records why.** Creating a processor costs **0.10 BEM**, and BEM *is* traded on X
Layer: a Uniswap **v3** pool at `0x2ccf8aa1…9f7a` (BEM/WOKB, 1% fee) holds
**2,734 BEM against 227 WOKB** and took **130 swaps in 3,000 blocks**. One BEM costs
**0.1218 OKB** at the pool's mid price and **0.1251 OKB** executed through its 1%
fee, so the 0.10 BEM `createCPU` charge costs **0.0125 OKB**. We bought 0.1375 BEM
for 0.0172 OKB, with no measurable slippage — 8.1278 BEM per OKB at our size against
8.1275 at twice it. The earlier claim came from a transfer scan that silently returned zero
because the RPC caps `eth_getLogs` at 100 blocks and the error was being discarded.
BEM does also trade on **BNB Chain** — $9.52 against ~$190,000 of PancakeSwap
liquidity — but no bridge is needed.

**And Cerebr's transistors cannot substitute.** The obvious way to skip the 0.10 BEM
is to tape out onto a processor that already exists. `tapeout` turns out to be
**open to strangers** — a tape-out from an unrelated address gets as far as the
transistor burn — but minting that processor's transistors reverts with
`"supply cap"`, for anyone, at any price. Its supply is exhausted and the cap is
immutable, so the only way to own transistors is to create a processor with a cap of
one's own.

**WBTC.** The reference collar wants a BTC-like collateral, and X Layer has $126 of
it. This is the same shape as the NVDAx finding in
[§14 item 3](#14-open-items-and-known-limits) — 0.311 tokens across every pool —
and it mostly generalises: **X Layer today is liquid in OKB, in stablecoins, and in
the handful of tokens its own ecosystem trades** — BEM is exactly that exception, and
assuming it was not one is what produced
[§16.30](#1630-bem-cannot-be-bought-on-x-layer-wrong-and-both-measurements-that-said-so-were-the-same-broken-measurement).
What does not hold is the *tokenised equities*: a design that needs NVDAx or WBTC to
be purchasable on this chain does not work here. The one that does is cash settlement: hold a stablecoin, name
any feed, and let the circuit do the rest, which is what
[§6.2](#62-why-a-declared-denominator-rather-than-the-circuit-returning-a-ratio)
already permits and what the live series does.

The measurements are in `test/fork/MainnetCost.t.sol` and
`test/fork/CheapCircuit.t.sol`, and the consequences are recorded against the live
deployment in `DEPLOYMENTS.md` rather than smoothed over.


---
### 3.19 The Stamp processor: bought, created and taped out on mainnet

Build-order step 6, executed on 20 November against the real contracts. It is the
step [§3.18](#318-what-x-layer-will-actually-sell-you-measured-on-20-november) had
declared impossible.

| Step | Cost | Transaction |
| --- | --- | --- |
| Buy 0.1375 BEM for OKB (v3 router `0x4f0c28f5…9bca`, 1% pool) | **0.01720 OKB** | `0xa9435752…a0c47` |
| `createCPU("Stamp", "STMP", …, cap 1,000,000, mintPrice 0)` | **0.10 BEM** | `0x89a7bccd…3e1f` |
| `mint(0, 112)` — one transistor per gate | **0.01 BEM** | `0xf23f530c…d608` |
| `tapeout(netlist, 24, 24)` | **0.0013 OKB** | `0xfdfd9001…a4f5` |
| Gas, all six transactions (the four above plus two `approve`s) | 1,642,932 ≈ **0.000033 OKB** | |
| **Total** | **0.018533 OKB** and 0.11 BEM | |

| What | Address |
| --- | --- |
| **Stamp processor** (CPU #436, `isCPU` true) | `0xCc42b53B967F341534F285010F4ffF67107B958a` |
| **Stamp transistors** (ERC-1155, `mintPrice() == 0`) | `0x168B2f9Bd80444b85783202455EFb54C7D80feD6` |
| **Circuit #1** — the reference collar, `min(x, 22,000)` over 24 bits | `circuitInfo` → nIn 24, nOut 24, **nState 0**, **nGates 112** |

Three things the rehearsal predicted and the chain confirmed. `createCPU` returned
the **transistor token**, not the processor — the processor is `cpuAt(cpuCount - 1)`.
`mintPrice` is ours because it is a parameter of `createCPU`, so 112 transistors cost
only the `protocolFee` of 0.01 BEM for the whole transaction. And the tape-out burned
**every one of the 112**, leaving a balance of zero.

**What only the chain could settle.** The netlist
`tools/compile_instruments.py` emitted was proved correct on all 16,777,216 inputs
against TAP-02's reference implementation. That is not the deployed evaluator. Asked
on X Layer's own frozen interpreter, circuit #1 answers at every probe the exhaustive
verification recorded:

```
eval(0) = 0        eval(21,999) = 21,999   eval(22,001) = 22,000
eval(1) = 1        eval(22,000) = 22,000   eval(44,000) = 22,000
eval(2) = 2        eval(19,000) = 19,000   eval(16,777,215) = 22,000
```

So the payoff a Stamp instrument names is now a circuit **we compiled, exhaustively
verified, and own**, on a processor whose interpreter cannot be swapped
([§3.2](#32-the-interpreter-is-immutable--and-this-is-new)) — and it is reachable by anyone,
because `eval` is a `view` call on a public contract.


---
### 3.20 The second series: a collar on our own circuit

Series 1 settles against **Cerebr's circuit 16** and is left exactly as it is: a
stranger's silicon is the sharper demonstration of
[§4.2](#42-the-separation-that-makes-an-open-instrument-set-safe). Series 2 is the other half, and it is the
half a reader can follow all the way down.

| | |
| --- | --- |
| **Series #2** | `0x865a6a7575fA788e4C591904E694a93F605e1cC6` |
| senior / junior | `0x7237dC2f9485D94e9D1f7F8311A98c9760C74079` / `0x00e9467F477e43b657739CC15b8Fb34A902Ec503` |
| payoff | **circuit #2 on the Stamp processor** — `min(x, 5,000,000)`, i.e. a **$50,000.00 floor** |
| source | BTC/USD, `bits 24`, `expo -2` (cents), `cap 16,777,215` → $167,772.15 |
| denominator | `DenomKind.Source`, index 0 — the observation is its own denominator |

**The chain of custody closes here.** The deployed lens reports the netlist stored on
chain as **byte-identical** to `tools/collar_btc_vectors.json` in this repository, and
names the implementation behind it as `0x977f2178…` — the same frozen interpreter series
1 pins. So the same 784 bytes were compiled by `tools/compile_instruments.py`, proved
correct on **all 16,777,216 inputs** against TAP-02's reference implementation, stored
on chain unchanged, and are evaluated by an interpreter whose beacon has had its
ownership renounced. `interpreterFrozen()` is `true` on our own processor too:
**owning the CPU does not own the beacon**, which [§3.3](#33-all-430-processors-exhaustively)'s
437-processor census shows directly, since ours embeds the same renounced beacon as the
other 436.

**The settlement.**

```
BTC/USD            5,942,528 cents  ($59,425.28)
w                  841392754060224873        = min(5,000,000, 5,942,528) / 5,942,528
floor share                   8,413 bp
observedDrift                   925 s
```

That weight is *identical* to the one the fork rehearsal produced before any money
moved, to the last digit — which is the point of rehearsing. Both legs were then burned
by the people holding them, from different wallets at different times:

```
floor   100,000,000 burned  ->  84,139,275 paid   (maker)
upside  100,000,000 burned  ->  15,860,724 paid   (taker)
                                99,999,999   against a 100,000,000 deposit, one unit of dust
```

The processor, both circuits and the whole second lifecycle came to **0.019958 OKB**,
of which 0.0172 was buying the BEM and 0.000158 was gas.

**And the curve, read from the chain by the deployed lens with no account at all:**

| BTC | weight | floor | upside |
| --- | --- | --- | --- |
| $40,000 | 1.000000 | 100.00% | 0.00% |
| $50,000 | 1.000000 | 100.00% | 0.00% |
| $60,000 | 0.833333 | 83.33% | 16.67% |
| $80,000 | 0.625000 | 62.50% | 37.50% |

Flat at the floor, then exactly `50,000 / price`, with no fault at any point. Series 1's
curve over the same lens comes back **jagged** — 0.125, 0.002, 0.501 — because circuit
16 is a logic circuit and not a payoff. **The lens flatters neither**, which is what
[§5.9](#59-stamplens--the-payoff-curve-is-the-circuit-not-a-model) claims, and having
both series live demonstrates it in both directions instead of asserting it in one.

Setting this up also produced [§16.31](#1631-the-lens-will-expose-a-mis-declared-exponent-wrong-it-cannot-and-that-is-worth-knowing),
which is the more useful finding: a mis-declared exponent settles *plausibly*, and the
lens cannot catch it.


---
### 3.21 The component library on mainnet: 385 gates, paid for once

The economic claim behind a component library is not that composition is tidy. It is
that **the gates are paid for once**. [§6.5](#65-the-component-library--built-measured-and-narrower-than-it-looked)
measured that on a fork; this is it on chain.

| Circuit | Shape | Gates | What it is |
| --- | --- | --- | --- |
| **#3** `cmp24` | 48 in, 1 out | **312** | `a < b` for two 24-bit operands |
| **#4** `mux24` | 49 in, 24 out | **73** | `s ? a : b`, bitwise |
| **#5** `min24` | 48 in, 24 out | **385 reported** | `mux(a < b, a, b)` — **two REF records, 353 bytes, no gates of its own** |

All 385 transistors were minted in **one** transaction for a single **0.01 BEM**
protocol fee — `mintPrice` is a parameter of `createCPU`, so on our own processor it is
zero ([§3.19](#319-the-stamp-processor-bought-created-and-taped-out-on-mainnet)) — and
#3 and #4 burned every one of them. Then:

```
tapeout(composed, 48, 24)   ->  circuit #5
transistors burned                0        (a REF burns nothing)
BEM spent                         0        (no mint was required)
circuitInfo(5).gateCount        385        (resolved through both REFs, not 0)
```

Two things make that the right pair of numbers. **Zero** is what the author of a
composed instrument pays, so a library's cost falls on whoever published the
components and on nobody afterwards. **385** is what a counterparty is shown, so
composition cannot be used to understate how large a payoff function really is — the
chain resolves the references and reports the true size.

And it computes the function:

```
min(0,0)=0   min(50,000, 49,999)=49,999   min(16,777,215, 1)=1
min(7,9)=7   min(5,000,000, 5,000,001)=5,000,000   min(16,777,215, 16,777,215)=16,777,215
```

**The caveat from [§16.22](#1622-a-component-library-is-a-pure-win-wrong-it-is-a-trade-and-for-the-collar-a-bad-one) still stands and is not softened here.**
Composition is free only at full generality. A composed *collar* runs 385 gates and
1.18 M gas against a monolithic 112 and 283 k, because a generic comparator cannot
specialise against a constant strike — which is why series #2 settles against the
**monolithic** collar (circuit #2) and not against circuit #5. The components exist for
the instruments that genuinely need two variable operands, and `min24` is exactly that
instrument.


---
### 3.22 The site: a stranger reads an instrument with no wallet

Build-order step 9b. **<https://xstamp.vercel.app>** — one static HTML file,
`site/index.html`, served from anywhere. It holds no keys, sends no transactions, and
has no backend of ours: every figure on it is an `eth_call` made from the reader's own
browser against a public X Layer node, which is why
[§5.9](#59-stamplens--the-payoff-curve-is-the-circuit-not-a-model)'s "no account needed"
is a property and not a slogan.

It discovers the instruments from `StampFactory.seriesCount()` / `seriesAt(i)` rather
than hard-coding them, reads the terms, the sources, the state and the circuit through
the deployed `StampLens`, and plots the payoff curve by sweeping the lens around the
feed's **live** price — each point being TapeOut's interpreter answering, not a model of
it. Put the two series side by side and the §5.9 claim shows in both directions at once:
series #2's curve is a clean collar, flat at the floor and then `50,000 / price`, while
series #1's is **jagged**, because circuit 16 is a logic circuit and not a payoff.

**Three limits of X Layer's public nodes had to be handled, and all three were measured
rather than assumed.** They are written here because any front end on this chain meets
them:

| Limit | What it does if you miss it |
| --- | --- |
| `eth_getLogs` spans at most **100 blocks** | the error reads as "no events" if stderr is discarded — this is what produced [§16.30](#1630-bem-cannot-be-bought-on-x-layer-wrong-and-both-measurements-that-said-so-were-the-same-broken-measurement) |
| a batch holds at most **10 calls** (11 fails) | `too many RPC calls in batch request`, and the whole batch is lost, not truncated |
| a batch reply omits the `id` field | an id-keyed lookup matches nothing, so **every** value silently reads as missing |

The page therefore chunks at ten, keys by `id` when ids are present and by position when
they are not, and renders a call that did not come back as **nothing** rather than as a
zero. A missing number must not be able to look like a measured one — the same rule
[§16.30](#1630-bem-cannot-be-bought-on-x-layer-wrong-and-both-measurements-that-said-so-were-the-same-broken-measurement)
and [§12.4](#124-the-reproduction-script-is-part-of-the-deliverable) are built on.

One bug there is worth keeping, because it is the sort that reaches production. A
negative `int8` is ABI-encoded **sign-extended across the whole 32-byte word**, so
reading only its low 8 bits turned `expo = -2` into an enormous positive number. It did
not render as a wrong exponent; it blew up `10n ** shift`. Reading a signed value as if
it were narrow is a mistake that usually *does* fail quietly, and the only reason this
one did not is that the number was then used as an exponent.

### 3.23 TapeSend is specified, implemented, and refuses to send

TAP-10 Part III makes a circuit's ERC-6551 container a messaging endpoint: a settlement can be
posted to the inbox of whoever wrote the circuit, on chain, by anyone, with no server between.
That is the natural companion to the author fee — the vault pays the author silently, and this
is how the author finds out.

`tools/tapesend.py` implements it: endpoint IDs ([§12.1](https://github.com/TapeOutProtocol/TAPs/blob/main/TAPs/TAP-10.md)),
the payload header and public payload (§15.1–15.2), the content object (§16), the authorisation
preconditions (§12.2, §13.4) and the hub-acceptance gate (§13.8). It resolves the real recipient:
series #1 settles against Cerebr's circuit 16, whose container is
`0x7175c1495639297589a4FC26AC11Aa4bB6a60036`, held by `0xc742ada2…960c` — a stranger we never
asked.

**And then it refuses, which is the specification working rather than failing.**

```sh
python3 tools/tapesend.py check
# hub            0xe61A9C7213a6Aa616C246a2B569e555B417b25ee
# implementation 0xf6b86f44bd039bacc8d3670971d556202d579261
# TAP-10 Current 0xdcc57797089ebd9f26e686379a4323f353a3f9c6
# [refuse] status `hub-changed` -- TAP-10 section 13.8: a client MUST NOT send
```

TAP-10 §13.8: *"The hub is **accepted** only when the slot holds the implementation listed as
current for that chain under Deployments (`hub-changed` otherwise)"*, and *"If the hub is not
accepted, the client **MUST NOT** send."*

The slot was read back identically from **three independent endpoints** (`rpc.xlayer.tech`,
`xlayerrpc.okx.com`, `xlayer.drpc.org`) on 2026-11-23. Both implementations exist and have code —
the live one is 12,890 bytes, the one TAP-10 lists is 12,700 — so this is an upgrade the
specification has not caught up with, not a dead pointer. `selfAddress()` answers on the live
one, so it is a v3-or-later implementation, as §13.8's downgrade rule requires.

The honest reading from outside is that *an upgrade the TAP has not recorded and an unauthorised
change look identical*, which is exactly why the rule is fail-closed. So the tool stops, prints
the transaction it would have sent, and says why. Recorded as
[§16.34](#1634-tapesends-hub-on-x-layer-is-not-the-implementation-tap-10-lists).

A second precondition is also unmet and is ours rather than the ecosystem's: the **sender's**
container must be opened, which costs **0.08 OKB** once
([§3.13](#313-deweb-is-live-free-to-activate-and-almost-unused)). One payment opens the container
for both this and the DeWEB term sheet, because they are the same container.

## 4. System architecture

```
                      ┌──────────────────────────────────────────────┐
   author             │                 TapeOut                      │
   (anyone)  ──tapeout│  factory ─ cpuAt/isCPU ─> processor (ERC-721) │
                      │                   │  netlist / eval / step   │
                      │                   └──> beacon (OWNERLESS)    │
                      │                          └──> interpreter    │
                      └──────────────────────────────────────────────┘
                                          ▲  STATICCALL, gas-capped
                                          │  (pure: EVM-enforced)
   holder             ┌──────────────────────────────────────────────┐
     │ deposit 1 tok  │                   Stamp                      │
     ├───────────────>│  StampFactory  ──creates──>  StampSeries     │
     │ <── senior tok │   (no owner)                  │  holds the   │
     │ <── junior tok │                               │  collateral  │
     │                │                        ┌──────┴──────┐       │
     │                │                        │ StampClaim  │ × 2   │
     │                └──────────────────────────────────────────────┘
     │                                          │  verify(report)
   settler (anyone)                              ▼
     │ observe(id, reports)        ┌──────────────────────────────┐
     └────────────────────────────>│ Chainlink VerifierProxy 2.0.0│
                                   │  free, no access controller  │
                                   └──────────────────────────────┘
```

### 4.1 Components

| Component | Lines (est.) | Owner | What it is |
| --- | --- | --- | --- |
| `src/Types.sol` | 60 | — | The data an instrument is made of, in their own file so `Instrument` and `Observation` do not import each other. |
| `src/Decode.sol` | 125 | — | Strict, non-reverting decoding of returndata from untrusted contracts. See [§5.8](#58-decode--why-abidecode-is-the-wrong-tool-here). |
| `src/ITapeOut.sol` | 45 | — | The processor and beacon interfaces actually used. Every selector verified on chain. |
| `src/CircuitPin.sol` | 140 | — | The registration snapshot of a circuit's whole trust chain, and the `intact()` predicate. Never reverts. |
| `src/PayoffCircuit.sol` | 170 | — | Gas-capped, strictly-decoded `eval` / `step`, LSB-first bit unpacking, the clamp and the conservation envelope. |
| `src/Observation.sol` | 185 | — | Turns a declared source into bits: the settler names a round or report, this checks it, scales it, clamps it and packs it. Never reverts. |
| `src/Instrument.sol` | 230 | — | The `Instrument` struct, its hash, and the well-formedness check run once at registration. |
| `src/StampSeries.sol` | 400 | **none** | One isolated vault: open, take, cancel, redeem, observe, challenge, settle-fallback, claim. No owner, no pause, no upgrade, no privileged withdrawal. |
| `src/StampTerms.sol` | 90 | — | The canonical terms encoding and its SHA-256 digest, computed on chain with the precompile. What a published term sheet is checked against. |
| `src/StampClaim.sol` | 70 | its series | The two ERC-20 halves. Mint and burn are callable only by the series. |
| `src/SeriesDeployer.sol` | 85 | `creator`, until `bind` | Holds `StampSeries`' creation code and CREATE2s it. Exists only because the factory plus that code exceeded EIP-170 ([§16.17](#1617-a-passing-test-suite-said-nothing-about-whether-the-code-could-be-deployed)); `bind` is one-shot and renounces. |
| `src/StampDeploy.sol` | 30 | — | The three-step deploy order written once, so a script and a test cannot disagree about it. |
| `src/StampFactory.sol` | 150 | **none** | Deterministic `CREATE2` creation of series, and the append-only series registry. No owner. |
| `src/StampLens.sol` | 300 | — | Read-only aggregation for the front end and for a stranger with a node: terms, health with a live solvency check, circuit, raw netlist, offers, `checkQuote`, and two payoff curves — the diagonal and the one-source sweep — both evaluated by TapeOut's own interpreter. |
| `verify.sh` | 230 | — | Re-checks every claim in this document against the chain and the repository; exits non-zero on divergence ([§12.4](#124-the-reproduction-script-is-part-of-the-deliverable)). |
| `Makefile` | 110 | — | `make` runs the build, the suite, the size limits and the exhaustive circuit proofs; `make verify` runs the script above. |
| `script/DeployXLayer.s.sol` | 180 | — | The mainnet deployment in three phases, each returning what the next needs. Refuses any chain but 196. |
| `tools/` | — | — | `census.py`, `conform.py`, `compile_instruments.py`, `termsheet.py`, `verify.sh`. |

Ten files, about 1,630 lines of Solidity. Four of them already exist and pass 63
fork tests against mainnet.

### 4.2 The separation that makes an open instrument set safe

Four boundaries, and the design is the boundaries:

1. **The circuit never touches money.** It receives bits and returns bits, through
   `STATICCALL`. It is not told the collateral, the amounts, the holders or the
   token. It could not move value if its author wanted it to.
2. **The vault never interprets the payoff.** It does not know what a collar is. It
   packs bits, reads one integer, clamps it, divides. Adding an autocallable
   requires no change to the vault.
3. **The observation never enters the circuit unverified.** Verification happens in
   Chainlink's contract, before packing.
4. **Each series is isolated.** One `StampSeries` holds exactly one collateral token
   against exactly one instrument. There is no shared pool, so a broken instrument
   cannot reach a sound one. This is inherited directly from Aarka's
   series-per-(asset, strike, expiry) isolation.

### 4.3 Data flow of one trade

```
1.  author  tapeout(netlist, nIn, nOut)             -> circuit #N on a processor
            opener.open(processor, N)   0.08 OKB     -> container
            SiteRegistry.putFile(container, "/index.html", ..., sha256, page)
            DomainBinding.bind("<N>.2.<cpu>.tape", container, months)   free
2.  author  StampFactory.create(collateral, instrument)   -> series (CREATE2)
            registration runs the rules once, takes the Pin, records termsDigest

3.  maker   collateral.approve(series, 100e18)
            series.open(100e18, askPerLeg = 5e6, quote = USDC)
              -> 100 senior legs to the maker
              -> 100 junior legs escrowed, offered at 5 USDC each
              -> Offered(maker, 100e18, 5e6, USDC)

4.  taker   USDC.approve(series, 200e6)
            series.take(maker, 40e18, maxCost = 200e6)
              -> 200 USDC  maker <- taker      (direct, the series never holds it)
              -> 40 junior legs  taker <- escrow
              -> Taken(maker, taker, 40e18, 200e6)

5.  maker   series.cancel(60e18)        -> the unsold 60 junior legs to the maker
```

### 4.4 Data flow of one settlement

```
1.  settler fetches a Chainlink Data Streams report for the instrument's feedId
    (off chain, any source, no credentials needed to *use* one)

2.  settler calls  series.observe(reports)
      a. require block.timestamp >= observeAt
      b. require pin.intact(processor, beacon, circuitId)         <- 3 staticcalls
      c. for each declared source: Observation.read(source, report)
           - DataStreamsV3: VerifierProxy.verify(report) -> (feedId, ts, price, ...)
             require feedId == declared
           - AggregatorV3:  getRoundData(roundId named by the settler)
             require updatedAt != 0      <- a nonexistent round answers with ZEROS, §3.14
             require answer > 0          <- never cast a negative to unsigned
         then, for either kind:
             require |ts - observeAt| <= window        <- two-sided, §5.7
      d. x_i = clamp(scale(value_i), 0, 2^bits_i - 1)
      e. observation = pack(x_0 .. x_n, LSB-first, in declared order)
      f. require observation.length == ceil(nIn / 8)              <- §3.6
      g. num = nLatch == 0 ? eval(id, obs) : step(id, state, obs)
                 both via STATICCALL with a 30,000,000 gas cap
      h. den = declared constant, or the integer value of a declared observation
         w   = min(num, den) * ONE / den          <- the only arithmetic the vault knows
      i. record (w, observationTimestamp, keccak256(reports), block.timestamp)

3.  anyone may call  series.challenge(betterReports)   for CHALLENGE_WINDOW
      accepted only if |ts' - observeAt| < |ts - observeAt|       <- objective

4.  after the window:  series.claimSenior / claimJunior
      senior pays  amount * w       / ONE
      junior pays  amount * (ONE-w) / ONE
      both floored; the remainder stays in the contract forever

   redeem(amount)  burns one of each and pays exactly `amount`,
                   and is open before settlement, after settlement, and forever
```

### 4.5 Why there is no keeper

Settlement is permissionless and economically self-starting: whoever holds the
leg that is worth more has a direct incentive to settle, and either leg's holder
can do it. If nobody settles at all, `settleFallback()` becomes callable after
`observeAt + FALLBACK_DELAY` and records the instrument's declared `fallbackW`.
If nobody calls that either, `redeem` is still open. There is no path that requires
a bot to be alive.

---

## 5. The contracts

### 5.1 `Instrument` — what the author commits to, once

```solidity
uint256 constant ONE = 1e18;                // the weight scale, internal to the vault
uint256 constant MAX_SOURCES = 4;
uint256 constant MAX_AUTHOR_FEE_BPS = 50;   // 0.50%, in ten-thousandths
uint256 constant BPS = 10_000;
uint256 constant GAS_CAP = 30_000_000;

enum SourceKind { DataStreamsV3, AggregatorV3 }
enum DenomKind  { Constant, Source }

struct Source {
    SourceKind kind;
    bytes32    feedId;        // DataStreamsV3: the stream id.  AggregatorV3: 0
    address    feed;          // AggregatorV3: the proxy.       DataStreamsV3: 0
    uint8      bits;          // how many bits of the circuit's input this source fills
    int8       expo;          // decimal shift applied before truncation to integer
    uint256    cap;           // clamp ceiling; MUST be <= 2**bits - 1
}

struct Instrument {
    address   processor;      // a TapeOut processor; factory.isCPU(processor) MUST be true
    uint256   circuitId;
    Source[]  sources;        // 1 .. MAX_SOURCES, packed LSB-first in this order

    DenomKind denomKind;      // where `den` comes from
    uint64    denomConst;     // Constant: the value of `num` that means "all to senior"
    uint8     denomSource;    // Source:   index into sources[]

    uint64    observeAt;      // the instant the instrument observes
    uint32    window;         // a report's timestamp must land in [observeAt, observeAt+window]
    uint32    fallbackDelay;  // after observeAt + this, settleFallback() opens
    uint256   fallbackW;      // the w used if no valid observation is ever made; <= ONE
    uint16    authorFeeBps;   // <= MAX_AUTHOR_FEE_BPS, taken on mint, paid to ownerOf(circuitId)
}
```

`keccak256(abi.encode(instrument))` is the **instrument hash** and is the series'
`CREATE2` salt together with the collateral address. Two series with the same
instrument and collateral are therefore the same address, and a series' identity is
its terms.

Well-formedness, checked **once**, at registration, and never again:

| # | Rule | Revert |
| --- | --- | --- |
| 1 | `factory.isCPU(processor)` | `NotATapeOutProcessor` |
| 2 | the beacon is **derived** from the processor's own code — byte 23 is `PUSH32` and its immediate's high 12 bytes are zero — and the derived address has code | `NotABeaconProxy` |
| 3 | *(not a rule)* `frozen` is **recorded**, never enforced: `EXTCODEHASH(beacon) == AUDITED_BEACON_CODEHASH` **and** `beacon.owner() == address(0)` | — |
| 4 | `circuitInfo(circuitId)` does not revert, and `netlist(circuitId).length > 0` | `NoCircuit`, `EmptyNetlist` |
| 5 | `sum(sources[i].bits) == nIn` | `ObservationWidthMismatch` |
| 6 | `1 <= nOut <= 64` | `BadOutputWidth` |
| 6a | `denomKind == Constant` → `1 <= denomConst <= 2**nOut - 1`; `denomKind == Source` → `denomSource < sources.length` | `BadDenominator` |
| 7 | for each source: `1 <= bits <= 64`, `-18 <= expo <= 0`, `1 <= cap <= 2**bits - 1`, and the feed fields match the kind (a Data Streams source has a `feedId` and no `feed`; an `AggregatorV3` source has a `feed` with code and no `feedId`) | `BadSource(i)` |
| 7a | `sources.length` in `[1, 4]` | `BadSourceCount` |
| 8 | `observeAt > block.timestamp` | `ObserveAtInThePast` |
| 9 | `window >= 60` and `window <= 1 days`. It is a **half-width**: an observation is acceptable when `\|ts − observeAt\| <= window` ([§5.7](#57-observation--the-settler-names-it-this-library-checks-it)) | `BadWindow` |
| 10 | `fallbackDelay >= window + 1 hours` | `BadFallbackDelay` |
| 11 | `fallbackW <= ONE` | `BadFallback` |
| 11a | `denomKind == Source` → that source's `cap >= 1`, so a zero denominator is only reachable through a genuinely zero observation | `BadDenominator` |
| 12 | `authorFeeBps <= MAX_AUTHOR_FEE_BPS` | `FeeTooHigh` |
| 13 | `nLatch == 0 || nLatch <= 2048` | `StateTooLarge` |
| 14 | For `nLatch == 0`, a **trial** `eval` with an all-zero observation must succeed and return exactly `ceil(nOut/8)` bytes | `CircuitDoesNotEvaluate` |

**Rule 2 is the only assembly in the protocol**, and it exists so that an author
cannot name the wrong beacon:

```solidity
/// @dev The beacon address is a PUSH32 immediate in the proxy's runtime code, not storage,
///      so it cannot be rewritten by anyone, ever. See §3.3. This parses a STRUCTURE, not a
///      code hash: the executable prefix is byte-identical across all 430 processors while
///      the full code hash is not, so a hash would have orphaned 43 of them (§3.8).
function beaconFromCode(address processor) internal view returns (IBeacon) {
    if (processor.code.length < 56) revert NotABeaconProxy(processor);
    bytes memory buf = new bytes(64);
    assembly ("memory-safe") { extcodecopy(processor, add(buf, 32), 23, 33) }
    if (uint8(buf[0]) != 0x7f) revert NotABeaconProxy(processor);   // byte 23 must be PUSH32
    uint256 v;                                                      // bytes 24..55, big-endian
    for (uint256 i = 1; i <= 32; ++i) v = (v << 8) | uint256(uint8(buf[i]));
    if (v >> 160 != 0) revert NotABeaconProxy(processor);            // high 12 bytes must be zero
    address beacon = address(uint160(v));
    if (beacon.code.length == 0) revert NotABeaconProxy(processor);
    return IBeacon(beacon);
}
```

Rules 1 and 2 are sound **together** and neither is an allowlist: `isCPU` establishes
that the processor is a proxy the factory itself created, and therefore that it
follows the factory's template, which is what makes the byte-23 parse correct. Note
that the length check is `>= 56`, not `== 295`: requiring an exact length would be
the [§3.8](#38-two-proxy-code-variants-and-what-tapeouts-own-hub-got-wrong) mistake
in a different costume.

**Rule 3 was a hard requirement in the first draft of this section, and
implementing it showed that it should not be one.** The reasoning that changed it:

- The draft rule accepted a beacon if *either* its code hash matched the audited one
  *or* its owner was zero. Neither arm is sound alone. A beacon with the audited code
  can still have an owner, and `owner() == 0` on an *unknown* beacon proves nothing,
  because an unknown beacon may have any number of other upgrade paths.
- More importantly, the rule was not needed. The Pin detects **any** change to the
  interpreter, so an instrument on a still-owned beacon is already safe: it falls
  back and returns principal. The rule was rejecting instruments that are safe.
- And a hard-coded code hash in an admission path is precisely what broke TapeOut's
  own hub.

So `frozen` is now a **recorded property**, computed as the **conjunction** of both
conditions, surfaced by the lens, and never used to accept or reject anything. An
instrument whose interpreter can never change can say so; one whose interpreter
merely cannot change *undetected* is still perfectly usable. The buyer sees which
they are getting.

Rule 14 exists because a circuit that cannot be evaluated at all should fail at
registration, not at settlement when money is already in.

### 5.2 `CircuitPin`

Already written and tested. The snapshot taken at registration, extended for the
general case:

```solidity
struct Pin {
    address implementation;   // beacon.implementation() at registration
    bytes32 netlistHash;      // keccak256 of the raw on-chain netlist bytes
    bytes32 processorHash;     // EXTCODEHASH(processor)
    bytes32 beaconHash;        // EXTCODEHASH(beacon)
    bytes32 implHash;          // EXTCODEHASH(implementation)
    uint32  nIn;
    uint32  nOut;
    uint32  nLatch;
    uint32  nGates;            // circuitInfo's 4th field: the FLAT gate count, see §16.1
}
```

Five independent hashes, and `intact()` returns false if **any** of them has moved.
The reason for five rather than one is that they fail independently:

| Pin element | Catches |
| --- | --- |
| `implementation` | the beacon being re-pointed (impossible today — [§3.2](#32-the-interpreter-is-immutable--and-this-is-new) — so this is belt and braces) |
| `implHash` | the implementation's code changing at a fixed address |
| `beaconHash` | the beacon itself being replaced at a fixed address |
| `processorHash` | the proxy's code changing |
| `netlistHash` | the stored netlist bytes changing |
| the pinout | a different circuit being served under the same id |

`intact()` **never reverts**. This is deliberate and it is load-bearing: a
settlement path must be able to *branch* on integrity, not be blocked by it. A
reverting check would make a broken pin indistinguishable from a broken node and
would strand the fallback path.

Three properties the implementation must have, all of which exist today and all of
which are enforced by named tests:

- **Strict return-length checking, not `(bool ok, )`.** A `DELEGATECALL` to a
  codeless address **succeeds and returns empty data**. A naive success check reads
  `ok == true` and then settles on garbage. The decoder requires the exact ABI
  length of every return. Test: `test_strictDecoding_catchesAnEmptyReturn`.
- **Bound-checked casts.** `circuitInfo` returns four `uint256`s and the Pin stores
  `uint32`s. A truncating cast would let two different circuits record the same
  Pin, so the values are bound-checked before casting and `PinoutTooLarge` reverts
  otherwise.
- **No storage reads of another contract.** The beacon is recovered from code
  ([§5.1](#51-instrument--what-the-author-commits-to-once)).

### 5.3 `StampSeries` — settlement

One contract per `(collateral, instrumentHash)`. No owner, no pause, no upgrade
path, no privileged withdrawal, and no sweep. The absence of an emergency exit is
deliberate: `redeem` is permanently open, so none is needed. Inherited from Aarka
§5.4.

```solidity
contract StampSeries is ReentrancyGuardTransient {
    IERC20     public immutable collateral;
    StampClaim public immutable senior;
    StampClaim public immutable junior;
    bytes32    public immutable instrumentHash;

    // --- settlement state
    enum Phase { Open, Observed, Final }
    uint256 public w;                 // the recorded weight, <= ONE
    uint64  public observedTs;        // the winning report's observation timestamp
    uint64  public observedAtBlockTs; // when observe() ran, starts the challenge window
    bytes32 public observedProof;     // keccak256 of the accepted report bundle
    bytes   public state;             // the circuit's latched state, for nLatch > 0

    // --- the primary offering (§2.9)
    struct Offer {
        uint256 escrowed;    // junior legs held by the series on this maker's behalf
        uint256 askPerLeg;   // quote units per one whole claim unit
        address quote;       // the asset the taker pays in; never held by the series
    }
    mapping(address => Offer) public offers;

    function open(uint256 amount, uint256 askPerLeg, IERC20 quote) external nonReentrant;
    function take(address maker, uint256 amount, uint256 maxCost) external nonReentrant;
    function cancel(uint256 amount) external nonReentrant;

    function mint(uint256 amount, address to) external nonReentrant;     // both legs, no offer
    function redeem(uint256 amount, address to) external nonReentrant;   // forever open

    function observe(bytes[] calldata reports) external nonReentrant;
    function challenge(bytes[] calldata reports) external nonReentrant;
    function settleFallback() external nonReentrant;

    function claimSenior(uint256 amount, address to) external nonReentrant returns (uint256);
    function claimJunior(uint256 amount, address to) external nonReentrant returns (uint256);

    function payouts() external view returns (uint256 seniorW, uint256 juniorW);
    function pinIntact() external view returns (bool);
}
```

**`mint`** measures the balance before and after and mints the **observed delta**,
not the requested amount:

```solidity
uint256 before   = collateral.balanceOf(address(this));
collateral.safeTransferFrom(msg.sender, address(this), amount);
uint256 received = collateral.balanceOf(address(this)) - before;

uint256 fee = received * authorFeeBps / BPS;          // 0 by default
if (fee != 0) {
    address author = _authorOrZero();                 // staticcall ownerOf, strictly decoded
    if (author == address(0)) fee = 0;
    else collateral.safeTransfer(author, fee);
}
uint256 net = received - fee;
senior.mint(to, net);
junior.mint(to, net);
```

NVDAx is a plain ERC-20 with no transfer fee, so `received == amount` today. The
delta pattern costs one extra `SLOAD` and makes invariant
[I-1](#11-invariants) hold **by construction** rather than by assumption. Inherited
from Aarka §6.5.

**`open`** is `mint` plus an offer. It mints the senior legs to the maker and the
junior legs **to the series itself**, and records the maker's ask:

```solidity
function open(uint256 amount, uint256 askPerLeg, IERC20 quote) external nonReentrant {
    if (askPerLeg == 0 || address(quote) == address(0)) revert BadOffer();
    if (address(quote) == address(collateral)) revert BadOffer();   // see §10.1
    if (phase != Phase.Open) revert NotOpen();

    uint256 net = _pullAndMint(amount, msg.sender, address(this));  // senior -> maker
                                                                    // junior -> escrow
    Offer storage o = offers[msg.sender];
    if (o.escrowed != 0 && (o.askPerLeg != askPerLeg || o.quote != address(quote))) {
        revert OfferTermsDiffer();      // raise the size, or cancel first and repost
    }
    o.escrowed  += net;
    o.askPerLeg  = askPerLeg;
    o.quote      = address(quote);
    emit Offered(msg.sender, net, askPerLeg, address(quote));
}
```

Minting the junior legs to the series does not disturb
[I-1](#11-invariants): both supplies still equal the collateral balance, and
escrowed legs are simply held by the contract rather than by a maker. The series
never burns or redeems its own escrowed legs — there is no code path that could,
because every burn takes `msg.sender`'s balance.

**`take`** is the whole trade, and it is four lines of consequence:

```solidity
function take(address maker, uint256 amount, uint256 maxCost) external nonReentrant {
    Offer storage o = offers[maker];
    if (amount == 0 || amount > o.escrowed) revert NothingToTake();
    uint256 cost = Math.mulDiv(amount, o.askPerLeg, claimScale);   // rounds DOWN, see §8.5
    if (cost > maxCost) revert CostAboveLimit(cost, maxCost);

    o.escrowed -= amount;
    IERC20(o.quote).safeTransferFrom(msg.sender, maker, cost);     // maker <- taker, direct
    junior.transfer(msg.sender, amount);                            // taker <- escrow
    emit Taken(maker, msg.sender, amount, cost);
}
```

Three properties worth stating because each removes a class of problem:

- **The series never custodies the quote asset.** It moves `maker ← taker` in one
  `transferFrom`. So a weird quote token can grief the two parties to that trade
  and nobody else, and the protocol never holds a second asset — Aarka's rule,
  preserved.
- **`maxCost` is the taker's slippage bound.** The maker can raise their ask
  between the taker's simulation and their transaction; `maxCost` makes that
  harmless instead of a front-run.
- **Partial fills are free.** `amount` is any size up to the escrow, so one offer
  serves many takers.

**`cancel`** returns unsold legs to the maker, who then holds a matched pair and
can `redeem` them for the collateral. That is exactly the behaviour of the design
before this section existed, which is why Change 1 is strictly additive: **the
old design is now the branch where nobody took the offer.**

```solidity
function cancel(uint256 amount) external nonReentrant {
    Offer storage o = offers[msg.sender];
    if (amount == 0 || amount > o.escrowed) revert NothingToCancel();
    o.escrowed -= amount;
    junior.transfer(msg.sender, amount);
    emit Cancelled(msg.sender, amount);
}
```

Offers are **not** enumerable on chain. `Offered`, `Taken` and `Cancelled` are
indexed by maker, and `StampLens` reconstructs the book from logs. Storing an
array of makers would be a griefing surface (anyone can create a 1-wei offer) for
no benefit to a contract that never iterates it.

**`observe`** is permissionless and may be called once `block.timestamp >= observeAt`.
It requires `pinIntact()`. It is the only place the circuit is called.

**`challenge`** accepts a replacement only if the new report's observation timestamp
is **strictly closer to `observeAt`** than the recorded one. That is an objective,
arithmetic comparison with no judgement in it — exactly Aarka's `NotAnImprovement`
pattern, carried over. The window is `CHALLENGE_WINDOW = 1 hours`. A successful
challenge restarts it.

**`settleFallback`** opens at `observeAt + fallbackDelay` and records
`w = fallbackW` — but only if the series is still `Open`. It is permissionless. This
is the path taken when the pin is broken, when no report in the window exists, or
when nobody bothered.

**Claims** are permanent once `Final`:

```solidity
paid = Math.mulDiv(amount, isSenior ? w : ONE - w, ONE);   // floored, always down
```

Every claim rounds **down**. The remainder stays in the contract. No path rounds
up, anywhere. There is no sweep function, because a sweep is a privileged
withdrawal and this protocol does not have one.

### 5.4 `StampClaim`

A minimal ERC-20 whose `mint` and `burn` are callable only by its series, with
`decimals()` copied from the collateral so that **one claim unit corresponds to one
collateral unit**. `name()` and `symbol()` are derived from the collateral symbol
and the first eight hex characters of the instrument hash — not from a
human-readable description, because a description would be a claim the protocol
cannot verify.

### 5.5 `StampFactory`

No owner. One function that matters:

```solidity
function create(IERC20 collateral, Instrument calldata ins)
    external returns (StampSeries series);
```

It runs the 14 well-formedness rules, takes the Pin, and `CREATE2`-deploys with
`salt = keccak256(abi.encode(address(collateral), keccak256(abi.encode(ins))))`.
Creation is **permissionless**: there is no asset registry, no instrument registry
and no approval step. Anyone may create a series over any ERC-20 and any
conforming circuit.

This is the point at which Stamp stops being an app. It is also the point that
needs its limits stated plainly, which [§10](#10-threat-model) does.

### 5.6 `StampTerms` — what a published term sheet is checked against

```solidity
library StampTerms {
    /// @notice The canonical, human-checkable encoding of an instrument's terms.
    /// @dev Deterministic, versioned, and produced identically by tools/termsheet.py.
    ///      SHA-256 rather than keccak256 because TapeOut's SiteRegistry stores a
    ///      SHA-256 per file (TAP-10 Appendix A) and TAP-721 hashes netlists the same
    ///      way, so one digest function covers the whole path.
    function digest(Instrument memory ins, address collateral, bytes32 netlistHash)
        internal view returns (bytes32)
    {
        return sha256(canonical(ins, collateral, netlistHash));
    }

    function canonical(Instrument memory ins, address collateral, bytes32 netlistHash)
        internal view returns (bytes memory);
}
```

`canonical` emits a fixed field order with no free text: version tag, collateral,
processor, circuit id, netlist hash, each source in declaration order, the
denominator, the schedule, the fallback weight and the author fee. A term sheet is
**canonical** if `sha256` of its canonical block equals the `termsDigest` the
series recorded at registration.

The series stores `termsDigest` and the derived container address, and exposes
them so the front end and any stranger can verify the DeWEB page:

```solidity
bytes32 public immutable termsDigest;
address public immutable container;   // opener.accountOf(processor, circuitId)
```

`container` is recorded even when it has not been opened, because `accountOf` is
deterministic and valid before deployment (TAP-10 §1). Whether it is opened, has
a term sheet, and whether that term sheet is canonical are all **read**, never
required: an instrument with no published page is usable, it just cannot show one.
Same discipline as `frozen` in
[§5.1](#51-instrument--what-the-author-commits-to-once).

### 5.7 `Observation` — the settler names it, this library checks it

```solidity
library Observation {
    struct Reading { uint256 value; uint64 timestamp; }

    enum Fault { None, BadProof, CallFailed, NoAnswer, NotPositive,
                 OutsideWindow, BadDecimals, KindUnsupported }

    function read(Source memory src, bytes memory proof, uint64 observeAt, uint32 window)
        internal view returns (Reading memory r, Fault fault);

    function pack(Source[] memory srcs, uint256[] memory values, uint32 nIn)
        internal pure returns (bytes memory obs);

    function distance(uint64 a, uint64 b) internal pure returns (uint64);
}
```

**The settler supplies the observation and this library judges it.** For an
`AggregatorV3` source the proof is `abi.encode(uint80 roundId)`; for Data Streams
it will be the signed report. Either way the observation is accepted only if its
*own* timestamp is close enough to `observeAt`, and a challenger can replace it
with one that is strictly closer ([§5.3](#53-stampseries--settlement)). The choice
is therefore arithmetic, and there is nothing for anybody to decide. This is
Aarka's `settle(roundId)` / `challengeSettlement(betterRoundId)` pattern, carried
over.

**The window is two-sided**, and this is a change from an earlier draft of this
document, which required a Data Streams report to be timestamped at or after
`observeAt`. What is being estimated is *the price at `observeAt`*. A reading from
ten seconds before is as good an estimate as one from ten seconds after, and
"closest to `observeAt`" is both the honest objective and the only rule a
challenge can enforce without judgement. A forward-only window would also strand
a push feed outright: Chainlink equity feeds are 24/5 and publish nothing for
whole weekends, so there may be no round after `observeAt` for days.

**Nothing in this library reverts.** Every path returns a `Fault`, so `observe`
can branch on a bad observation and let the instrument's declared fallback take
over, rather than being blocked. `testFuzz_read_neverReverts` fuzzes arbitrary
proof bytes against the live feed to hold that property.

**Scaling can only ever divide.** `expo` is in `[-18, 0]` by registration rule 7,
so `10 ** (decimals + expo)` is a divisor. A positive exponent would make the
scaling a multiplication by an attacker-influenced price, and it is refused at
registration — and refused again here with `BadDecimals`, because a second line of
defence on the one path that handles money is worth eleven bytes.

**The sign is discharged exactly once.** `answer <= 0` returns `NotPositive`
before any cast. `test_read_refusesANonPositiveAnswer` asserts the value is `0`
and, explicitly, *not* a near-`2^256` number — which is what a missing check
produces and is the most common way a Chainlink integration fails
catastrophically.

**`pack` is the only place bit order matters.** LSB-first, sources in declaration
order, output exactly `ceil(nIn / 8)` bytes with the padding bits of the last byte
left zero, per TAP-02 §5. It reads only `bits` bits of each value, so a value
wider than its declared width is truncated rather than bleeding into the next
source's field, and it `require`s that the declared widths sum to `nIn` even
though registration rule 4 already guarantees it.

### 5.8 `Decode` — why `abi.decode` is the wrong tool here

Every processor, beacon and price feed this protocol reads is code somebody else
wrote, and three of them are code a **stranger** chose. `abi.decode` is the wrong
tool for that returndata, for a reason that is easy to miss: it **reverts** rather
than reporting, and several of the paths that read these contracts are documented
as returning a fault precisely so a series can fall back instead of being blocked.

`abi.decode` reverts — or worse, attempts an enormous allocation — on all of the
following, every one of which a hostile callee can produce *while returning
exactly the expected number of bytes*:

| What the callee returns | What `abi.decode` does |
| --- | --- |
| a `bytes` whose head offset does not point at its own length word | reverts |
| a `bytes` whose length word claims more data than arrived | panics `0x41`, memory allocation |
| an `address` whose top 12 bytes are not zero | reverts |
| a `uint8` whose top 248 bits are not zero | reverts |

So `Decode` replaces it everywhere untrusted data is read. Each function returns
`ok == false` instead; nothing in the library reverts, allocates in proportion to
an unvalidated length, or reads outside the buffer it was given.

**All five of those were live bugs in this codebase**, found by writing a mock that
returns raw bytes rather than one that ABI-encodes them, and they are listed in
[§16.12](#1612-five-ways-a-hostile-contract-could-turn-a-detected-failure-into-a-blocked-one-all-fixed).
`vm.mockCall` cannot express a hostile return, because it encodes what you give it
— which is why they survived the first round of tests.

The accepting half of the library is tested against `abi.encode` itself rather than
against a layout written from memory, because a hand-derived offset in
`asTwoBytes` was wrong by exactly one word and only a mainnet test caught it
([§16.13](#1613-the-two-bytes-offset-was-wrong-by-one-word-and-a-unit-test-would-not-have-found-it)).

### 5.9 `StampLens` — the payoff curve is the circuit, not a model

```solidity
function terms(StampSeries)  returns (Terms memory);     // collateral, schedule, digest, container
function health(StampSeries) returns (Health memory);    // phase, pin, supplies, and `solvent`
function circuit(StampSeries) returns (Circuit memory);  // pinout, gate count, netlist hash
function netlist(StampSeries) returns (bytes memory);    // the raw bytes, to decode yourself
function offer(StampSeries, address maker, uint256 amount)
    returns (uint256 escrowed, uint256 askPerLeg, address quote, uint256 cost, bool takeable);
function offerWithQuote(StampSeries, address maker, uint256 amount)
    returns (..., QuoteCheck memory q);                   // the offer, and the asset it is priced in
function checkQuote(address token) returns (QuoteCheck memory);
function payoffCurve(StampSeries, uint256 from, uint256 to, uint256 points)
    returns (uint256[] memory xs, uint256[] memory ws, uint8[] memory faults);
```

`payoffCurve` is the one that matters, and it is the reason the term sheet does not need to be
published anywhere ([§2.10](#210-why-the-term-sheet-is-derived-from-the-chain-not-published-to-it)).
It is **not a model of the circuit**. Each point packs an observation exactly as `observe` would,
hands it to TapeOut's own interpreter, and puts the answer through the same
`min(num, den)·ONE/den` the vault uses. What a reader plots is what will settle.

The lens does not know what a collar is. Asked for 33 points between $10,000 and $90,000 on the
rehearsal series, it returns a curve that is flat at `1.0` below the strike, falls as `K/S`
above it, and is monotonically non-increasing throughout — because that is what the netlist
computes, not because anything here was told to expect it.

`health` computes the solvency bound of [§8.2](#82-the-solvency-proof) live, so **anyone can
check that the vault can pay what it owes** without taking our word or running our tests.

`checkQuote` is deliberately modest about what a `view` can know. It establishes that a quote
address is a **working** ERC-20 — code present, a `decimals()` inside the 77 bound the scaling
path needs, a `symbol()` of the right ABI shape, an answering `totalSupply` and `balanceOf` — and
`offerWithQuote` hands a taker that verdict before they approve anything. It does **not** detect
fee-on-transfer, because detecting that requires moving tokens and no view can; F-16 stays
accepted and [§14 item 9c](#14-open-items-and-known-limits) says so. `wellFormed` means the
token works, not that it is honest.

Two guards worth naming: `points` is capped at 512 and the range must be ordered, so a caller
cannot ask a node for an unbounded loop; and `faults[i]` is non-zero wherever the circuit
refused, so a broken instrument shows up as a gap in the curve rather than a plausible-looking
zero.

---

## 6. The instrument ABI (L0)

This is the deliverable that makes Stamp infrastructure rather than a product, and
it is deliberately one page. Anything that satisfies it is an instrument, and the
vault does not need to know what any of them mean.

### 6.1 The contract, in one rule

> A **Stamp instrument** is a TapeOut circuit computing a pure function
> `f : (state, observation) → (state', num)`. The observation is `nIn` bits packed
> least-significant-bit-first and read as an unsigned little-endian integer; the
> output is `nOut` bits read the same way, as a numerator `num`. The instrument also
> declares a **denominator** `den`, which is either a constant the author fixes or
> the integer value of one of the instrument's own observations. The senior claim
> then receives
>
> ```
> min(num, den) / den
> ```
>
> of the collateral, and the junior claim receives the remainder. State, if any, is
> `nLatch` bits held by the vault and passed in and out. The circuit is never told
> the collateral, the amounts, the holders, the time or the caller, and has no
> opcode with which to ask.

That is the whole ABI: three integers (`nIn`, `nOut`, `nLatch`), one packing rule,
one declared denominator, one division.

The division is the only arithmetic the vault performs, and it is the only thing
standing between an arbitrary netlist and the collateral. Two properties make it
sufficient:

- `min(num, den)` bounds the numerator, so `w = min(num,den)·ONE/den <= ONE` for
  every possible `num`, including `num` larger than `den`, including
  `num = 2^64 − 1`;
- the junior leg is `collateral − senior`, never an independent division, so the
  two legs sum to the collateral exactly at every `w`
  ([§8.2](#82-the-solvency-proof)).

### 6.2 Why a declared denominator, rather than the circuit returning a ratio

Because the denominator of almost every payoff anyone wants is a number the vault
*already has in its hand*.

A collar's floor leg is `min(S, K) / S`. The hard part is dividing by `S` — and `S`
is the observation. So the circuit does not need a divider at all: it computes
`min(S, K)`, which is one comparator and one multiplexer, and names `S` as its
denominator.

| | In-circuit divider (deleted) | Declared denominator (shipped) |
| --- | --- | --- |
| Collar circuit size | ~11,000 gates | **~171 gates** |
| Settlement gas | ~26,400,000 | **~440,000** |
| Transistors to tape out | ~11,000 (0.11 OKB) | **171 (0.0017 OKB)** |
| Payoff precision | quantised to the output width | **exact integer division**, same as Aarka |
| Vault knows what a collar is | no | **no** |

The last row is the one that matters. The vault still performs exactly one
division, over operands it is handed, with no idea what they mean. Adding an
autocallable still requires no change to the vault.

For a payoff whose denominator genuinely is not an observation, `denomKind =
Constant` recovers the general case: the circuit returns a numerator on a scale the
author fixes, and the author pays for whatever bits that scale needs.

### 6.3 Worked: the collar, end to end

Instrument: a floor-and-upside split of NVDAx at strike `K = $220.00`, observing
Chainlink Data Streams `NVDA/USD` at 21:00 UTC on the last Friday of the quarter.

```
Source[0] = { DataStreamsV3, feedId = <NVDA/USD>, bits = 24, expo = -2, cap = 2**24-1 }
            -> x = price in whole cents, 0 .. 167,772.15 dollars

nIn  = 24          the observation is x
nOut = 24          num is min(x, K_cents)
nLatch = 0         combinational, so eval() is used

denomKind   = Source
denomSource = 0    den = x

circuit:    num = min(x, 22000)          cmp24 + mux24, ~171 NAND
```

Settlement at `S = $250.00`, so `x = 25000`:

```
num = min(25000, 22000) = 22000
den = 25000
w   = 22000 * 1e18 / 25000 = 880_000_000_000_000_000        = 0.88
senior (floor)  = collateral * 0.88        -> worth min(S,K) = $220 per share
junior (upside) = collateral - senior      -> 0.12, worth max(0,S-K) = $30 per share
```

Settlement at `S = $190.00`, so `x = 19000`:

```
num = min(19000, 22000) = 19000 = den
w   = 1e18 = ONE
senior = the whole collateral, junior = 0
```

Which is exactly Aarka's `floor = min(S,K)/S`, `upside = max(0,S−K)/S`, reproduced
by a 171-gate netlist and one division — with no oracle address in the protocol,
no governance over the underlying, and no code of ours deciding the split.

### 6.4 The instruments this makes possible, without touching the vault

| Instrument | Circuit | `nLatch` | Denominator | Status |
| --- | --- | --- | --- | --- |
| **Collar / floor + upside** (the reference) | `min(x, K)` | 0 | the observation | **built** — 112 gates, settled on real WBTC ([§3.16](#316-the-full-trade-rehearsed-on-real-wbtc-and-the-real-feed)) |
| **Digital / binary** | one comparator | 0 | constant 1 | **built** — 73 gates, settled at both `w = ONE` and `w = 0` |
| **Two-asset minimum** | `min(a, b)` over two observations | 0 | either observation | **built** — 193 gates, settled with two sources |
| **Barrier knock-out** | `min(path) >= B ? min(x_last, K) : 0` | **0** | the final observation | **built** — 975 gates, settled on a **real four-point BTC path**, and **no latch** ([§6.6](#66-a-barrier-needs-no-latch-it-needs-a-declared-schedule)) |
| Capped participation | `clamp(p·(x−K), 0, C)` | 0 | constant | compiler work only; the vault path is the digital's |
| Spread on two underlyings | subtract two observations | 0 | either observation | compiler work only; the vault path is `minof2`'s |
| Weighted basket | weighted sum | 0 | constant | compiler work only |
| Asian / running average | the mean of a declared path | **0** | constant | compiler work only; the vault path is the barrier's |
| Range accrual | a count over a declared path | **0** | constant | compiler work only; the vault path is the barrier's |
| Autocallable | a state machine over declared check dates | **0** | the observation | compiler work only; unrolls, see [§6.6](#66-a-barrier-needs-no-latch-it-needs-a-declared-schedule) |

Four are built and settled on real data. **Every remaining row is compiler work alone** — a
netlist, and nothing in the vault changes, which is the claim
[§4.2](#42-the-separation-that-makes-an-open-instrument-set-safe) makes and this table is the
evidence for.

The `nLatch` column used to read 1, ~48, ~8 and ~16 for the last four rows, and
every one of those was **0** all along. Why is [§6.6](#66-a-barrier-needs-no-latch-it-needs-a-declared-schedule),
and it is the most useful thing this specification learned.

### 6.6 A barrier needs no latch. It needs a declared schedule.

The earlier version of the table above gave the barrier `nLatch = 1` and the
autocallable a state machine, and treated the four path-dependent instruments as
blocked on sequential support. That was wrong, and wrong in an instructive way.

**The mistake.** "Has the price ever touched B" sounds like a question about
history, so it sounds like it needs a latch to remember the answer. Follow that
reading and you need a circuit that is stepped as the price moves — which means
something must be *watching* the price, which means a **keeper**. And
[§4.5](#45-why-there-is-no-keeper) rejects keepers as a matter of design: "there is
no path that requires a bot to be alive." So the latched barrier was not merely
blocked by EIP-170. It was **incompatible with the design's central promise**, and
the size margin was hiding that behind a smaller problem.

**The correction.** A latch buys exactly one thing: memory across an *unbounded*
sequence of inputs. An instrument does not have an unbounded sequence. It has
**terms**, and terms are immutable — so the moments that count can be *named in the
terms*, and once they are named the set is finite. Over a finite set, every one of
these payoffs is a **pure function of the readings at those moments**:

| | as a stateful process | as a function of a declared path |
| --- | --- | --- |
| barrier | a latch that sets on first touch | `min(x₁…xₙ) >= B` |
| range accrual | a counter stepped per period | how many of `x₁…xₙ` lie in the range |
| Asian | an accumulator and a divisor | the mean of `x₁…xₙ` |
| autocallable | a state machine over check dates | the machine **unrolled** over `n` fixed dates |

A state machine over a known, finite number of steps unrolls into combinational
logic. That is not a trick; it is what "finite" means. So the whole bottom half of
[§6.4](#64-the-instruments-this-makes-possible-without-touching-the-vault) was
never gated on latches.

**What the terms needed.** One field. `Source.offset` is the number of seconds from
`observeAt` at which *that* source is appointed to be read, so four sources on one
feed at −18h, −12h, −6h and 0 are four points on a path, and the path is part of
the instrument's digest like every other term. Changing one instant by a minute is
a different instrument at a different address, which
`test_theScheduleIsPartOfTheTerms` asserts.

**It is built and it settles on real data.** `test/fork/BarrierPath.t.sol` creates
two series that read the **same four real Chainlink rounds** and differ only in the
barrier level:

```
the real path     $62,871 -> $63,210 -> $62,891 -> $62,532   (1.8 hours, 4 rounds)
B = 45,000        survives     w = 0.799590609607880765  = min(S_final, K)/S_final
B = 62,700        knocked out  w = 0                     the floor is worthless
```

975 gates, 68 input bits, one settlement transaction, **nothing monitoring the
price at any point**.

**Two rules make it safe, and neither is decoration.**

*The schedule cannot reach into the past.* Registration refuses any source whose
appointed instant is before the instrument existed. Without it an author could name
moments whose readings they had already seen and pick a barrier they knew was or was
not breached — which turns "neither side can change the terms" into "one side chose
a term after seeing the answer." Registration runs at creation, so `block.timestamp`
there *is* the instrument's birth and one comparison closes it.

*A challenge must reduce the worst-placed reading.* The old rule — closest to
`observeAt` wins — stops meaning anything once a reading is appointed hours before
settlement, because it is hours from `observeAt` and may still be perfectly placed.
`StampSeries` therefore records **`observedDrift`**: the distance from each reading
to the instant *it* was appointed to, **maximised over the path**, and a challenge
must strictly reduce that maximum. The maximum is what matters rather than a sum:
if a challenge could improve one point while worsening another, a settler could walk
the observation sideways indefinitely, resetting the challenge window each time and
freezing every claim. `test_improvingOnePointWhileWorseningAnotherIsRefused` is that
attack, refused. For a single source with a zero offset `observedDrift` is exactly
`|observedTs − observeAt|`, so the old behaviour is unchanged, which
`test_theSingleSourceRuleIsUnchanged` asserts.

Finding that rule was the real work here. Adding per-source instants without it
would have left a vault that accepted barrier instruments and let a settler hold
their settlement hostage — a live bug, introduced while fixing a documentation
error. It is recorded in [§16.24](#1624-the-barrier-needs-nlatch--1-wrong-and-it-was-hiding-a-worse-problem).

**What is honestly lost.** A breach strictly *between* two appointed instants is not
seen. That is real, and it is the price of having no keeper. But it is a property of
the instrument's **own declared terms**, visible to both sides before either
commits, and priced by whoever takes the other side — which is a far better place
for it than in a keeper's uptime. A continuously-monitored barrier is not available
on this chain to anyone without a bot; a barrier whose observation dates are
written into the instrument is available to anyone with a wallet.

**What a latch would still buy.** Only genuinely unbounded history: "the lowest
price in any block over a year" cannot be a declared schedule of any practical
length. That instrument needs a keeper and this protocol will not have one, so
`SequentialNotYetSupported` stays — now as a **design boundary** rather than a size
accident ([§3.17](#317-what-sequential-support-costs-measured-not-estimated)).

---

### 6.5 The component library — built, measured, and narrower than it looked

A REF-composed circuit burns **zero** transistors
([§3.11](#311-tapeout-economics-measured-from-four-live-receipts)). So the intended
shape of the instrument set was a small library of taped-out components that every
instrument references, each paid for once by its author and free afterwards.

**This now exists and is measured**, and the measurement changed the conclusion.
`test/fork/RefComposition.t.sol` tapes out two parameter-free components on a real
processor, composes a third circuit from them with no gates of its own, and reads
the transistor balance before and after.

#### What a component is

The property that makes a component a component is that it takes **no parameters**.
A comparator with a strike baked into it would need one tape-out per strike and the
library would be worthless. So:

| Component | Gates | Bytes | `nIn` → `nOut` | Verified |
| --- | --- | --- | --- | --- |
| `cmp12` — `a < b` | **156** | 1,092 | 24 → 1 | 16,777,216/16,777,216 inputs |
| `cmp24` — `a < b` | **312** | 2,184 | 48 → 1 | width-independent; exhaustive to 12 |
| `mux12` — `s ? a : b` | **37** | 259 | 25 → 12 | 33,554,432/33,554,432 inputs |
| `mux24` — `s ? a : b` | **73** | 511 | 49 → 24 | width-independent; exhaustive to 12 |
| `min24` = `cmp24` + `mux24` | **2 REFs, 0 own gates** | 353 | 48 → 24 | identical to monolithic, on chain |
| `collar_K` = `min24` + wired constants | **1 REF, 0 own gates** | 175 | 24 → 24 | identical to monolithic, on chain |

A constant strike needs no circuit at all. TAP-02 numbers signal 0 as the constant
zero and signal 1 as the constant one, so each bit of `K` is supplied by
*referencing* one of those two signals. `test_aComposedCollarCostsNoGatesAtAnyStrike`
publishes three different strikes and the transistor balance does not move once.

#### The measurement

```
composed min12   transistors burned: 0      circuitInfo gateCount: 193
monolithic min12 transistors burned: 193    circuitInfo gateCount: 193
```

Both numbers matter. The chain **knows** the composed circuit runs 193 gates — it
resolves the REFs and reports the total — and charges for none of them. That is the
economic claim, performed rather than argued.

#### And the part that was wrong

A composed **collar** resolves to **385 gates** where a monolithic one is **112**,
and costs **1,184,682 gas to evaluate against 283,231 — 4.18×**, measured on the
real interpreter.

The reason is specialisation. Comparing against a compile-time constant lets most of
each bit's logic collapse; a component taking two *variable* operands cannot do
that, so a generic `cmp24` is 312 gates where a strike-specialised comparator inside
the 112-gate collar is a fraction of it. Composition therefore trades the author's
**one-time** transistor cost for a **permanent, per-settlement** gas cost.

For the collar that trade is bad, and it is not close. The author saves 112
transistors — **0.00112 OKB, about a tenth of a cent** — and every settlement of
every series on that instrument pays 4.18× the gas forever.

So the honest rule, which this document did not have before the measurement:

> **Composition is free exactly when the component is used at full generality, and
> expensive when a monolithic circuit could have specialised against a constant.**

`minof2` is the free case: both operands really are variable, the composed circuit
resolves to *exactly* the monolithic 193 gates, and the author pays nothing. The
collar is the expensive case. The instruments that genuinely want a component
library are therefore the **multi-observation** ones — spread, basket, min-of-N —
and not the strike-based ones, which are better off monolithic.

That is a narrower claim than [§15.1](#151-the-essence-in-one-paragraph) made, and
the corrections are recorded in
[§16.21](#1621-the-component-gate-counts-in-65-were-estimates-and-they-were-wrong-by-4)
and [§16.22](#1622-a-component-library-is-a-pure-win-wrong-it-is-a-trade-and-for-the-collar-a-bad-one).
What survives is still the differentiator no other TapeOut project occupies: a
circuit here is a **traded good** with a cash flow, because `authorFeeBps` accrues
to whoever owns the circuit NFT and the circuit NFT trades on TapeOut's own market.
The library is real. It is just worth building for two-observation payoffs first.

#### What a REF costs to run

**62,412 gas per REF**, measured — not the ~35,000 this section used to estimate.
Composition's overhead is the resolution, and it is charged per reference, so a
deeply nested library pays for its depth at every settlement. Two levels is
comfortable; the composed collar's three references are what make its 4.18× as
steep as it is.

---

## 7. User flows

### 7.1 The maker — a holder who sells the half they do not want

```
1.  approve(NVDAx, series, 100e18)
2.  series.open(100e18, askPerLeg = 5e6, quote = USDC)
      -> 100 fNVDA-<hash8>   the floor claim, to the maker
      -> 100 uNVDA-<hash8>   the upside claim, escrowed and offered at 5 USDC
3.  someone takes 40:  the maker now holds 200 USDC + 100 floor + 60 upside
4.  series.cancel(60)  -> the 60 unsold upside legs come back
5.  at settlement:     series.claimSenior(100e18, self) -> 100 * w / 1e18 NVDAx
                       and the 60 matched pairs can be redeemed at any time
```

The maker needed no counterparty to *post*, and no venue to *sell*. They set a
price; someone either pays it or does not.

### 7.2 The taker — someone who wants the upside and nothing else

```
1.  read the terms: tape://<circuitId>.2.<cpu>.tape, and check the page is
    canonical against series.termsDigest()           (§2.10, no wallet needed)
2.  brute-force the payoff curve from the netlist bytes   (§7.5)
3.  approve(USDC, series, 200e6)
4.  series.take(maker, 40e18, maxCost = 200e6)
      -> 200 USDC to the maker, 40 upside legs to the taker
5.  at settlement:     series.claimJunior(40e18, self) -> 40 * (ONE-w) / 1e18 NVDAx
```

The taker's whole exposure is one netlist, one observation and one division, and
they can verify all three before spending anything.

### 7.3 The author who publishes an instrument

```
1.  write the payoff in Verilog or by hand; compile to a netlist
      tools/compile_instruments.py --strike 22000 --bits 24   -> netlist.bin, 171 gates
2.  verify it exhaustively against the Python reference over all 2**24 inputs
      tools/compile_instruments.py --verify                   -> 16,777,216 / 16,777,216
3.  mint 171 transistors, tapeout(netlist, nIn=24, nOut=24)   -> circuit #N
      cost: 171 * 0.00001 + 0.0013 = 0.00301 OKB   (native, and frozen -- §3.11)
4.  publish the term sheet                              (§2.10)
      opener.open(processor, N)                          0.08 OKB, once
      tools/termsheet.py publish --series <addr>          gas only
      DomainBinding.bind("<N>.2.<cpu>.tape", container, 12)   free, monthlyFee() == 0
5.  StampFactory.create(NVDAx, instrument)              -> series address
6.  anyone can now post an offer against it. No approval, no listing, no vote.
```

Total cost to publish a brand-new instrument with a verifiable on-chain term
sheet: **about 0.083 OKB**, plus 0.1 BEM once if the author wants their own
processor rather than taping out onto an existing one.

Step 2 is the step that replaces the audit. Because the payoff is a 24-bit
function, **every possible input can be checked**, not sampled — see
[Appendix B](#appendix-b--the-collar-netlist). Step 4 is the step that makes the
terms readable by a person without making them trustable by the author.

### 7.4 The settler

```
1.  fetch a Data Streams report for the instrument's feedId with an
    observationsTimestamp inside [observeAt, observeAt + window]
2.  series.observe([report])
3.  if someone else already observed with a worse-timed report:
      series.challenge([betterReport])
```

Anyone may do this. The holder of the leg that is worth more has the strongest
incentive, and either leg's holder is sufficient.

### 7.5 Anyone — verify, as a stranger, with no wallet

```sh
# the interpreter nobody can change
cast call 0xf70d1ed4f62CF3780157B0b421b7E2F45bD0991C "owner()(address)" \
  --rpc-url https://rpc.xlayer.tech                       # 0x0...0

# the exact bytes this series will settle against
cast call <processor> "netlist(uint256)(bytes)" <circuitId> --rpc-url https://rpc.xlayer.tech

# the payoff curve, computed off-chain from those bytes, for every input
python3 tools/conform.py --curve <processor> <circuitId>

# the series' own view of its integrity
cast call <series> "pinIntact()(bool)" --rpc-url https://rpc.xlayer.tech   # true

# and that the published term sheet is the canonical one, not a flattering one
python3 tools/termsheet.py verify --series <series>
#   on-chain termsDigest   0x5c1b…
#   published sha256Hash   0x5c1b…   [ok] the page is the terms
```

Five commands, no wallet, no gas, no API key. A buyer can reproduce the entire
payoff, and confirm the page describing it, before parting with anything.

---

## 8. The arithmetic

The whole solvency argument is here. It has to be exactly right.

### 8.1 The weight, and why `min` comes first

```solidity
uint256 constant ONE = 1e18;

// num comes from the circuit, up to 2**nOut - 1, nOut <= 64
// den comes from the instrument: a declared constant, or an observation
uint256 w = Math.mulDiv(Math.min(num, den), ONE, den);     // in [0, ONE]
```

Bounds, written out:

- `den >= 1` is enforced at registration (rule 6a) and re-checked at settlement; a
  zero denominator takes the fallback path rather than reverting;
- if `num >= den` then `min = den` and `mulDiv(den, ONE, den) == ONE` **exactly**;
- if `num < den` then `mulDiv(num, ONE, den) < ONE`.

So `w <= ONE` holds for every `num` the circuit can possibly return, including
`2^64 − 1`. `ONE - w` therefore never underflows, and the junior weight needs no
separate bound.

`Math.mulDiv` (OpenZeppelin) computes the 512-bit intermediate, so `min(num,den) ×
1e18` cannot overflow for any `uint64` numerator. This is the primary protection,
not a defence in depth.

### 8.2 The solvency proof

Let `N` be the supply of each claim token at the instant of settlement. Invariant
[I-1](#11-invariants) gives

```
senior.totalSupply() == junior.totalSupply() == collateral.balanceOf(series) == N
```

Every exit path is one of three, and each is bounded:

| Path | Burns | Pays at most |
| --- | --- | --- |
| `claimSenior(a)` | `a` senior | `a · w / ONE` |
| `claimJunior(a)` | `a` junior | `a · (ONE − w) / ONE` |
| `redeem(a)` | `a` senior **and** `a` junior | exactly `a` |

A `redeem` of `a` pays `a`, which equals `a·w/ONE + a·(ONE−w)/ONE` before flooring,
so it is never cheaper for the vault than claiming both legs. Summing over the
whole supply:

```
total paid  <=  (N · w + N · (ONE − w)) / ONE
            =   N · ONE / ONE
            =   N
            =   collateral.balanceOf(series)
```

with **strict** inequality whenever any claim floors. **The vault cannot pay out
more than it holds, at any `w`, in any order, under any mix of claim and redeem.**
The residue is dust that stays in the contract permanently. There is no sweep
function, because a sweep would be a privileged withdrawal path and this protocol
does not have one.

### 8.3 Rounding has exactly one safe direction

Every payout floors. No path anywhere rounds up:

```solidity
paid = Math.mulDiv(amount, weight, ONE);   // floor
```

**Where the remainder applies, and where it cannot.** `PayoffCircuit.split` computes
the junior leg as `collateral − senior`, so the two sum exactly — that is the model,
and it is what the lens and the fuzz tests use. The **claim path cannot do that**:
the senior and junior legs are held by different people and burned in different
amounts at different times, so there is no moment at which a remainder could be
taken. `claimSenior` and `claimJunior` each floor independently.

The consequence is a bounded shortfall rather than an exact sum. For a matched pair
of claims the two payouts total either the amount or **one unit less**, and that
unit stays in the contract forever. Measured on the real WBTC rehearsal: a 0.9975
WBTC position paid out 99,749,999 of 99,750,000 satoshis, leaving **one satoshi**,
worth about $0.0006.

An earlier version of this section said the junior leg "is the arithmetic
remainder… so the two cannot drift apart", which was true of `split` and false of
the claim path. The property that actually holds everywhere is the solvency bound
in [§8.2](#82-the-solvency-proof): the vault never pays out more than it holds, and
the slack only grows. There is no sweep function for the dust, because a sweep
would be a privileged withdrawal path and this protocol does not have one.

### 8.4 The ask, and which way it rounds

```solidity
uint256 claimScale = 10 ** collateralDecimals;        // immutable, 1e18 for NVDAx
uint256 cost = Math.mulDiv(amount, askPerLeg, claimScale);   // floor
```

`askPerLeg` is quote units per **one whole claim unit**, so a 5 USDC ask on an
18-decimal collateral is `askPerLeg = 5e6` and 40 legs cost
`40e18 × 5e6 / 1e18 = 200e6` — exactly 200 USDC.

The rounding direction here is the one place in this protocol where flooring
favours the **taker** rather than the vault, and that is correct rather than an
oversight: the cost is what the taker pays, and a vault that rounds a *payment to
a third party* up would be charging for its own precision.

| Quantity | Rounds | In whose favour | Measured |
| --- | --- | --- | --- |
| `cost` on a fill | down | the taker | `test_splittingAFillSavesOneUnitPerExtraFill` |
| `senior` payout | down | the vault (dust stays) | `test_theJuniorClaimFloorsItIsNotARemainder` |
| `junior` payout | **down** | the vault (dust stays) | the same test |
| `redeem` | exact | exact | one-for-one, no scaling |

**Flooring compounds across fills, and an earlier version of this section said it
did not.** The error on a *single* fill is at most one unit of the quote, but each
fill floors independently, so a taker who splits one fill into `n` pays up to
`n − 1` units less. Measured: ten fills of one satoshi at an ask of 333,333,333
cost **30** against **33** for one fill of ten — a saving of 3. What bounds it is
not the arithmetic but `take` reverting when `cost == 0`, which forces every fill
to be economically real, and the gas of each extra call, which exceeds the saving
by orders of magnitude. The maker can see the ask they posted and the taker cannot
manufacture a free leg, so this is a disclosed rounding, not a leak.

**And the junior payout floors; it is not a remainder.** The table above used to say
"remainder, exact". That is true of `PayoffCircuit.split`, which is the model, and
false of the **claim path**: `claimSenior` and `claimJunior` burn separately, at
different times, in different amounts, so neither can be the other's remainder and
both floor. The consequence is in [§8.3](#83-rounding-has-exactly-one-safe-direction)
and the dust is bounded at one unit per claim — measured at one satoshi for a
matched pair. Recorded in
[§16.27](#1627-the-junior-payout-is-the-remainder-and-fill-rounding-does-not-compound-wrong-twice).

### 8.5 Decimals, written out

```
collateral amount          18 dec (NVDAx) or 6 dec (USDC) — whatever the token says
claim tokens               the collateral's own decimals, so 1 claim = 1 unit
Data Streams price         int192, 18 decimals
AggregatorV3 answer        int256, feed.decimals() decimals
observation integer x      declared: `bits` wide, scaled by `expo`
weight w                   1e18
authorFeeBps               ten-thousandths
```

The observation scaling, with its guard rails:

```solidity
// DataStreamsV3: price has 18 decimals. expo must be in [-18, 0].
uint256 x = uint256(uint192(price)) / (10 ** uint256(int256(18) + src.expo));

// AggregatorV3: d = feed.decimals(). Require int256(d) + src.expo >= 0.
uint256 x = uint256(answer)         / (10 ** uint256(int256(uint256(d)) + src.expo));

if (x > src.cap) x = src.cap;       // clamp, never revert
```

`expo > 0` is rejected at registration, so the scaling is always a division and can
never overflow. A negative or zero price reverts the observation (and therefore
eventually takes the fallback path) rather than being cast to a huge unsigned
number — the single most common way a Chainlink integration goes catastrophically
wrong.

The observation **truncates**, so the circuit sees the price rounded down to the
instrument's declared tick. For the collar that moves `w` by at most one tick in
the senior claim's favour; for a different instrument it could move the other way.
The honest statement is the one that generalises: **the tick is the instrument's
declared precision, both parties can see it before buying, and it is the same tick
for both of them.**

### 8.6 Why 24 bits is enough, and what it costs

A 24-bit observation at a 2-decimal scale covers `$0.00` to `$167,772.15`. Every
xStock, every major index and every commodity fits with four orders of magnitude to
spare. The cost of the choice is a 1-cent tick.

An author who wants more can declare `bits = 32` (`$0.0000` to `$429,496.7295` at
4 decimals) at the price of a slightly larger comparator — about 32 extra gates,
or 74,000 extra gas. The ABI does not care.

---

## 9. Failure modes

| # | What goes wrong | What happens | Who loses |
| --- | --- | --- | --- |
| F-1 | The netlist computes a wrong payoff | It settles at the wrong `w`, bounded by [§2.1](#21-the-one-invariant) | the two claim classes of that series, and only relative to each other |
| F-2 | No valid report exists in the window | `settleFallback()` records `fallbackW` after `observeAt + fallbackDelay` | whichever leg the declared fallback disfavours — disclosed before purchase |
| F-3 | The pin breaks (interpreter, netlist, or any of the five hashes moves) | `observe()` refuses forever; the fallback path takes over | as F-2 |
| F-4 | Chainlink's verifier is paused, or a fee manager is configured and we cannot pay it | `observe()` reverts; fallback takes over | as F-2 |
| F-5 | The sequencer is down across the whole window | no report can be submitted in time; fallback takes over | as F-2 |
| F-6 | A settler front-runs with a legal but badly-timed report | `challenge()` replaces it with a strictly better-timed one for an hour | nobody, if anyone is watching |
| F-7 | Nobody settles and nobody calls the fallback | `redeem(senior + junior)` stays open **forever** | nobody loses principal; a lone holder of one leg must acquire the other |
| F-8 | The collateral token is paused, blacklists the series, or becomes a fee-on-transfer token | mint and claim revert for the affected accounts | holders of that series; the `mint` delta pattern keeps the vault solvent |
| F-9 | A corporate action on the underlying (split, dividend) | the payoff settles against the post-action price with a pre-action strike | the leg the action disfavours. **NVDAx does not implement ERC-8056** ([§3.10](#310-the-underlying-tokenised-equity-on-x-layer)), so this cannot be guarded on chain and is an instrument-level disclosure, not a protocol guarantee |
| F-10 | A circuit consumes more than the gas cap | `readSplit` returns `Fault.CallFailed`; `observe()` treats it as no observation; fallback takes over | as F-2 |
| F-11 | A reorg of the L2 unwinds `observe()` | the observation is simply re-made; the challenge window is measured in block timestamps, so a reorg shortens or lengthens it but cannot finalise a worse report | nobody |
| F-12 | An author chooses an observation source they control | that author chooses the outcome, within the envelope | buyers of that one instrument. The lens surfaces the source; this is a disclosure problem, not a solvable one ([§10.3](#103-what-is-not-claimed)) |

Failure modes of the offer, added by [§2.9](#29-a-counterparty-not-a-market):

| # | What goes wrong | What happens | Who loses |
| --- | --- | --- | --- |
| F-13 | Nobody takes the offer | The maker calls `cancel`, holds a matched pair, and `redeem`s it. The collateral was never at risk | nobody |
| F-14 | The maker raises the ask between a taker's simulation and their transaction | `take` reverts on `maxCost` | nobody |
| F-15 | The quote token is malicious, pausable, or blacklists one party | `take` reverts for that pair. The series never held the quote asset, so no other trade and no other series is affected | the two parties to that trade |
| F-16 | The quote token is a fee-on-transfer token | The maker receives less than `cost`. **Not guarded**: the maker chose the quote asset, and the protocol takes no custody of it. Disclosed, and the lens flags a non-standard quote token |
| F-17 | A maker posts a 1-wei offer to spam the book | The book is reconstructed from events, not stored, so this costs the protocol nothing. A front end filters by size | nobody |
| F-18 | `take` is called with an `amount` that makes `cost` round to zero | reverts `CostAboveLimit`/`ZeroCost`, so an offer cannot be drained by dust fills | nobody |
| F-19 | The maker offers the collateral itself as the quote asset | rejected at `open` — it would let a maker mint, sell to themselves and confuse the balance-delta accounting | nobody |

The shape worth noticing: **every failure mode above either costs nobody anything
or falls back to a path that returns principal.** There is no failure mode in
either table whose remedy is a decision.

---

## 10. Threat model

### 10.1 What an attacker cannot do

| Attack | Why it fails |
| --- | --- |
| Make the circuit write storage, emit, send value, create or self-destruct | We `STATICCALL`. The EVM reverts the frame. Not a declaration — an execution rule. |
| Make the circuit read `block.timestamp`, `msg.sender` or any slot | The element set is `{NAND, LATCH, REF}`. No opcode exists. Verified against live data over 37 circuits and 296 evaluations ([§3.4](#34-tap-02-conformance-on-x-layer-run-for-the-first-time)). |
| Re-enter the vault through the circuit | A static frame cannot make a state-changing call, and every mutating entry point is `nonReentrant`. |
| Have the circuit return `w > ONE` and over-pay the senior leg | `min(num, den)` ([§8.1](#81-the-weight-and-why-min-comes-first)). Fuzzed over the full `uint64` range. |
| Drain a series, or reach another series | The vault only ever moves its own collateral, to burners of its own claim tokens. Series are isolated. |
| Replace the interpreter after someone has bought | The beacon is ownerless and the proxy's beacon pointer is a code immutable ([§3.2](#32-the-interpreter-is-immutable--and-this-is-new), [§3.3](#33-all-430-processors-exhaustively)). Independently, the pin would refuse settlement. |
| Change the stored netlist after someone has bought | `tapeout` has no setter; the netlist pin would catch it regardless. |
| Register a series whose processor is not a TapeOut processor | `factory.isCPU` plus the 295-byte / `PUSH32` shape check plus the beacon-ownerless check (rules 1–3). |
| Pass a short observation and silently get a zero-filled answer | Invariant [I-6](#11-invariants) asserts the exact byte width, because the chain does not ([§3.6](#36-lenient-inputs-the-length-check-the-chain-does-not-do)). |
| Settle with a stale or future-dated report | The report's own `observationsTimestamp` must land inside `[observeAt, observeAt + window]`, and `window <= 1 day`. |
| Settle with a forged report | The signature is checked by Chainlink's `VerifierProxy`, not by us. |
| Grief a series into the fallback | Requires preventing *every* settler for `fallbackDelay`, which requires the sequencer or Chainlink to be down, not an action any participant can take. |
| Mint claims without depositing | `mint` mints the measured balance delta, nothing else. |
| Pause, upgrade, or withdraw as an admin | There is no owner on any contract in this protocol. |
| Take an offer without paying | `take` moves the quote asset and the legs in one call; a failed `transferFrom` reverts the whole thing. |
| Have the series keep a taker's payment | The series is never the recipient. `safeTransferFrom(taker, maker, cost)` — the protocol is not in the path. |
| Redeem legs that are sitting in escrow | Every burn debits `msg.sender`, and the series never calls `redeem`. |
| Mint junior legs without collateral by re-posting an offer | `open` mints from the measured balance delta exactly as `mint` does; the offer is bookkeeping on top of it. |
| Grief a maker by taking 1 wei at a time | Each `take` costs the taker gas and pays the maker; there is nothing to exhaust. `cost == 0` reverts. |
| Publish a flattering term sheet | The page's SHA-256 is compared with `termsDigest`, computed on chain from the pinned terms ([§2.10](#210-why-the-term-sheet-is-derived-from-the-chain-not-published-to-it)). A non-canonical page is detected, not displayed. |
| Squat an instrument's DeWEB name | TAP-10 §6.3: a name only activates for the container **derived** from it, so a payment made with someone else's container is ignored by every client. |

### 10.2 What is deliberately trusted

Stated plainly, because a specification that hides this is not one.

1. **TapeOut's interpreter is unaudited.** 12,562 bytes at
   `0x977f217887E085D298Cb3819cDAD5A0ee35F29B2`. It is now immutable, which makes it
   *auditable once and forever* rather than a moving target — but nobody has
   published that audit, including us. What we have done is verify its **behaviour**
   against TAP-02's independent reference implementation on every circuit on the
   Cerebr processor: 37/37 netlists, 280/280 `eval`s, 16/16 `step`s, exact
   ([§3.4](#34-tap-02-conformance-on-x-layer-run-for-the-first-time)). That is
   behavioural equivalence on live data, not a bytecode audit.
2. **Chainlink's Data Streams signers.** The report is only as good as the DON that
   signed it. We verify through Chainlink's own proxy and check the feed id and the
   timestamp; we do not second-guess the price.
3. **The instrument's declared observation source**, which is the buyer's choice,
   not the protocol's ([§2.4](#24-the-oracle-is-a-property-of-the-instrument-not-of-the-protocol)).
4. **`factory.isCPU`.** The TapeOut factory is upgradeable and `isSealed()` is
   `false`, so its owner could in principle register a non-TapeOut address as a
   processor. Note what that would and would not achieve: it would let someone
   register an instrument backed by arbitrary code, and that code would still be
   reached by `STATICCALL` and still be bounded by the conservation envelope. **The
   blast radius is unchanged.** `isCPU` makes the claim "this instrument is a
   netlist" true; it is not what makes the protocol safe.
5. **X Layer's sequencer**, for liveness and for the finality of recent blocks.
6. **The collateral token.** A series over a malicious ERC-20 is a malicious series.
   Permissionless creation means this is possible; the lens surfaces the token and
   `StampFactory` emits it.
7. **The quote token a maker names**, for that maker's own trades only. The series
   takes no custody of it (F-15, F-16).
8. **TapeOut's `SiteRegistry` and `DomainBinding` owners**, for the *display* of a
   term sheet only. Both are upgradeable proxies whose implementations currently
   match TAP-10 exactly ([§3.13](#313-deweb-is-live-free-to-activate-and-almost-unused)).
   Nothing in settlement reads them: a term sheet is a rendering of the terms, and
   the terms are the `Instrument` struct. If DeWEB disappeared, every series would
   settle identically.

### 10.3 What is not claimed

- Not that an instrument is a good trade, or priced correctly. There is no pricing
  in this protocol at all.
- Not that a netlist payoff is *correct* — only that it is incapable of
  misbehaving, and exhaustively checkable
  ([§2.6](#26-what-is-explicitly-not-claimed)).
- Not that permissionless series creation is free of abuse. Anyone can publish a
  bad instrument, exactly as anyone can deploy a bad ERC-20. The containment claim
  is that a bad instrument cannot hurt anyone who did not choose it.
- Not that this is regulated, or that it is exempt.

---

## 11. Invariants

Each one has a named test in [§12](#12-test-plan). If an invariant here has no
test, the test is missing, not the invariant.

| # | Invariant | Enforced by |
| --- | --- | --- |
| **I-1** | `senior.totalSupply() == junior.totalSupply() == collateral.balanceOf(series)` **until the first claim** | `mint` mints the measured delta; `redeem` burns both legs equally. The qualifier is load-bearing: after a senior claim at `w = 0.88` the senior supply falls by `x` while the balance falls by only `0.88x`, so the junior supply legitimately exceeds the balance. The statement true in every state is I-18, not this one. |
| **I-19** | A deposit never fails because of the author | [§16.25](#1625-the-author-fee-could-brick-every-deposit-on-a-series-a-live-dos-found-by-audit); `_tryPay` reports instead of reverting |
| **I-20** | A path of *n* points is *n* distinct readings | registration rule 4c; [§16.26](#1626-a-declared-path-could-be-answered-with-one-reading-found-by-audit-fixed-structurally) |
| **I-2** | `senior + junior` paid for the same `amount` is never more than `amount`, and never less than `amount − 1` | [§8.2](#82-the-solvency-proof); both legs floor independently, because they are burned separately ([§8.3](#83-rounding-has-exactly-one-safe-direction)) |
| **I-3** | `w <= ONE` always | `min(num, den)` before the division |
| **I-4** | `redeem` is callable in every phase, forever | no phase check in `redeem`, no pause, no owner |
| **I-5** | `observe` is reachable only while `pinIntact()` is true | explicit check; `intact()` never reverts |
| **I-6** | the observation passed to the circuit is exactly `ceil(nIn/8)` bytes | explicit length assert ([§3.6](#36-lenient-inputs-the-length-check-the-chain-does-not-do)) |
| **I-7** | the circuit is reached only by `STATICCALL`, and only with a gas cap | `PayoffCircuit` has no non-static call path |
| **I-8** | exactly one of `{settled by observation, settled by fallback}` can ever be recorded | `Phase` monotonic: `Open → Observed → Final`, and `settleFallback` requires `Open` |
| **I-9** | a challenge can only move the recorded report strictly closer to `observeAt` | arithmetic comparison, no tolerance, no judgement |
| **I-10** | no function on any Stamp contract is restricted to a privileged address | there is no owner; asserted by a test that enumerates the ABI |
| **I-11** | the collateral can leave a series only to an address that burned claims in the same call | single transfer site in `_payout` |
| **I-12** | an instrument's terms can never change after `create` | all fields are `immutable` or stored once; no setters exist |
| **I-13** | `senior.totalSupply() == junior.totalSupply()` holds with legs in escrow | `open` mints both legs in equal amount; escrow changes the holder, never the supply |
| **I-14** | `sum(offers[m].escrowed) <= junior.balanceOf(series)` | escrow is only ever debited in the same call that transfers the legs out |
| **I-15** | the series never holds a quote asset at the end of any call | `take` is a single `safeTransferFrom(taker, maker, cost)`; there is no code path that receives the quote |
| **I-16** | `termsDigest` is a pure function of the pinned terms | computed at `create` from `Instrument`, the collateral and the netlist hash; stored `immutable` |
| **I-17** | no position can be created or traded at or after `observeAt` | the `whileTrading` modifier on `mint`, `open` and `take` ([§16.15](#1615-a-resting-offer-was-a-free-option-from-the-observation-instant)) |
| **I-18** | the vault's whole remaining obligation `a·w/ONE + b·(ONE−w)/ONE` never exceeds its balance, in **every** state | [§8.2](#82-the-solvency-proof); enforced as a stateful invariant over 16,384 random call sequences in both phases |

---

## 12. Test plan

### 12.0 The audit suite

`test/unit/` is 112 tests. The first 69 were written as an **audit of the libraries
before the vault was built**, rather than as cover for new work, and they found
seven bugs ([§16.12](#1612-five-ways-a-hostile-contract-could-turn-a-detected-failure-into-a-blocked-one-all-fixed),
[§16.13](#1613-the-two-bytes-offset-was-wrong-by-one-word-and-a-unit-test-would-not-have-found-it)).
The remaining 43 cover the vault.

| File | Tests | What it establishes |
| --- | --- | --- |
| `Decode.t.sol` | 19 | Agreement with `abi.encode` at every width the protocol meets, refusal of every malformed shape, and `testFuzz_neverReverts` over arbitrary bytes |
| `Hostile.t.sol` | 16 | A processor, beacon and feed that return **raw** bytes rather than encoded ones. Every reader must answer rather than revert. Also the gas cap, and `beaconFromCode` at its exact length bound |
| `Envelope.t.sol` | 12 | The conservation envelope as properties over the whole domain: `w <= ONE` for any `uint256` numerator, `senior + junior == collateral` at every weight, monotonicity, and the solvency sum of [§8.2](#82-the-solvency-proof) |
| `Bits.t.sol` | 9 | The LSB-first convention in both directions, pack/read round-trip, padding bits masked, and two sources at a non-byte-aligned boundary |
| `Pin.t.sol` | 13 | Every refusal in `take`, every one of the five hashes and four pinout fields in `intact`, and `intact` never reverting |
| `Series.t.sol` | 43 | The vault end to end, through the **genuine 295-byte beacon proxy** etched with a real beacon and a collar interpreter, so the tests exercise the same proxy → beacon → implementation path production does. A real payoff: `$250` settles at `w = 0.88`, `$190` at `w = 1`. |

`Mocks.sol` rebuilds the live processor proxy runtime with a chosen beacon spliced
into bytes 36..55, so `beaconFromCode` is tested against the shape it will actually
meet rather than a stand-in. The mock interpreter is reached by `DELEGATECALL` and
holds its strike in an `immutable`, because an immutable lives in the
implementation's code and therefore survives the delegate call where storage would
resolve against the proxy.

Coverage of `src/`: **100% of lines** in `Decode`, `CircuitPin`, `PayoffCircuit`,
`Observation`, `StampClaim` and `StampTerms`; 99.4% in `StampSeries`, 98.5% in
`Instrument`, 98.2% in `StampFactory`.

**Added after the gap audit of 19 November.** Three suites exist because a review of
every line against this document found reachable production code with no
end-to-end test behind it:

| Suite | What had no coverage before it | Tests |
| --- | --- | --- |
| `test/fork/ConstantDenominator.t.sol` | **`DenomKind.Constant` had never been settled.** Every settlement in the suite used `DenomKind.Source`; the constant path was registration-tested only, and it is the denominator for five of the nine rows in [§6.4](#64-the-instruments-this-makes-possible-without-touching-the-vault). Also the first tests to settle at `w = ONE` and at `w = 0`. | 5 |
| `test/fork/MultiSource.t.sol` | **No series with two sources had ever been created or settled.** `Observation.pack` was unit-tested with two sources, but registration's width arithmetic, `observe` with two proofs, the worst-timed-reading attribution in `_evaluate`, and `denomSource` actually selecting between observations had only ever run with `n == 1`. | 10 |
| `test/unit/QuoteCheck.t.sol` | `StampLens` claimed to flag non-standard quote tokens and did not. Now it does, against raw returns `abi.encode` cannot produce. | 14 |
| `test/unit/GateCounts.t.sol` | Gate counts set the cost table in this document and nothing asserted them. | 4 |
| `test/fork/RefComposition.t.sol` | **The component library did not exist.** [§6.5](#65-the-component-library--built-measured-and-narrower-than-it-looked) argued it was "the real product" and the compiler had never emitted a REF. Now it does, and the measurement narrowed the claim. | 6 |
| `test/fork/DataStreams.t.sol` | [§3.9](#39-chainlink-data-streams-on-x-layer-the-verifier-is-free-the-data-is-not) asserted the verifier was live, free and permissionless in prose. Now each is a test, and what is still unproven is a test too. | 8 |
| `test/fork/BarrierPath.t.sol` | **The barrier was listed as needing a latch, and it does not.** Two series read the same four real Chainlink rounds and differ only in the barrier level; one survives and pays, the other is knocked out ([§6.6](#66-a-barrier-needs-no-latch-it-needs-a-declared-schedule)). | 9 |
| `test/unit/Drift.t.sol` | Per-source instants silently broke `challenge`, which compared every reading to the global settlement instant. The max-drift rule is pinned here, including the sideways-walk attack it refuses. | 7 |
| `test/fork/Adversarial.t.sol` | **The audit suite.** Three-way interleaved lifecycle with solvency re-asserted after *every* state change, cross-maker escrow isolation, self-take, donation, three reentrancy shapes through a hostile quote token, every timing boundary to the second, fallback races, and a pin that breaks after settlement. | 19 |
| `test/unit/AuthorFee.t.sol` | The fee recipient is an address a third party chooses, and a failed payment used to revert the deposit ([§16.25](#1625-the-author-fee-could-brick-every-deposit-on-a-series-a-live-dos-found-by-audit)). | 4 |
| `test/unit/HostileCollateral.t.sol` | Fee-on-transfer, silently-failing, zero-decimal and 36-decimal collateral, against the full lifecycle. The balance-delta design holds I-1 exactly against a token that steals 1% per transfer. | 7 |
| `test/fork/Economics.t.sol` | Which way every rounding actually goes, and a gas census of every entry point. Produced the two corrections in [§16.27](#1627-the-junior-payout-is-the-remainder-and-fill-rounding-does-not-compound-wrong-twice). | 5 |

### 12.1 Unit — Foundry, both 18- and 6-decimal collateral

| Test | Asserts |
| --- | --- |
| `test_mint_mintsTheMeasuredDelta` | a fee-on-transfer mock does not over-mint (I-1) |
| `test_redeem_isOpenInEveryPhase` | before, after, and after fallback (I-4) |
| `testFuzz_envelope_conservesExactly` **(passing)** | `senior + junior == collateral` over `(collateral, num, den)` for every `uint64` numerator (I-2, I-3) |
| `test_weigh_clampsANumeratorAboveTheDenominator` **(passing)** | a circuit returning 65,535 against a denominator of 25,000 gives `w == ONE`, not a revert (I-3) |
| `test_claim_roundsDown_always` | no path rounds up; dust accumulates in the contract |
| `test_weigh_refusesAZeroDenominator` **(passing)** | `den == 0` returns a fault rather than reverting, so `observe` can degrade |
| `test_read_refusesANonPositiveAnswer` **(passing)** | a negative or zero `answer` faults, and the value is `0` rather than a near-`2^256` number |
| `test_read_refusesANonexistentRound` **(passing)** | the ghost round answers with 160 zero bytes and does not revert; we refuse it ([§3.14](#314-a-chainlink-round-that-does-not-exist-answers-with-zeros)) |
| `testFuzz_read_neverReverts` **(passing)** | arbitrary proof bytes against the live feed never revert, so settlement can always fall back |
| `test_pack_isLsbFirstAndExactlyCeilNIn` **(passing)** | `6,376,277` packs to `0x554b61` and reads back as the same integer |
| `test_rule_dataStreamsIsRefusedUntilItIsImplemented` **(passing)** | registration refuses a source kind settlement cannot yet verify |
| `test_readNumerator_refusesAMissizedObservation` **(passing)** | 0-, 1- and 4-byte observations for `nIn = 18` are refused, although the chain accepts them (I-6) |
| `test_noOwnerAnywhere` | enumerates every selector on every contract and asserts none is owner-gated (I-10) |
| `test_phase_isMonotonic` | fuzzed call-order permutations cannot double-settle (I-8) |
| `test_challenge_requiresStrictImprovement` | an equal-distance report is rejected (I-9) |
| `test_hash_dependsOnEveryTerm` **(passing)** | changing any term changes the instrument hash, and therefore the series address (I-12) |
| `test_instrumentTerms_areImmutable` | no storage write to instrument fields after `create` (I-12) |

### 12.1b The offer — unit

| Test | Asserts |
| --- | --- |
| `test_open_mintsSeniorToMakerAndEscrowsJunior` | balances and `offers[maker]` after `open` (I-13) |
| `test_take_paysTheMakerDirectly` | the series' quote balance is zero before and after (I-15) |
| `test_take_partialFillsAccumulate` | three takers, 40 + 40 + 20, escrow reaches zero exactly |
| `test_take_respectsMaxCost` | a maker raising the ask cannot front-run a taker |
| `test_take_revertsOnZeroCost` | a dust fill cannot drain an offer for free (F-18) |
| `test_cancel_returnsUnsoldLegsAndThenRedeems` | `cancel` then `redeem` returns the full collateral — the old design as a branch |
| `test_open_rejectsCollateralAsQuote` | F-19 |
| `test_open_rejectsChangedTermsWhileEscrowed` | a maker must cancel before reposting at a different ask |
| `test_escrowedLegs_cannotBeRedeemedByAnyone` | including by the series itself (I-14) |
| `testFuzz_offerAccounting` | random sequences of open/take/cancel keep I-1, I-13 and I-14 |

### 12.1c Stateful invariants

`test/invariant/` drives the series through random sequences of every operation, from four
actors, in whatever order the fuzzer chooses: **256 runs × 64 calls = 16,384 calls per
invariant**, in two suites.

| Suite | Invariants | Phase |
| --- | --- | --- |
| `SolvencyInvariantTest` | I-18, I-1 (before settlement), I-14, I-15, payouts ≤ deposits, I-3 | starts before `observeAt`, so it covers trading and the transition |
| `SettledSolvencyInvariantTest` | I-18, payouts ≤ deposits, I-15, I-17 | fixture **settles first** at `w = 0.88` with the legs split across actors, so every run exercises arbitrary claim and redeem orderings against asymmetric supplies |

The second suite exists because of a measurement: with the fixture starting before `observeAt`,
the fuzzer reached settlement in **0 of 16,384 calls** while six invariants reported green. The
post-settlement phase — the one [§8.2](#82-the-solvency-proof)'s proof is actually about — was
completely untested. Every handler call is wrapped in `try/catch` so the fuzzer can call
anything in any order, which makes a silently empty run possible, so the handler counts its
successes and the settled suite's `afterInvariant` refuses to pass a run in which nothing was
ever claimed or redeemed.

### 12.2 Adversarial

| Test | Asserts |
| --- | --- |
| `test_maliciousCircuit_cannotWriteState` | a mock processor that tries `SSTORE` inside `eval` reverts, and `observe` degrades |
| `test_maliciousCircuit_cannotReenter` | a mock that calls `mint` from inside `eval` fails |
| `test_strictDecoding_catchesAnEmptyReturn` | **exists and passes.** A beacon pointed at a codeless address makes `DELEGATECALL` *succeed* with empty returndata; a naive `(bool ok, )` check would settle on garbage |
| `test_pinoutTooLarge_reverts` | a processor reporting `nIn > type(uint32).max` cannot be pinned |
| `test_notABeaconProxy_isRejected` | a 295-byte lookalike with the right address at byte 36 but different logic fails rule 2/3 |
| `test_gasCap_boundsAPathologicalNetlist` | a mock burning 10^9 gas is caught by the 30 M cap, not by the block |
| `test_fallback_cannotBeCalledEarly` | `settleFallback` before `observeAt + fallbackDelay` reverts |

### 12.3 Fork — against live X Layer mainnet, the tests a mock cannot replace

**63 of these exist and pass today** — 25 in `test/fork/CircuitPin.t.sol` at pinned
block 76,239,082, and 13 in `test/fork/Immutability.t.sol` plus 25 in
`test/fork/Instrument.t.sol` at 76,251,727, the block
every measurement in [§3](#3-verified-chain-facts) is pinned to. The second file
exists so that the chain facts this architecture rests on cannot rot quietly: if
TapeOut re-acquires the beacon, seals the factory, or Chainlink configures a fee
manager, a named test fails and this document is wrong.

| Test | Asserts |
| --- | --- |
| `test_pin_recordsReal*Circuit` **(passing)** | the real netlist hashes: #16 `0x2cf4c7d1…58e34`, pinout (18,9,0,590); #14 `0x87b6ca44…ac6720`, pinout (2,1,2,19) |
| `test_beacon_ownershipIsRenounced` **(passing)** | `owner() == address(0)` on **both** live beacons, and the interpreter is still `0x977f…29B2` — the claim [§3.2](#32-the-interpreter-is-immutable--and-this-is-new) rests on |
| `testFuzz_beacon_upgradeToIsUnreachable` **(passing)** | `upgradeTo` reverts `OwnableUnauthorizedAccount` for 256 fuzzed callers |
| `test_proxyPrefixHash_isTheStableIdentity` **(passing)** | one processor from each code-hash group has the same 242-byte prefix hash and a different full code hash — [§3.8](#38-two-proxy-code-variants-and-what-tapeouts-own-hub-got-wrong) |
| `test_interpreter_isNotAProxy` **(passing)** | all three standard proxy slots on the interpreter read zero |
| `test_factory_isStillUnsealed` **(passing)** | records TapeOut's posture, so a change shows up as a failure |
| `test_beaconFromCode_matchesTheBeaconSlot` **(passing)** | the `PUSH32` immediate equals the ERC-1967 slot, on a real processor |
| `test_step_carriesStateOnMainnet` **(passing)** | circuit #14: state `0 → 1 → 2 → fires and resets`, and holds on no input |
| `test_eval_revertsOnALatchedCircuit` **(passing)** | the exact string `"has latch: use step"`; and `"no circuit"` for an unknown id |
| `test_circuitInfo_fourthFieldIsTheFlatGateCount` **(passing)** | #12 reports 47 for 11 REF records — the test that would have caught [§16.1](#161-circuitinfos-fourth-field-is-an-element-count-not-a-gate-count-wrong) |
| `test_readSplit_onRealCircuit` **(passing)** | 1,395,644 gas against a predicted 1,407,327 — the cost model, checked in CI |
| `test_leniency_shortObservationIsSilentlyAccepted` **(passing)** | 0-, 1- and 5-byte observations to a live `nIn = 18` circuit all return the same answer as the correct 3-byte one, which is why invariant I-6 exists |
| `test_conformance_37Circuits` | the [Appendix A](#appendix-a--the-37-circuit-conformance-table) table, re-derived from chain |
| `test_verifier_isFreeAndOpen` **(passing)** | `typeAndVersion() == "VerifierProxy 2.0.0"`, `s_feeManager() == 0`, `s_accessController() == 0` |
| `test_tapeoutFee_isUnchanged` **(passing)** | `TAPEOUT_FEE == 1.3e15` wei |
| `test_step6_createMintTapeoutAndEvaluate` **(passing)** | the whole mainnet sequence on a fork: create the CPU for 0.1 BEM, mint for 0.01 BEM, tape out, and evaluate the compiled collar **on X Layer's own interpreter** at every probe |
| `test_step6_evaluationGasMatchesTheCostModel` **(passing)** | 275,284 measured against 304,959 predicted, on the real evaluator |
| `test_fullTrade_onRealWbtcAndRealFeed` **(passing)** | open → take → observe → claim on real WBTC against the real BTC/USD feed, with the weight derived from the live price ([§3.16](#316-the-full-trade-rehearsed-on-real-wbtc-and-the-real-feed)) |
| `test_allThreePhasesInOrder` **(passing)** | `script/DeployXLayer.s.sol` run phase by phase against a fork, ending in a live series whose address matches `predict` |
| `test_refusesTheWrongChain` **(passing)** | the deployment script refuses any chain but 196, so a wrong `--rpc-url` cannot deploy a Stamp somewhere else |
| `test_endToEnd_collarOnNvdax` | open, take from a second wallet, settle with a report, claim both legs, on a fork, with real NVDAx |
| `test_deweb_addressesAndFeesAreUnchanged` | `SiteRegistry` and `DomainBinding` implementations still match TAP-10; `opener.FEE() == 0.08 OKB`; `DomainBinding.monthlyFee() == 0` ([§3.13](#313-deweb-is-live-free-to-activate-and-almost-unused)) |
| `test_deweb_containerMatchesAccountOf` | the series' recorded `container` equals `opener.accountOf(processor, circuitId)` on the live opener |
| `test_termsDigest_matchesTheToolOutput` | the on-chain digest equals the one `tools/termsheet.py` computes from the same terms (I-16) |

### 12.4 The reproduction script is part of the deliverable

`./verify.sh` re-checks every claim this project makes and exits non-zero on any
divergence. **101 checks, and it passes** — 103 with `--full`. Thirty-seven re-check the five live mainnet series, five
re-check our own processor and the route that bought it, one compares the netlist **on chain**
against the fixture **in this repository** byte for byte, and two drive the site: once for the
bytes it serves and once for whether its own script still answers correctly against the chain.

```
$ ./verify.sh
LOCAL -- what this repository proves about itself
  [ok] forge build is clean, with no warnings
  [ok] every contract is inside EIP-170 (24,576) and EIP-3860 (49,152)
       tightest margin: SeriesDeployer, 252 bytes -- it embeds StampSeries' creation code
  [ok] the whole suite passes (372 tests passed)
  [ok] every circuit verified exhaustively over a range of widths and parameters
       and the verifier still catches the msb_first comparator bug it was fooled by once
  [ok] --circuit collar  --strike 22000    -- 16,777,216/16,777,216 inputs, bytes unchanged
  [ok] --circuit collar  --strike 5000000  -- 16,777,216/16,777,216 inputs, bytes unchanged
  [ok] --circuit digital --strike 5000000  -- 16,777,216/16,777,216 inputs, bytes unchanged
  [ok] --circuit digital --strike 10000000 -- 16,777,216/16,777,216 inputs, bytes unchanged
  [ok] --circuit minof2  --half 12         -- 16,777,216/16,777,216 inputs, bytes unchanged
  [ok] --circuit cmp     --half 12         -- 16,777,216/16,777,216 inputs, bytes unchanged
  [ok] --circuit mux     --half 12         -- 33,554,432/33,554,432 inputs, bytes unchanged
  [ok] --circuit barrier --barrier 45000   -- 4,000 sampled through TAP-02's evaluator
  [ok] --circuit barrier --barrier 62700   -- 4,000 sampled through TAP-02's evaluator
  [ok] all 83 internal links in ARCHITECTURE.md resolve
  [ok] every selector tools/termsheet.py hard-codes matches cast sig
CHAIN -- every fact section 3 and section 17 assert about X Layer
  [ok] chain id is 196
  [ok] block gas limit is 210,000,000
  [ok] circuit beacon has no owner
  [ok] circuit beacon still points at the frozen interpreter
  [ok] transistor beacon has no owner
  [ok] transistor beacon still points at its frozen implementation
  [ok] the TapeOut factory is still unsealed (so pinning is per instrument)
  [ok] the factory reports 435 processors (section 3.3 enumerated 430 at block 76,251,727)
  [ok] 16 of 16 section 17 addresses are live contracts
  [ok] the Data Streams verifier has no access controller (it is open to anyone)
  [ok] WBTC reports 8 decimals (the non-18 path the rehearsal uses)
  [ok] the BTC/USD feed still describes itself as BTC / USD, with 8 decimals
  [ok] a nonexistent Chainlink round answers with a zero price and does not revert

[ok] 101 checks, none failed.
```

Three modes. `--offline` drops the RPC and runs the local proofs alone.
`--full` adds the two expensive scans and takes **103 checks** to zero failures:

```
$ ./verify.sh --full
CHAIN (full) -- the exhaustive scans
  [ok] section 3.3: exactly one distinct executable prefix across every processor
  [ok] section 3.3: no anomalies in the processor census
       resolved 430 / 430
  [ok] section 3.4: TAP-02 conformance holds on X Layer
       re-encode identical: 37/37
       circuitInfo (nState,gateCount) matches decoded netlist: 37/37
       eval matches reference: 280/280
       step matches reference: 16/16

[ok] 60 checks, none failed.
```

Those two take about eight minutes and are the ones a public RPC will rate-limit,
which is why they are opt-in rather than default.

**Two kinds of check live in it, and the distinction is the point.** The LOCAL
block is what this repository proves about itself: that the contracts fit the EVM,
that the suite passes, that every circuit computes what it claims on *every* input
it can be given, and that the committed netlists are still the bytes the compiler
produces. The CHAIN block is what the specification asserts about X Layer — the
claims a reader cannot check by reading, and the ones that rot quietly. An address
that changes, a beacon that regains an owner, a feed that stops answering: each is
a sentence in [§3](#3-verified-chain-facts) that would go on being read as true.

Writing it immediately earned its place by falsifying one of those sentences.
[§3.14](#314-a-chainlink-round-that-does-not-exist-answers-with-zeros) claimed a
nonexistent round returns 160 bytes of zero; it returns a well-formed answer with
the round id echoed and only the price and timestamps zeroed, and a nonexistent
*phase* reverts instead. That is recorded in
[§16.20](#1620-a-nonexistent-chainlink-round-returns-160-bytes-of-zero-wrong-in-detail).
A claim nobody re-runs is a claim nobody checks.

`make` is the shorter door: the default target is the build, the suite, the size
limits and the exhaustive circuit proofs, and `make verify` runs the script above.

A specification whose facts cannot be re-checked by its reader is a story. This one
can be, in one command.

---

## 13. Build order — the 18-day map

Deadline **7 December 2026, 23:59 UTC**. Today is **19 November**. The plan below
reserves 6 December as buffer and does not use 7 December at all.

The governing rule from here: **nothing is added that is not on the critical path
to a stranger completing a round trip on mainnet.** The specification is finished;
it is an asset now, not a thing to keep growing. The way this project fails is a
beautiful document attached to an unfinished product, and criterion 4 punishes
that harder than anything else.

| # | Day | Step | Done when |
| --- | --- | --- | --- |
| **0** | — | *(done)* `ITapeOut`, `CircuitPin`, `PayoffCircuit`, `Instrument`, tools | **done**: 63 fork tests against mainnet, 0 warnings |
| 1 | **19 Nov** | *(done)* Change 1 and Change 2 specified: [§2.9](#29-a-counterparty-not-a-market), [§2.10](#210-why-the-term-sheet-is-derived-from-the-chain-not-published-to-it), [§5.3](#53-stampseries--settlement), [§5.6](#56-stampterms--what-a-published-term-sheet-is-checked-against), [§3.13](#313-deweb-is-live-free-to-activate-and-almost-unused) | **done** |
| **2** | **19 Nov** | *(done)* `Observation.sol`, `AggregatorV3` path | **done**: 19 fork tests against the live BTC/USD feed — real round scaled to cents, the all-zeros ghost round refused, negative and zero prices refused, two-sided window, LSB-first packing, and a fuzz proving it never reverts |
| 3 | 20–23 Nov | `StampClaim`, `StampSeries` (open / take / cancel / mint / redeem / observe / challenge / settleFallback / claim), `StampFactory` | the whole of [§12.1](#121-unit--foundry-both-18--and-6-decimal-collateral), [§12.1b](#121b-the-offer--unit) and [§12.2](#122-adversarial) green |
| **4** | **19 Nov** | *(done)* `StampTerms` + `tools/termsheet.py` (digest, render, publish, verify) + `tools/selectors.sh` | **done**: 5 differential tests over 4 vector shapes; the tool read a real deployed series over RPC and its recomputed digest matched the chain exactly |
| **5** | **19 Nov** | *(done)* `tools/compile_instruments.py`: build, exhaustive verify, well-formedness against the chain, fixture, self-check | **done**: **16,777,216 / 16,777,216** inputs, 112 gates, 784 bytes; the live TapeOut contract confirms well-formedness; exhaustive verification caught a real compiler bug that 512 random inputs did not |
| 6 | ~~26 Nov~~ **20 Nov** | **Mainnet:** buy BEM, create the Stamp processor, tape out the collar | **done.** 0.1375 BEM bought for 0.0172 OKB, CPU #436 created for 0.10 BEM, 112 transistors minted for 0.01 BEM and all 112 burned, circuit #1 taped out for 0.0013 OKB and answering correctly on X Layer's own interpreter at all 11 probes ([§3.19](#319-the-stamp-processor-bought-created-and-taped-out-on-mainnet)) |
| ~~7~~ | — | ~~DeWEB publication~~ — **cut**, see [§2.10](#210-why-the-term-sheet-is-derived-from-the-chain-not-published-to-it). The term sheet is rendered from chain instead, at no cost. The publishing path is kept and tested for v2. | — |
| **8a** | **19 Nov** | *(done)* `script/DeployXLayer.s.sol`, three phases, and the full trade rehearsed against mainnet state | **done**: 9 fork tests. The rehearsal runs on **real WBTC** and the **real Chainlink BTC/USD feed**, through a collar taped out onto a real TapeOut processor and evaluated by TapeOut's own interpreter ([§3.16](#316-the-full-trade-rehearsed-on-real-wbtc-and-the-real-feed)) |
| **8b** | **20 Nov** | *(done)* **Mainnet:** factory deployed, series created, real two-wallet `open` → `take`, settled against the live feed | **done**: factory `0x1629…999C`, series `0x7527…a903`, settled at $61,876 → `w = 0.001956947162426614`, `settledByFallback == false`. Cost about **three cents**. Addresses, the settlement and both caveats in `DEPLOYMENTS.md` |
| **8c** | **20 Nov** | *(done)* **Mainnet:** a second series on **our own** processor and circuit, settled and claimed | **done**: series `0x865a…1cC6` on circuit #2 of the Stamp processor — a **$50,000 BTC floor** — settled at $59,425.28 → `w = 0.841392754060224873`, identical to the fork rehearsal to the last digit, then both legs claimed for 84,139,275 + 15,860,724 with one unit of dust. The on-chain netlist is **byte-identical** to the committed fixture ([§3.20](#320-the-second-series-a-collar-on-our-own-circuit)) |
| **9a** | **19 Nov** | *(done)* `StampLens`: terms, health with a live solvency check, circuit, raw netlist, the offer book, both payoff curves, and `checkQuote` | **done**: 9 fork tests + 14 unit. The curve is **the circuit's own answer** at every point, not a model of it ([§5.9](#59-stamplens--the-payoff-curve-is-the-circuit-not-a-model)) |
| **G** | **19–20 Nov** | *(done)* **Gap audit**: every line of `src/` read against this document, and every promise in it re-checked. Closed: the two untested settlement paths, the four document defects, `verify.sh`, the `Makefile`, `DEPLOYMENTS.md`, the gate-count assertion, **REF composition**, the Data Streams properties, and **the barrier** — which turned out to need no latch at all | **done**: 287 tests, and `./verify.sh` passes 42 checks, 45 with `--full` ([§12.4](#124-the-reproduction-script-is-part-of-the-deliverable)). Seven circuits added — the digital, `minof2`, the `cmp`/`mux` components and the **barrier** — each verified on every input it can be given, or sampled through TAP-02's own evaluator where 2⁶⁸ inputs cannot be enumerated. Five claims corrected ([§16.20](#1620-a-nonexistent-chainlink-round-returns-160-bytes-of-zero-wrong-in-detail)–[§16.24](#1624-the-barrier-needs-nlatch--1-wrong-and-it-was-hiding-a-worse-problem)), the last of which was hiding a live bug in `challenge`. Left as a design boundary rather than a gap: latched circuits ([§14 item 12](#14-open-items-and-known-limits)) |
| **9b** | ~~29–30 Nov~~ **20 Nov** | *(done)* The site, on top of the lens: the terms rendered live, both curves plotted, the component library | **done**: <https://xstamp.vercel.app> — one static file, no backend, instruments discovered from the factory and every figure an `eth_call` from the reader's own browser ([§3.22](#322-the-site-a-stranger-reads-an-instrument-with-no-wallet)) |
| **9c** | **27 Nov** | *(done)* **Mainnet:** series #5, a collar on **OKB** settling against Chainlink `OKB / USD` (`0x4Ff3…e7BE`, free to read, `description()` returns *"OKB / USD"*). This is the **reachable** instrument — no equity market and no first-party oracle — and it is the answer in code to "correct and unused" rather than in prose | **done**: circuit **#7** `min(x, 7,000)` — 113 gates, 791 bytes, proved on all 16,777,216 inputs, then asked again on X Layer's own interpreter at five probes (`eval(7, …)` clamps at 7,000 from $70.00 upward). Series **#5** `0xD1b9a66A8f8377Ad2bbcc4F5c4a5Cb01028199AD`, `observeAt = 1796126400` (**1 Dec 12:00 UTC**), 100,000,000 legs resting at 1 sQUOTE. Collateral held equals senior supply equals junior supply at birth, so conservation holds before anything trades. Transistors `0xad29d174…c822`, tape-out `0x84c707e1…26aa` |
| **9d** | ~~28 Nov~~ **1 Dec** | *(done)* **The first take by a wallet we do not control.** The one number this project cannot generate for itself: every settled lifecycle used two wallets, both ours. 1 sQUOTE a leg and the quote asset has a public faucet, so the cost to a stranger is gas | **done, and unprompted**: on **1 Dec 06:44:58 UTC** `0x30785a75D4b27c97B2326a6880c9782286eb5785` — an address that is not ours and appears nowhere in this repository — called `take(maker, 13175376736355010, maxCost 13175)` on series #4 and bought **the entire upside leg of the real wrapped-NVIDIA collar**, tx [`0xfd3c0f5d…015d`](https://www.oklink.com/x-layer/tx/0xfd3c0f5dc671145e4e85fb819f45f6d4dd07f3928a69b009cee9b6a962c0015d), block 77,338,462. It set a real `maxCost` rather than `type(uint256).max`, which is a competent fill and not a fat finger. The offer has since been re-opened with the remaining wNVDAx so there is still something to take |
| ~~10~~ | ~~1 Dec~~ | ~~**Mainnet:** settle that series and claim both legs~~ — **not possible, and the plan was wrong to carry it.** Series #3 declares `observeAt = 1803193377`, which is **21 February 2027**: `observe` reverts `TooEarly` until then, 76 days after the deadline. The third complete lifecycle has to come from a series created with a near-term `observeAt`, which is what row 9c is for | a third `Settled` + two `Claimed`, on **9c's** series rather than #3 |
| ~~11~~ | — | ~~Data Streams path~~ — **cut**, as [§13.1](#131-what-gets-cut-first-if-something-has-to-be) said it would be first. It was the only step with an external dependency we do not control, the credential did not arrive, and `AggregatorV3` already settles real series. The path stays implemented and gated behind `DataStreamsNotYetSupported`, with the three properties it depends on asserted in `test/fork/DataStreams.t.sol` | — |
| **12** | ~~3 Dec~~ **27 Nov** | *(done)* PR to TAP-02: the beacon-renouncement finding | **done**: [TapeOutProtocol/TAPs#107](https://github.com/TapeOutProtocol/TAPs/pull/107). It changes three places — Deployments gains the measurement, the REF-targets bullet in Security Considerations gains the X Layer exception, and open question 1 is split, because *the factory is sealed* and *evaluation is immutable* turn out to be separable and on X Layer only the second has happened. The conformance run was deliberately **not** bundled: different claim, bigger diff, offered as a follow-up |
| 13 | 4 Dec | Feature freeze. `verify.sh` green, `DEPLOYMENTS.md`, README, repo cleaned for judging and **made public** — the whole argument is "verify it yourself", which a private repository silently removes | `./verify.sh` exits 0, and the repository resolves for a logged-out reader |
| 14 | 5 Dec | Record the 3-minute video: the problem, the two-wallet trade, the circuit, the business model | uploaded |
| 15 | 6 Dec | Submit the form. **Buffer day** | submitted |
| — | 7 Dec | Deadline. Unused on purpose | — |

Step 12 is not decoration. TAP-02 says in its own text that its conformance results
do not cover X Layer, and its one open question — when stored netlists become
immutable — is **already answered on X Layer** by a mechanism the specification
does not mention. It costs one PR and it is the difference between having used the
protocol and having understood it.

### 13.1 What gets cut first, if something has to be

In order. Decided now, while it is cheap, rather than at midnight on 4 December:

1. **The Data Streams path** (step 11). The `AggregatorV3` path settles a real
   series; Data Streams makes the equity story live. Cut first because it is the
   only step with an external dependency we do not control. *(DeWEB publication
   was the other candidate and has already been cut — see
   [§2.10](#210-why-the-term-sheet-is-derived-from-the-chain-not-published-to-it).)*
2. **The offer book UI** (part of step 9). The lens can list offers from logs; a
   polished book is not needed for a round trip.
3. **Additional instruments** beyond the collar. One instrument that settles on
   mainnet beats three that do not.

**Never cut:** step 6 (a real tape-out), step 8 (a real two-wallet trade), step 10
(a real settlement), step 14 (the video). Those four are the submission.

## 14. Open items and known limits

| # | Item | Why it matters | Status |
| --- | --- | --- | --- |
| 1 | **A live Data Streams report has not been pushed through `verify` end to end**, and registration therefore **refuses** `DataStreamsV3` sources for now (`DataStreamsNotYetSupported`). | It is the intended observation path for equities. Refusing registration is deliberate: a series declaring a source settlement cannot verify would always take its fallback, which is a trap rather than a feature. | **OPEN, and now bounded by tests instead of prose.** `test/fork/DataStreams.t.sol` asserts the three properties the design depends on against the live `VerifierProxy 2.0.0`: `s_feeManager() == 0` so verification is **free**, `s_accessController() == 0` so it is **open to anyone** (which is what makes a permissionless settler possible at all), and a forged report is rejected by **routing** — an attacker-chosen config digest reverts `VerifierNotFound(bytes32)` before any signature check, so a report cannot be fabricated, only replayed from a real feed. `Observation` already reports that revert as `CallFailed`. What remains unproven is only whether a **genuine** report is accepted, which needs credentials to *fetch* one; using one needs nothing, and the two zero-address checks are the proof of that. 8 tests. || 2 | The exact Data Streams **stream id for NVDA/USD on X Layer** is not in hand. | Needed for the reference instrument. | Coverage is from OKX's and Chainlink's announcements (**secondary**). Ask in the TapeOut/X Layer developer channel, or read it from Chainlink's stream directory. |
| 3 | NVDAx has **no meaningful local DEX liquidity** (0.311 tokens in the v4 singleton) and the claim tokens will have none either. | A design that needs a venue to sell the unwanted leg does not work here. | **VERIFIED, and this is what Change 1 answers.** Creation is now a trade at a maker's price, so neither leg needs a market to exist ([§2.9](#29-a-counterparty-not-a-market)). What remains unsolved and is **accepted**: a taker who changes their mind before settlement has no venue to exit into and must hold or find a bilateral buyer. |
| 3b | An oracle-free local-TWAP observation source is impossible on X Layer today. | It would have been the strongest version of "no oracle". | **VERIFIED and closed.** Killed by the 0.311 NVDAx measurement, not by argument. [§2.4](#24-the-oracle-is-a-property-of-the-instrument-not-of-the-protocol) states what is actually claimed instead. |
| 4 | Component gate counts in [§6.5](#65-the-component-library--built-measured-and-narrower-than-it-looked) are **estimated**. | They set the tape-out cost table. | **Half closed.** The four instruments the compiler actually emits are now measured and asserted by `test_componentGateCounts_areUnchanged` — collar 112 gates, digital 73, `minof2` 193, with the netlist bytes pinned too, so the cost table cannot drift in silence. The *component* counts stay estimated, and must, because a component's gate count only means anything once something REF-references it — which is item 11. |
| 11 | ~~REF composition does not exist.~~ | — | **CLOSED, and it changed the conclusion.** Two parameter-free components (`cmp`, `mux`) are built and exhaustively verified; `min` composes from them with **zero gates of its own**, and a collar composes from `min` with the strike wired to TAP-02's constant signals. Measured on real contracts in `test/fork/RefComposition.t.sol`: a composed circuit burns **0 transistors** while `circuitInfo` reports the full resolved gate count. But a composed collar runs **385 gates / 1,184,682 gas** against a monolithic **112 / 283,231** — **4.18×** — because a generic comparator cannot specialise against a constant. So composition is free only at full generality (`minof2` composes to exactly its monolithic 193 gates) and expensive otherwise. See [§6.5](#65-the-component-library--built-measured-and-narrower-than-it-looked), [§16.21](#1621-the-component-gate-counts-in-65-were-estimates-and-they-were-wrong-by-4), [§16.22](#1622-a-component-library-is-a-pure-win-wrong-it-is-a-trade-and-for-the-collar-a-bad-one), [§16.23](#1623-a-ref-costs-about-35000-gas-wrong--62412). |
| 11b | **No component is taped out on mainnet**, so no instrument references one in production. | The library's economics only accrue to a real author once the components exist on chain. | **CLOSED on mainnet, 20 Nov.** `cmp24` is **circuit #3** (48 in, 1 out, 312 gates) and `mux24` is **circuit #4** (49 in, 24 out, 73 gates) on the Stamp processor, and **circuit #5** is `min(a, b)` over 24-bit operands composed from them as **two REF records and nothing else** — 353 bytes, no gates of its own. All 385 transistors were minted in **one** transaction for a single 0.01 BEM protocol fee (because `mintPrice` is ours and is zero) and burned by #3 and #4. The composition then cost **zero transistors and zero BEM**, while `circuitInfo(5)` reports **385** — the fully resolved count, not the local one — and X Layer's own interpreter computes `min(a, b)` at every probe including both 24-bit extremes. See [§3.21](#321-the-component-library-on-mainnet-385-gates-paid-for-once). Given [§16.22](#1622-a-component-library-is-a-pure-win-wrong-it-is-a-trade-and-for-the-collar-a-bad-one), the reference collar should stay **monolithic**, and the components exist for the two-observation instruments. |
| 12 | **Latched (sequential) circuits are refused at registration.** | It used to read as four missing instruments. It is not. | **CLOSED as a gap, and kept as a boundary.** The four path-dependent rows of [§6.4](#64-the-instruments-this-makes-possible-without-touching-the-vault) — barrier, Asian, autocallable, range accrual — are **`nLatch = 0`** over a declared schedule, and the barrier is **built and settled on a real four-point BTC path** ([§6.6](#66-a-barrier-needs-no-latch-it-needs-a-declared-schedule)). A latch buys only *unbounded* history, which requires something watching the price, which is the keeper [§4.5](#45-why-there-is-no-keeper) exists to refuse. So the gate stays as a design boundary rather than a size accident ([§16.24](#1624-the-barrier-needs-nlatch--1-wrong-and-it-was-hiding-a-worse-problem)). |
| 14 | **`StampSeries` has 153 bytes of growth left** before `SeriesDeployer`, which embeds its creation code, exceeds EIP-170. | Any future change to the vault -- including a bug fix -- could make it undeployable, and a passing test suite would not say so. | **OPEN, and watched.** `./verify.sh` prints the margin on every run, and `make sizes` fails the build if it goes negative. The structural fix is to move the creation code into a data-only contract read with `EXTCODECOPY`, which would raise the margin to about 4.4 KB; it is deliberately **not** done here, because it changes the path that deploys every contract holding money and nothing currently needs the room ([§3.17](#317-what-sequential-support-costs-measured-not-estimated)). It is the first thing to do if the vault must grow. |
| 15 | **A tight observation window is a bet that the feed publishes in a particular hour**, and on X Layer's BTC/USD that bet loses often. | It sets how tight an instrument's schedule can be, and it is what makes a four-point barrier hard to settle in practice ([§16.29](#1629-every-fork-test-chose-an-observation-schedule-mainnet-cannot-choose)). | **OPEN, and inherent to a push feed.** Measured gaps between rounds run from minutes to three hours. An author chooses between tight instants and settleability; a series that cannot be observed takes its declared fallback rather than mis-settling. The real fix is [item 1](#14-open-items-and-known-limits): with Data Streams the settler fetches a report for the instant they want instead of hoping a round exists near it. |
| 16 | **A mis-declared `expo` settles plausibly instead of failing loudly**, and the lens cannot catch it. | `Observation._scale` divides by `10 ** (decimals() + expo)` and then clamps to `cap` without reverting, by design. Declare the exponent wrong and a real BTC price pins to `cap`, so the series settles at `min(cap, strike) / cap` -- 0.298 for the reference collar -- which is an entirely plausible weight. The author of this document got it wrong on the first attempt ([§16.31](#1631-the-lens-will-expose-a-mis-declared-exponent-wrong-it-cannot-and-that-is-worth-knowing)). | **OPEN, and mitigated by disclosure rather than detection.** `StampLens` sweeps the **already-scaled** value, so its payoff curve is identical whichever exponent is declared -- pinned by `test_theLensCannotCatchAMisdeclaredExponent_butTheTermsDo`. What does protect a counterparty is that `expo` is in `StampTerms.canonical`, hence in the digest, hence in the **address**: a mis-scaled instrument is a different instrument that nobody can silently re-point, and `tools/termsheet.py` prints the exponent. The real fix is a lens view that sweeps the **feed's** domain and shows the scaled value beside the price, so an author sees "$59,425.28 → 5,942,528" before anyone trades. Small, and not done here. |
| 17 | **Claims can be held shut for about 25 days by repeated, individually legitimate challenges.** | `challenge` only has to *strictly* reduce `observedDrift`, and each one sets `challengeUntil = block.timestamp + CHALLENGE_WINDOW` with no cap on how often. Measured in `test/unit/ChallengeGrief.t.sol`: a 600-second window carrying one round per second of lateness allows **599** improving challenges and **598 extra hours** of delay. | **ACCEPTED, and bounded.** Two things bound it, both tested: the extension is measured from `block.timestamp`, so challenges inside one block buy nothing and the attack costs one transaction *per hour, sustained*; and the floor is reachable by anyone, so whoever is owed money ends it in **one** transaction by posting the best-placed reading, after which no further challenge is possible. The worst case is therefore **one hour per distinct improving reading the feed can supply inside the window** — so a tight window is not only harder to settle ([§16.29](#1629-every-fork-test-chose-an-observation-schedule-mainnet-cannot-choose)) but cheaper to grief. A cap would have to live in `StampSeries`, which has [153 bytes](#14-open-items-and-known-limits) left, and would be spent slowing down the mechanism converging on the truth. Written up in [AUDIT.md](./AUDIT.md) A-1. |
| 13 | The **challenge window is 1 hour** and the number is a judgement call. | Too short invites a badly-timed report; too long delays claims. | **ASSUMPTION.** One hour is ~3,600 X Layer blocks and comfortably longer than any observed reorg. Revisit with data. |

---

## 15. Positioning

### 15.1 The essence, in one paragraph

You hold a tokenised stock and you want to keep the downside protection and sell
the upside above a strike. Stamp lets you post exactly that offer, at a price you
set, and anyone can take it. The terms of the trade are a **payoff circuit** — a
netlist someone taped out as an NFT, with three opcodes, no way to read the clock,
the caller or storage, reached only by `STATICCALL`, running on an interpreter
whose beacon has had its ownership renounced. So neither side can change the terms
afterwards, and the vault can accept an instrument written by a total stranger
with no whitelist, no review, no bond and no curator. The two claims always sum
back to the deposit, so there is no debt, no liquidation price and no keeper. The
human-readable term sheet lives on chain in the circuit's own DeWEB container, and
its SHA-256 is checked against a digest the vault computed from the pinned terms —
so an author can publish the true terms, or a page that is visibly not the true
terms, and nothing else.

### 15.2 The three sentences for a judge

1. If you hold a tokenised stock on X Layer and want to sell the upside and keep
   the floor, there is no venue that will let you — every on-chain derivatives
   protocol ships a short menu, because a payoff written by a stranger that your
   settlement path calls is a security hole, so somebody has to be the curator.
2. On X Layer a payoff can be a netlist instead of a contract: it has no opcode
   that could read the clock, see the caller or touch storage, and since
   22 October 2026 the interpreter that runs it has **no owner at all** — which we
   found by reading storage, not documentation, and which TapeOut's own
   specification still describes the old way.
3. So Stamp has no curator, no whitelist and no owner: anyone can publish an
   instrument for about 0.08 OKB with a term sheet on DeWEB that is provably the
   terms, a holder can sell half their position to a stranger at their own price
   with no pool and no market maker, and the two claims always sum back to the
   deposit so nothing can ever be liquidated.

### 15.3 What this is not — say it before a judge asks

> *"So I deposit one token and get two, and then I have to go sell one?"*

No. That is a split-token vault and it needs a market this chain does not have —
**0.311 NVDAx** across every Uniswap v4 pool, measured. Stamp creates the two legs
**as a trade**: a maker names a price, a taker pays it, and both sides hold the leg
they chose. No pool, no market maker, no auction, no liquidity assumption. The
product is a term sheet, not a farm, and nothing in it offers a yield.

### 15.4 The business model, stated plainly

Criterion 1 asks for a revenue model and why users would pay and keep paying. The
honest answer has two halves, and the first is a design decision rather than a
concession:

**There is no protocol fee, and there cannot be one.** No contract in Stamp has an
owner, so there is no fee switch to turn on later. That is the same property that
lets the vault accept a stranger's instrument, and it would be incoherent to claim
one without the other.

**The revenue is author-side.** `authorFeeBps` — capped at 0.50%, taken on mint,
paid to `ownerOf(circuitId)` — accrues to whoever authored the instrument. We
intend to be an author in our own open market, not its landlord:

| Source | Why it keeps paying |
| --- | --- |
| Author fees on instruments we publish | We write the first collar, digital, spread and barrier. Each is a circuit NFT we hold. |
| Author fees on **components** others reference | A REF-composed circuit burns **zero** transistors ([§3.11](#311-tapeout-economics-measured-from-four-live-receipts)), so the cheapest way to build an instrument is to reference `min24`, `clamp24`, `latch_touch`. Whoever taped those out first is in the dependency graph of everything after. |
| The circuit NFTs themselves | They trade on TapeOut's own market (`feeBps = 100`). A component's price is the expected fee flow of everything referencing it, which is a cash-flowing asset rather than a collectible. |

Why a user pays at all: a maker pays ~0.5% of notional once to sell a position
they otherwise could not sell on this chain. A taker pays nothing to the protocol.
Both pay less than the spread any desk would quote them for a bilateral option on
a tokenised equity, which is the honest comparison.

### 15.5 How this scores against the published criteria

Written down so it can be argued with rather than assumed. The criteria are in the
order the official page prints them.

| Criterion | Where Stamp stands | The evidence |
| --- | --- | --- |
| **1. User Value and Commercial Potential** | The trade is now completable by two people with no venue. X Layer is spending real money in this exact direction. | Morpho launched on X Layer on 18 Nov with a **$350,000** incentive campaign, **$200,000** of it for posting xStocks as collateral. NVDAx supply grew **7.8% in 24 hours** (336,889 → 363,255) with ~10,000 transfers a day. [§15.6](#156-the-growth-story-and-what-is-not-yet-true) is the honest version of where that leads. |
| **2. Innovation** | Strongest claim in the field. A payoff that is a chip, an instrument set with no curator, and two findings the protocol's own specification does not have. | The beacon renouncement ([§3.2](#32-the-interpreter-is-immutable--and-this-is-new)); the first TAP-02 conformance run on X Layer, 37/37 and 296/296 ([§3.4](#34-tap-02-conformance-on-x-layer-run-for-the-first-time)). |
| **3. Ecosystem Integration** | TapeOut core is load-bearing. The strongest claim is a contribution back to the protocol, not a hosted file. | The first TAP-02 conformance run on X Layer, which the specification says has never been done; the beacon-renouncement finding, which contradicts TAP-02, TAP-10 and Cerebr's README; a PR carrying both; REF composition economics proven from four live receipts; and a 112-gate circuit verified on all 16,777,216 inputs and then on X Layer's own interpreter ([§3.15](#315-creating-a-processor-and-what-it-costs-rehearsed-against-the-real-contracts)). The criterion says in terms that "the use of any specific project or tool is not required". |
| **4. Product Readiness and UX** | The weakest, and the schedule is built around it. | [§13](#13-build-order--the-18-day-map) ends with a stranger taking an offer and claiming a leg on mainnet. [§13.1](#131-what-gets-cut-first-if-something-has-to-be) names what gets cut first so this does not slip. |

**The field, measured on 19 November** ([Appendix C](#appendix-c--the-field-measured)):
of the 43 processors created since the hackathon opened, the published projects are
games, gates, escrows, analytics and developer tooling. **Not one financial
instrument and not one derivative.** More than half of those processors have zero
circuits taped out at all.

### 15.6 The growth story, and what is not yet true

A floor claim is **strictly better collateral** than the stock it is written on:
its worst case is known in advance, so a lending market can give it a materially
higher LTV than the raw token without taking more risk. X Layer now has a lending
market for exactly this asset class, curated by Gauntlet, with $200,000 of
incentives pointed at it.

**What is not true, and will not be claimed in the video or the submission:** no
such integration exists, nobody at Morpho or Gauntlet has agreed to anything, and
listing a new collateral asset is their curation decision, not ours. It is the
direction, named with a reachable counterparty, and nothing more.

### 15.7 What success looks like, honestly

The prize table is 1 × 20,000, 5 × 10,000 and 5 × 6,000 USDT — **eleven winning
slots.** So the target is not to beat everyone; it is to be unarguably in the top
eleven, which a project that is strongest in the field on criterion 2 and 3 should
be, provided criterion 4 is not a hole.

Success for the v1 is narrower than the prize: **one instrument published by
someone who is not us, one offer taken by a wallet that is not ours, and one
series that settles on mainnet with the claim transactions on chain.** Everything
else is a consequence of that or it is noise.

## 16. Corrections — claims that were wrong, and how they were caught

Every claim below was asserted earlier in this project's own working notes, and
every one was killed by running something. They are kept because a specification
that hides its corrections is not a specification anyone should build from.

### 16.20 "A nonexistent Chainlink round returns 160 bytes of zero." **Wrong in detail.**

[§3.14](#314-a-chainlink-round-that-does-not-exist-answers-with-zeros) said the
return was all zeros. It is not: `roundId` and `answeredInRound` are **echoed back
from the request**, and only `answer`, `startedAt` and `updatedAt` are zero. And a
round in a phase that does not exist does not answer at all — it **reverts**.

The substance survived, which is why this is a correction and not a bug: the trap
is a zero *price* with a zero *timestamp*, `Observation` refuses on
`updatedAt == 0`, and the revert path was already handled as `CallFailed`. But the
claim as written was checkable and false, and it was false for eleven days.

**How it was caught.** By writing `verify.sh`. The whole point of
[§12.4](#124-the-reproduction-script-is-part-of-the-deliverable) is that a claim
nobody re-runs is a claim nobody checks, and the first time this one was re-run as
an assertion rather than read as prose, it failed. It had been verified once, by
hand, against one round id, and the note taken from that session was a
simplification of what was actually on the screen.

The same exercise found the phase-encoding hazard: the first version of the probe
did `$((latest + 5))` in shell, which truncated a 20-digit id and asked for a
round in a nonexistent phase — so it saw a revert and reported that §3.14 no
longer held. The script was wrong before the document was. Both are fixed, and the
probe now asserts the exact field-by-field behaviour of both cases.

### 16.21 "The component gate counts in §6.5 were estimates." **And they were wrong by 4×.**

The table estimated `cmp24` at **~75 gates** and `mux24` at **~96**. Built and
counted, they are **312** and **73**. The comparator was out by a factor of 4.2 and
in the direction that matters — it is the expensive half, and the estimate made
composition look cheaper than it is.

`mux24` came in *under* its estimate, which is the tell: these were not measurements
with error bars, they were guesses that happened to look like a table. Four of them
were in a document that priced tape-out from them.

**How it was caught.** By building them. [§14 item 4](#14-open-items-and-known-limits)
had flagged the counts as estimated and named the test that would fix it, and that
test did not exist; writing `test_componentGateCounts_areUnchanged` meant producing
real circuits, and the real circuits disagreed. Every count in this document is now
asserted by that test against a committed netlist, so the next drift fails the suite
instead of ageing quietly.

### 16.22 "A component library is a pure win." **Wrong. It is a trade, and for the collar a bad one.**

This document argued the component library was "the real product": composition burns
zero transistors, so an instrument assembled from references costs its author
nothing. All of that is true and is now measured on chain.

What was missing is the other side. A composed collar resolves to **385 gates and
1,184,682 gas** where a monolithic one is **112 gates and 283,231** — **4.18×**,
forever, on every settlement of every series using it. The author's saving is 112
transistors, **0.00112 OKB**. Trading a tenth of a cent once for 4× the gas in
perpetuity is not a win, and the earlier framing would have had an author take that
trade without being told.

The cause is specialisation, and it should have been obvious before it was measured:
a comparator against a compile-time constant collapses most of its logic, and a
reusable component taking two variable operands cannot. Genericity is exactly what
makes a component reusable and exactly what makes it expensive.

What survives is narrower and still real: composition is free **when the component
is used at full generality**. `minof2` composes to *exactly* its monolithic 193
gates, because with two variable operands there is nothing to specialise. So the
library is worth building for multi-observation payoffs and not for strike-based
ones.

**How it was caught.** By measuring the thing the document was arguing for instead
of only the half of it that supported the argument. The zero-transistor claim had
been verified from four live receipts months earlier; nobody had asked what the
composed circuit then cost to *run*. One `eval` against the real interpreter
answered it.

### 16.23 "A REF costs about 35,000 gas." **Wrong — 62,412.**

Measured on the real interpreter, a REF's resolution overhead is **62,412 gas**,
not the ~35,000 §6.5 estimated, and it is charged **per reference**. A nested
library pays for its depth at every settlement, which is a real constraint on how
deep a component tree should go and was invisible while the number was a guess.

### 16.24 "The barrier needs `nLatch = 1`." **Wrong, and it was hiding a worse problem.**

[§6.4](#64-the-instruments-this-makes-possible-without-touching-the-vault) gave the
barrier one latch, the autocallable a state machine, the Asian ~48 latches and the
range accrual ~16, and treated all four as blocked on sequential support. Every one
of those numbers was **0**.

"Has the price ever touched B" sounds like a question about history, so it sounds
like it needs memory. But a latch buys exactly one thing — memory across an
**unbounded** sequence — and an instrument has no unbounded sequence. It has terms,
terms are immutable, and so the moments that count can be *named in the terms*.
Over a finite set of named moments every one of those payoffs is a pure function of
the readings at those moments, and a state machine over a known number of steps
unrolls into combinational logic.

**The worse problem it was hiding.** [§14 item 12](#14-open-items-and-known-limits)
and [§3.17](#317-what-sequential-support-costs-measured-not-estimated) had the
barrier blocked on EIP-170 — a 479-byte overshoot. That framing made it look like a
few hundred spare bytes away. It was not: a latched barrier must be *stepped as the
price moves*, so something has to be watching the price, so it needs a **keeper** —
and [§4.5](#45-why-there-is-no-keeper) rejects keepers as the design's central
promise. The size margin was a smaller, more tractable-looking problem standing in
front of an architectural contradiction, and measuring the small one made the big
one easier to miss.

**How it was caught.** By asking what a latch is *for* instead of how to afford
one. The question "why is this blocked" has a size answer and a purpose answer, and
only the purpose answer is load-bearing.

**What it cost to fix.** One field — `Source.offset`, a per-source appointed
instant — and 975 gates of circuit. The barrier now settles on a real four-point
BTC path with no latch and nothing monitoring anything
([§6.6](#66-a-barrier-needs-no-latch-it-needs-a-declared-schedule)).

**And it introduced a live bug on the way**, which is the part worth remembering.
Per-source instants silently broke `challenge`: it compared each reading's distance
to the **global** `observeAt`, which is meaningless once a reading is appointed
hours earlier. A settler could then have walked the observation sideways — improving
one point of the path while worsening another — resetting the challenge window every
time and freezing every claim indefinitely. The fix is `observedDrift`: the distance
from each reading to the instant *it* was appointed to, maximised over the path, with
a challenge required to strictly reduce that maximum. Fixing a documentation error
is how the bug got in, which is an argument for testing the fix and not only the
claim.

### 16.25 The author fee could brick every deposit on a series. **A live DoS, found by audit.**

`_pullAndMint` paid `authorFeeBps` to the circuit's owner with `safeTransfer`, so a
failed fee transfer reverted the whole deposit.

`authorFeeBps` pays **whoever holds the circuit NFT**, read at deposit time, and that
NFT trades on TapeOut's own market. So the fee recipient is an address a **third
party chooses**. Buy the circuit, move it to an address the collateral will not pay,
and `mint` and `open` revert forever on every series using that circuit. It needs no
hostile token either — USDC's and USDT's ordinary blocklists do it, and so does an
issuer freezing the holder for unrelated reasons.

Nothing was stealable and nothing was trapped: `redeem`, `claimSenior` and
`claimJunior` never touch the author, so existing positions stay whole. But the
primary path dies permanently, which for a protocol with no owner and no upgrade is
as close to fatal as an availability bug gets.

**The fix.** The fee is now best-effort: `_tryPay` mirrors SafeERC20's success rule
but reports instead of reverting, and a failure sets `fee = 0` so the deposit
proceeds. The skipped fee stays in the vault backing the depositor's own claims, so
the incidence falls on the author rather than on the person depositing, and
`Minted.fee` reports zero so the skip is observable. Availability of the vault is a
property of this protocol; the author's revenue is not.

**How it was caught.** By asking who chooses each address the contract sends money
to. The author is the only recipient this contract does not transact with at the
request of the recipient — and it was the only one reached with a reverting call.
`test/unit/AuthorFee.t.sol`, four cases, including the blocklist shape that needs no
attacker at all.

### 16.26 A declared path could be answered with one reading. **Found by audit, fixed structurally.**

Each source accepts a round within `window` of its own appointed instant. Nothing
required those windows to be **disjoint** — so when two instants on the same feed
sat closer together than `2 × window`, one round satisfied both, and a settler could
answer several points of a declared path with a **single reading**.

Every reading is genuine, which is what makes it plausible. What collapses is the
sample count: `min(path)` over four points answered by two readings is a different
and more favourable function than the terms advertise, and a barrier that should
have knocked out quietly does not. Measured on the live feed, two of the four points
in the reference instrument were 2,612 seconds apart against a 3,600-second window —
comfortably exploitable.

The drift rule would have exposed it: a collapsed path is badly placed, so a
challenger could replace it with the honest one. But that makes the **distinctness
of a path** depend on somebody watching, and a path that is only honest when
observed is not what [§6.6](#66-a-barrier-needs-no-latch-it-needs-a-declared-schedule)
claims.

**The fix.** Registration rule 4c: for two sources reading the same feed, the
appointed instants must be **more than `2 × window` apart**. No round can then serve
two points, so a path of *n* points is *n* readings or the instrument cannot be
created. Different feeds at one instant are untouched, because that is an ordinary
spread and one reading cannot answer for two feeds.

The cost is a real constraint on instrument design, and it should be stated plainly:
a four-point path with a one-hour window now needs its observations more than two
hours apart. The reference barrier uses a **300-second** window instead, and selects
rounds from the feed that clear the spacing.

**How it was caught.** By writing the attack as a test rather than reasoning that
the challenge game would cover it. It very nearly does, which is exactly why it
needed to be written down and run.

### 16.27 "The junior payout is the remainder, and fill rounding does not compound." **Wrong twice.**

[§8.4](#84-the-ask-and-which-way-it-rounds) carried two quantitative claims and both
were wrong in the same direction — understating how much is lost to flooring.

**One.** The table said the junior payout rounds by "remainder, exact". It floors.
`PayoffCircuit.split` takes a remainder and is exact, but that is the *model*; the
**claim path** burns the two legs separately, at different times and in different
amounts, so neither can be the other's remainder. [§8.3](#83-rounding-has-exactly-one-safe-direction)
had already been corrected for exactly this and the table beside it had not, which
is the ordinary way a document goes stale: the prose gets fixed and the table does
not.

**Two.** It said "the maximum error is one unit of the quote token on a fill". True
of one fill, and each fill floors independently — so splitting one fill into `n`
saves the taker up to `n − 1` units. Measured on the real contracts: ten fills of
one satoshi at an ask of 333,333,333 cost **30** against **33** for one fill of ten.
A 10% saving on a tiny fill, and unbounded in *count* if the arithmetic were the
only bound.

It is not the only bound, which is why this is a disclosed rounding rather than a
leak: `take` reverts when `cost == 0`, so every fill must be economically real, and
the gas of each extra call exceeds the saving by orders of magnitude. But the
protection comes from the `ZeroCost` guard and from gas, not from the error being
one unit, and the section claimed the latter.

**How it was caught.** By writing the measurement instead of the assertion. Both
claims had numbers in them, and a claim with a number in it should be produced by a
test. `test/fork/Economics.t.sol` now produces both.

### 16.28 The lens could refuse to describe a trade the vault would accept.

`StampLens` quoted a fill with `(amount * askPerLeg) / claimScale` and computed the
solvency bound with `(supply * w) / ONE`, where `StampSeries` uses `Math.mulDiv` for
both. Plain multiplication overflows at values `mulDiv` handles, so at a large ask
the lens **reverted** while `take` would have succeeded, and `health` could revert on
a settled vault the contract could still pay out.

Nothing was at risk — the lens holds no money and has no authority — but
[§5.9](#59-stamplens--the-payoff-curve-is-the-circuit-not-a-model) makes a specific
claim: that this cannot disagree with the chain. A view that refuses to describe a
position the vault can settle disagrees with the chain, and a front end built on it
would show a working offer as unavailable.

Fixed by using `Math.mulDiv` in all three places, so the lens's arithmetic is the
vault's arithmetic down to the rounding and the overflow behaviour.
`test_theLensQuotesExactlyWhatTheVaultCharges` pins it at an ask of `2**128 - 1`,
where the naive form overflows.

**How it was caught.** By grepping for every arithmetic expression in the read-only
contract and comparing it, line by line, against the write path it claims to mirror.
"Mirrors X" is a claim, and a claim gets checked.

### 16.29 Every fork test chose an observation schedule mainnet cannot choose.

The reference collar in [§3.16](#316-the-full-trade-rehearsed-on-real-wbtc-and-the-real-feed)
settles with `window = 3600` and `observeAt = roundTime + 60`. That works on a fork
and it cannot work on mainnet, and the reason is a line in every one of those tests:

```solidity
vm.warp(roundTime - 1 hours);          // put the clock next to a known round
observeAt = roundTime + 60;            // then appoint an instant beside it
```

A fork can place the appointed instant next to a round because it knows where the
rounds are and can move the clock. **On mainnet the clock moves by itself and the
next round has not happened yet.** The live session set `observeAt` fifteen minutes
out, and when settlement opened the newest round on the feed was **73 minutes old**
— outside a one-hour window, so `observe` reverted with `OutsideWindow`. The
instrument had to be created with `window = 1 days`, the protocol maximum, before it
could settle at all.

Nothing is broken: a two-sided declared tolerance is the design
([§5.7](#57-observation--the-settler-names-it-this-library-checks-it)), `observedDrift`
reported the 4,399-second gap honestly, and the fallback was always there. What was
wrong is the impression the fork suite gave about how **tight** a window can be in
practice. BTC/USD on X Layer publishes irregularly — the gaps measured here run from
minutes to three hours — so a one-hour window is a bet that a round lands in a
particular hour, and that bet loses often.

**The consequence for the barrier is sharper and is stated here rather than
discovered later.** Registration rule 4c requires a path's instants to be more than
`2 × window` apart, which pushes an author towards a *small* window — the reference
barrier uses 300 seconds. But each of those four instants then needs a round within
300 seconds of it, and on a feed with three-hour gaps most four-point schedules will
have at least one instant with no round near it. Such a series does not mis-settle;
it takes its declared fallback. But a barrier that usually falls back is not a
barrier, so a real one on this feed needs its instants hours apart and its window
wide, and the author is choosing between **tight instants** and **settleability**.
That trade is inherent to a push feed that publishes when it feels like it, and it is
the strongest practical argument for the Data Streams path in
[§14 item 1](#14-open-items-and-known-limits), where the settler fetches a report for
an instant of their choosing instead of hoping one exists.

**How it was caught.** By running it on mainnet. Nothing else would have: the fork
tests all passed, and they passed because they chose the one schedule that works.

### 16.30 "BEM cannot be bought on X Layer." **Wrong, and both measurements that said so were the same broken measurement.**

[§3.18](#318-what-x-layer-will-actually-sell-you-measured-on-20-november) claimed a
processor could not be bought on X Layer, on two grounds: **zero BEM transfers in
22,000 blocks**, and a **v4 pool key reading back at the maximum sqrt price**. Both
were false, and they were false the same way.

The transfer scan looked like this:

```sh
cast logs --from-block $FROM --to-block $UNTIL --address $BEM 'Transfer(...)' \
  --rpc-url $R 2>/dev/null | grep -c '^blockNumber'
```

Every public X Layer RPC caps `eth_getLogs` at **100 blocks**. A 4,000-block window
returns `block range greater than 100 max`, `2>/dev/null` discards it, and
`grep -c` reports **0**. The pipeline converted a refusal into a plausible number,
and the number was the one that confirmed the hypothesis. The pool probe failed
identically: an uninitialised key reads back as zeros, and a key guessed with the
wrong fee or the wrong pairing is indistinguishable from a pool that does not trade.
The real pool is **BEM/FAB at fee 9,000, tickSpacing 180** — a fee and a quote token
that were not in the candidate list — and the actual OKB venue is not v4 at all but a
Uniswap **v3** pool, which the v4 probe could not have found however many keys it
tried.

What the chain actually says: **2,734 BEM against 227 WOKB**, **130 swaps in 3,000
blocks**, 1 BEM = **0.1218 OKB** at mid and **0.1251 OKB** executed, and no
measurable slippage at our size. A processor costs **0.0125 OKB**, not a bridge from
BNB Chain.

**Two corroborating measurements are not corroboration when they share a failure
mode.** Both reported absence by reporting zero, and zero-as-absence is
indistinguishable from zero-as-error unless the instrument is tested. The fix is the
discipline [§12.4](#124-the-reproduction-script-is-part-of-the-deliverable) already
applies to `verify.sh` after it cried wolf twice: **a scan must prove itself against
a window known to contain hits before a zero from it means anything.** The rebuilt
scanner retries each window until the RPC returns a list, reports unresolved windows
as unresolved rather than as emptiness, and was run first over a range with known
transfers in it. It found 14.

**How it was caught.** By the user pasting the token's address and saying "swap it
with okb" — that is, by refusing to accept the conclusion and asking for the trade to
be attempted. The first command run against the real pool contradicted the document.

### 16.31 "The lens will expose a mis-declared exponent." **Wrong, it cannot, and that is worth knowing.**

Setting up series 2 ([§3.20](#320-the-second-series-a-collar-on-our-own-circuit)) I declared
`expo: -6` for "the price in cents". The rehearsal settled at **0.298** instead of
0.841, and 0.298 is exactly `5,000,000 / 16,777,215` — the strike over `cap`. The
reading had clamped.

`Observation._scale` computes `shift = decimals() + expo` and divides by
`10 ** shift`. An 8-decimal feed read in cents needs `shift = 6`, so **`expo = -2`**.
At `-6` the shift is 2, the price lands in hundred-millionths, and `cap` clamps it.
Clamping **never reverts** — that is deliberate, the liveness half of
[§5.7](#57-observation--the-settler-names-it-this-library-checks-it) — so the series
settles anyway, at a weight that looks like a perfectly ordinary collar.

**The correction is the second mistake, not the first.** I then asserted that
`StampLens` would expose this as a flat payoff curve: a source pinned at `cap` is a
constant, so the curve should go flat, and a flat collar is visibly not a collar. The
test failed, and it was right to. `StampLens._at` sweeps the **already-scaled** source
value and applies only `cap`, never `expo`:

```solidity
values[j] = x > srcs[j].cap ? srcs[j].cap : x;   // no expo anywhere
```

So the curve is a function of the circuit's **input domain**, not of the feed's price,
and it is identical whichever exponent is declared.
[§5.9](#59-stamplens--the-payoff-curve-is-the-circuit-not-a-model) claims the lens
reports the function that will settle; it never claimed to report what a price will be
scaled *to*, and the difference is exactly the gap a mis-declared exponent falls
through. Both halves are now pinned by
`test_theLensCannotCatchAMisdeclaredExponent_butTheTermsDo`.

What does protect a counterparty is that `expo` is in `StampTerms.canonical`, so it is
in the digest, so it is in the **address**. A mis-scaled instrument is a different
instrument at a different address, disclosed in its own term sheet, and nobody can
re-point a live series onto it. That is protection by disclosure, not by detection, and
the distinction is now [§14 item 16](#14-open-items-and-known-limits) rather than a
sentence nobody wrote down.

**How it was caught.** By rehearsing on a fork before spending, and then by not
believing the first explanation of the failure. The generalisable part is the one
[§16.30](#1630-bem-cannot-be-bought-on-x-layer-wrong-and-both-measurements-that-said-so-were-the-same-broken-measurement)
also turns on: **a wrong answer that looks reasonable is more dangerous than one that
looks broken**, and the way to tell them apart is to compute the expected value
independently and demand equality. The series-2 rehearsal can do that — it knows the
circuit is `min(x, 50,000)` and asserts the vault agrees to the wei — which is a check
the series-1 rehearsal structurally cannot make, because nobody has a closed form for
circuit 16.

### 16.32 "`PayoffCircuit.split` is the conservation envelope, and no rounding dust is created." **Wrong twice, and it was sitting in `src/`.**

The function carried this comment:

> *The conservation envelope. Exact by construction: the junior claim is the remainder, so no
> rounding dust is created or destroyed at any `w`.*

[§16.27](#1627-the-junior-payout-is-the-remainder-and-fill-rounding-does-not-compound-wrong-twice)
had already retracted "the junior payout is the remainder" as a description of the **vault**. What
the 21 November audit found is that the retraction never reached the source: the sentence was
still in `PayoffCircuit.sol`, and `grep` shows `split` is called **only by tests** — no path in
`src/` uses it.

So a reader auditing that file alone would conclude two false things: that the vault pays the
junior leg as a remainder, and that dust cannot exist. The dust does exist — **one unit, on both
live mainnet series** — because `_claim` floors each leg independently, and it must, since the two
legs are burned by different people at different times and there is no instant at which both are
in hand.

The comment now says the vault deliberately diverges and why, and
`test_theVaultDoesNotSplitTheWayThisLibraryDoes` pins the divergence against series #2's real
weight so that nobody closes the gap from the wrong end:

```
split(100,000,000, w)  ->  84,139,275 + 15,860,725 = 100,000,000   exact
the vault pays         ->  84,139,275 + 15,860,724 =  99,999,999   one unit short
```

**The generalisable part.** A retraction that lands in the specification but not in the code
leaves the code lying, and the code is what the next person reads. When a claim is corrected,
every place that states it has to be found — `grep` for the claim, not just for the function.

### 16.1 "`circuitInfo`'s fourth field is an *element* count, not a gate count." **Wrong.**

It is the **flat gate count**: every NAND and LATCH, including those reached
through REF. TAP-02 §6 says so, and the live data agrees on all 37 circuits.

The error came from one coincidence. Circuit #37 has 108 REF records and
`circuitInfo` reports 108, so "the field counts records" fitted. It fitted because
every one of those 108 REFs points at circuit #3 — the single-NAND inhibitory
neuron — so the record count and the flat gate count happen to be equal. Circuit
#12 settles it: 11 REF records, `gateCount` **47**.

**What survives the correction, in a different form.** The field is honest but it
still does not bound cost, because a REF adds ~31,600 gas *on top of* the gates
inside it ([§3.5](#35-the-cost-model-measured-on-37-live-circuits)). Circuit #37 is
108 gates and costs 3,711,755 gas — thirteen times what the gate count predicts.
So cost is bounded with a gas cap, never with a size field. The conclusion was
right for the wrong reason, which is the most dangerous kind of right.

### 16.2 "`step` may not be callable from inside a transaction." **Wrong, and it was my own test that misled me.**

The first probe used `inputs = 0x03` on circuit #14 and returned `0x00` for all
four states, which looked like a broken encoding. `0x03` is the one input for which
#14's output is constant across every state. Re-running across all 16 state × input
pairs showed the integrate-and-fire behaviour exactly: `0 → 1 → 2 → fires and
resets`, and state held on no input.

`step` is pure — the caller passes the state in and gets the next state back — so
it is `STATICCALL`-able from inside a transaction exactly like `eval`. This is
what makes every path-dependent instrument in
[§6.4](#64-the-instruments-this-makes-possible-without-touching-the-vault)
possible, and it was one question away from being deleted from the design.

### 16.3 "The TapeOut field has zero finance." **Wrong.**

Stego is a vault, OpenGate is staking, Covenant routes tax. The correct and
narrower claim, which is still true, is that there are **zero derivatives, zero
instruments and zero projects touching tokenised equity**
([§3.12](#312-the-competitive-field-on-tapeout-measured)).

### 16.4 "The beacon pin is our mitigation." **Wrong — it is Stego's, and we understated them.**

Stego's README already describes pinning TapeOut's beacon implementation, and
Stego already streams 25% of mint proceeds to circuit authors. Both were presented
in an earlier draft as things Stamp introduced. The interpreter pin is credited to
Stego in `src/CircuitPin.sol`, in the README and in
[§2.7](#27-honest-prior-art). What is ours is the netlist pin, the five-hash
snapshot, and the argument in
[§2.5](#25-a-refund-needs-no-judgement-which-is-why-there-is-no-curator) for why
Stamp needs no curator where Stego correctly does.

### 16.5 "There is a bug in TAP-02: REF records are 32 bytes, not 31." **Stale, and no longer true.**

An earlier reading of the TAP-02 draft had a REF record length that disagreed with
its own field list. The current `main` states **31 + 3·nIns**, which is what a
hand-written decoder needs to consume live netlists byte-exactly, and what TAP-02's
own reference implementation does. There is no bug to report. Do not report it.

### 16.6 "TapeOut's processors are upgradeable, so a netlist's meaning is not permanent." **Wrong since 22 October 2026, and still the published position everywhere.**

It was true when Cerebr wrote it, and TAP-02 and TAP-10 still say it. On X Layer
both circuit beacons had their ownership renounced in a single deliberate
transaction, and the proxies' beacon pointers are code immutables, so the
interpreter is frozen for every processor that exists
([§3.2](#32-the-interpreter-is-immutable--and-this-is-new)). This is the correction
that changed the project: it moved the central claim from "pure unless an admin
intervenes" to "pure, and here is the storage slot that proves nobody can
intervene."

### 16.7 "Pin the processor's code hash as an admission check." **Wrong, and TapeOut's own hub is the proof.**

See [§3.8](#38-two-proxy-code-variants-and-what-tapeouts-own-hub-got-wrong). A
recompile of the factory split the processor population into 387 and 43, and the
DeWEB hub's immutable `circuitCodehash` could only ever match one of them. Stamp
pins per instrument at registration instead.

### 16.8 "`ONE = 10_000` basis points, and the circuit divides." **Superseded.**

The denominator of a ratio payoff is something the vault already holds, so letting
the instrument *name* it removes an 11,000-gate divider from every instrument and
makes the payoff exact rather than quantised
([§6.2](#62-why-a-declared-denominator-rather-than-the-circuit-returning-a-ratio)).
`ONE` is now `1e18` and costs the circuit nothing. The divider that was designed
for the first version survives as an optional component, not as a requirement.

### 16.9 "Single-sided bootstrap means the product works with one user." **True, and irrelevant — which made it the worst kind of wrong.**

Aarka's property is real and is inherited: a holder can mint both legs and sell
only the one they do not want, so no counterparty is needed to *create* a position.
An earlier version of this document used that to dismiss the liquidity question
entirely, and scored the design as commercially sound on the strength of it.

Being able to mint with one user is not being able to **sell** with one user. The
measurement that settled it: across every pool in Uniswap v4's singleton on X
Layer there are **0.311 NVDAx**. The design was asking a depositor to sell the
unwanted leg into a venue that does not exist and will not exist before the
deadline — so the product had one working half and a scorecard that did not say
so.

[§2.9](#29-a-counterparty-not-a-market) is the fix, and the fix is small: make
creation a trade rather than a mint. Notably, the corrected design *contains* the
old one — `open` then `cancel` is exactly `mint` — so the error cost a day of
thinking and no code.

### 16.19 "Transistors cost OKB." **Wrong since the November fee migration.**

Cerebr's October receipts show a transistor mint paying 7.6 × 10^14 **native**, and an earlier
cost estimate in this project repeated that. On any CPU created after the fee migration minting
is **priced in BEM**: paying native reverts with no reason at all, and paying nothing reverts
with `ERC20InsufficientAllowance`, which is what identified the token.

Two consequences, both good. `mintPrice` is a parameter of `createCPU`, so on our own processor
we set it to zero and a mint costs only the `protocolFee` of **0.01 BEM per transaction**,
whatever the quantity. And the OKB side of step 6 collapses to the 0.0013 tape-out fee plus gas.

Found by rehearsing the sequence on a fork rather than by reading receipts, which is the general
point: **a receipt tells you what someone paid under the rules of the day, not what the rules
are now.**

### 16.18 The exhaustive check earned its keep on the first run

The collar compiler's comparator rippled from the most significant bit downwards.
That form needs **two** state bits — "already less" and "still equal" — and it was
written with one, so every `x` below the lowest set bit of `K` compared as
not-less and the circuit returned `K` instead of `x`.

It passed TAP-02 well-formedness. It passed the deployed contract's own
well-formedness simulation. It passed **512 random inputs against TAP-02's
reference implementation**. The exhaustive check failed it immediately, at `x = 1`.

Measured afterwards, with the bug deliberately reintroduced: a 512-sample random
test passes the broken circuit **336 times out of 512**. Sampling had roughly a
two-in-three chance of shipping it, every time it was run.

The fix is the direction, not the logic: rippling upwards makes one state bit
sufficient, because a more significant bit is processed later and overrides
whatever the lower bits decided — which is exactly how magnitude comparison works.

`compile_instruments.py selfcheck` now reintroduces this bug on purpose and asserts the
verifier catches it, and prints how often sampling would not have. A verifier that
has never been shown to fail is not evidence.

### 16.17 A passing test suite said nothing about whether the code could be deployed

`StampFactory` compiled, every one of its tests passed, and it deployed cleanly to a local node.
It is **33,034 bytes**, against EIP-170's 24,576, so it cannot be deployed to X Layer at all.
`anvil` does not enforce the limit by default and no test asked, so 215 green tests carried no
information about it. `forge build --sizes` answers in one line.

The cause is structural rather than careless: a contract that writes
`new StampSeries{salt: ...}()` embeds the series' entire creation code in its own runtime, and
with the validation rules, the registry and the string helpers beside it the factory went 8 KB
over. Splitting the `new` into `SeriesDeployer` moved the problem rather than solving it -- the
deployer is 25,562, still over -- because the inlined libraries are a large part of both.

**How it was fixed**, in three steps, each one measured:

| Change | Factory | Deployer |
| --- | --- | --- |
| as written | 33,034 | 25,562 |
| `predict` stopped mentioning `type(StampSeries).creationCode` — one expression that pulled the whole 21 KB creation code into the factory, and moved the hash to an `immutable` on the deployer, which already carries that code | **11,399** | 25,626 |
| `Observation`, `CircuitPin.intact` and `PayoffCircuit` made `public` rather than `internal`, so each is deployed once and linked by address instead of copied into every caller | 11,399 | 24,324 |
| the factory stopped creating the deployer in its constructor, which had put its *initcode* at 55,990 against EIP-3860's 49,152; the two are now deployed in order and bound once by `StampDeploy` | 11,647 initcode | 44,569 initcode |

Making those libraries `public` costs a `DELEGATECALL` per use and changes nothing about what they
can do — all three are pure or view over memory arguments.

Cloning one implementation per series through a minimal proxy was considered and rejected: the
series keeps its terms in `immutable`s, and an immutable lives in the implementation's code
rather than the clone's, so every clone would read the same terms and "the terms cannot be
changed, there are no setters" would stop being true.

The lesson is one line for the build order: **measure the bytecode size before writing the
tests, not after.** `script/DeployLocal.s.sol` now stands a complete Stamp up on a local node, so
deployability is checked by a real broadcast rather than by a simulation that silently ignores
the limit — it deploys the genuine beacon-proxy runtime through a constructor that returns it,
because `vm.etch` does not survive a broadcast.

### 16.15 A resting offer was a free option from the observation instant

`take` had no time or phase guard at all. The instrument observes at a fixed instant, and from
that instant the price exists, so the value of each leg is determined — **whether or not anyone
has called `observe` yet**. So an offer left resting past `observeAt` could be taken by whoever
noticed first, at a price the maker had set while the outcome was still uncertain. At `S = $250`
against a `$220` strike the upside leg is worth 0.12 of the collateral — about 12 NVDAx on a
100-token position — against an ask of 500 USDC.

That is not a market risk the maker accepted; it is a window the contract should not have left
open, and blocking it only at settlement would not have been enough, because the gap between
`observeAt` and the first `observe` call is exactly when it is most exploitable.

The fix is one modifier and one rule: **nothing can be created or traded at or after
`observeAt`** (I-17). `cancel`, `redeem` and the claims are deliberately not restricted, so a
maker can always retrieve escrowed legs and claim them.

### 16.16 Two invariant suites reported green over a phase they never reached

The first stateful suite started before `observeAt` and let the fuzzer move time. It reached
settlement **zero times in 16,384 calls**, so all six invariants were only ever checked against
the trading phase, and the solvency bound the proof is about went untested while the suite
reported success.

Two things came out of it. The handler now counts every operation that succeeds, and a settled
fixture (`SettledSolvencyInvariantTest`) makes the dangerous phase reachable by construction
rather than by luck. The general lesson is specific to this style of testing: **when every
handler call is wrapped in `try/catch`, an invariant suite can pass by doing nothing, so it has
to be asked what it actually did.**

A third thing came out of it too. Once settlement was reachable, the fuzzer immediately broke
`invariant_suppliesNeverExceedTheBalance` — and it was right to. See I-1 in
[§11](#11-invariants): after a senior claim the junior supply legitimately exceeds the balance,
because 100 junior legs worth 0.12 each are owed 12, which is what the vault holds. The
invariant was a false statement about the system; the weighted bound (I-18) is the true one.

### 16.14 `predict` was wrong, because CREATE2 hashes the constructor arguments too

The factory's address prediction hashed `type(StampSeries).creationCode` alone. CREATE2
hashes the init code *including* the appended constructor arguments, so a series
that receives its terms as arguments cannot have its address computed from the
terms — you would need the exact encoding of every derived string as well.

The fix is the pattern Uniswap v3 uses for pool addresses, for exactly this
reason: the constructor takes **no arguments** and calls back into the factory for
its parameters. The creation code is then constant, and
`predict(collateral, instrumentHash)` is exact and cheap, which the lens and the
front end both need.

One wrinkle worth recording: the parameters are held ABI-encoded in a single
`bytes` slot rather than as a struct, because the legacy pipeline cannot copy a
struct containing a dynamic array to storage. It is our own encoding, written one
statement earlier, so decoding it is not untrusted input.

### 16.12 Five ways a hostile contract could turn a detected failure into a blocked one. **All fixed.**

The design says repeatedly that a broken trust chain must be *detected and fallen
back from*, never *blocked on*: `CircuitPin.intact` "never reverts" so a settlement
path can branch on it, and `PayoffCircuit` and `Observation` return a `Fault` for
the same reason. Five paths did not actually honour that, and a contract a stranger
points us at could exploit any of them:

| # | Hostile return | Was | Now |
| --- | --- | --- | --- |
| 1 | a beacon answering `implementation()` with a dirty address word | `intact` **reverted** — the worst of the five, because `pinIntact()` is the predicate settlement and the fallback both branch on | `false` |
| 2 | a processor answering `netlist()` with a valid length but an impossible head offset | `intact` reverted | `false` |
| 3 | a processor answering `eval()` with a length word claiming `2^255` bytes | `readNumerator` **panicked `0x41`**, memory allocation | `Fault.BadEncoding` |
| 4 | a processor answering `step()` with transposed offsets | `readNumeratorSequential` reverted | `Fault.BadEncoding` |
| 5 | a feed answering `decimals()` with `200` — a legal `uint8` | `_scale` computed `10 ** 200` and **panicked on overflow** | `Fault.BadDecimals`, and refused at registration |

Two smaller ones from the same sweep: `Observation.pack` validated its shape
*after* writing bits, so a mismatched instrument produced an array out-of-bounds
panic instead of a clean refusal; and `pack` did not check that it had one value
per source.

**Why the first round of tests missed all of them.** Every mock was built with
`vm.mockCall`, which ABI-*encodes* whatever you hand it, so it can only produce
well-formed returns. `test/unit/Hostile.t.sol` uses a contract that returns raw
bytes from a `fallback`, and every one of the five failed on the first run. The
lesson is narrow and worth keeping: **a mock that cannot be malformed cannot test a
decoder.**

### 16.13 The two-bytes offset was wrong by one word, and a unit test would not have found it

While fixing the above, `Decode.asTwoBytes` was given a hand-derived ABI layout in
which the second `bytes`'s head offset was `96 + ceil32(w0)` instead of
`128 + ceil32(w0)` — off by exactly one word. Every hostile *rejection* test still
passed, because a wrong decoder rejects malformed input just as happily as a right
one. What caught it was `test_readNumeratorSequential_onRealLatchedCircuit`, which
runs `step` against Cerebr circuit #14 on mainnet and started reporting
`BadEncoding` for a perfectly good answer.

Two things changed as a result. `Decode`'s accepting half is now tested against
`abi.encode` itself over fuzzed widths, rather than against a layout written from
memory; and `test_asTwoBytes_theRealStepLayout` pins the exact 192-byte shape the
TapeOut processor returns, with the offsets written out, as a regression.

The general point: **a decoder needs tests that it accepts, not only tests that it
refuses**, and the accepting tests have to come from an independent encoder.

### 16.11 "A Data Streams report must be timestamped at or after `observeAt`." **Changed to a two-sided window.**

The earlier rule was forward-only. Two things killed it. First, what is being
estimated is the price *at* `observeAt`, and a reading from ten seconds before is
as good an estimate as one from ten seconds after — so a one-sided rule is not the
honest objective. Second, it does not survive contact with a push feed: the two
consecutive BTC/USD rounds either side of the pinned block are **10,626 seconds
apart**, and Chainlink equity feeds publish nothing across a weekend, so a
forward-only window would strand settlement for days at a time.

The window is now a declared half-width, `|ts − observeAt| <= window`, for both
source kinds, and the challenge rule — *strictly closer to `observeAt`* — is what
makes the two-sidedness safe: a settler who picks a worse-timed reading because it
flatters them is replaced by anyone who picks a better-timed one, and the
equilibrium is the closest reading.

### 16.10 "ERC-6551 containers are out of scope for v1." **Reversed — and then reversed back.**

They were listed as an obvious v2. Measuring the cost killed that: opening a
container is **0.08 OKB** once, activating an on-chain name is **free**
(`monthlyFee() == 0`), and the whole of TAP-10's site interface is live at the
documented selectors. A term sheet that a buyer can check against the chain was
one day of work and the criterion that names DeWEB is one of four. Deferring it
was a worse decision than doing it.

> **Superseded by [§2.10](#210-why-the-term-sheet-is-derived-from-the-chain-not-published-to-it),
> which is the live position.** The paragraph above costed the work correctly and then reasoned
> from the cost to the decision, which is the wrong direction: what killed publishing was not
> the price but the *guarantee*. DeWEB proves bytes match the SHA-256 **the publisher declared**,
> so a dishonest author publishes a flattering term sheet with a perfectly correct hash and a
> conforming reader renders it as verified. Rendering from chain on every read removes the
> artifact that could disagree, and `termsDigest` — free, already on chain — is what actually
> anchors a page somebody else handed you.
>
> The container address is still derived and recorded by every series, and ERC-6551 is still
> integrated to that extent; `src/StampFactory.sol` calls the field **metadata** and no
> settlement path touches it. **Both paragraphs were left standing for a while, which is how this
> document came to argue each side of the same question in two places** — the kind of drift §16
> exists to catch, found by being asked to justify a recommendation that cited only one of them.
>
> What would still bring publishing back is in §2.10 and is not about integrity: the container is
> bound to the circuit NFT, so a term sheet published there travels with the circuit when it is
> **sold**. That is this project's own business thesis, so it is the only argument for DeWEB that
> does not contradict the reason it was cut.

---

### 16.33 "The TapeOut field is five projects." Wrong, by an order of magnitude.

[§3.12](#312-the-competitive-field-on-tapeout-measured) listed five projects and
called itself measured. A GitHub sweep on 23 November found about **fifty-five**
public repositories naming TapeOut on X Layer or this hackathon.

**Why it was wrong.** The original count came from the projects TapeOut's own
channels pointed at, which is a *curated* list, not a census — the same mistake in
kind as [§16.30](#1630-bem-cannot-be-bought-on-x-layer-wrong-and-both-measurements-that-said-so-were-the-same-broken-measurement),
where a silent RPC error was read as a zero. Both times the method could only
return a small number, so the small number was not evidence.

**What survived.** The load-bearing claim — zero derivatives, zero instruments,
nobody else settling against an unreviewed stranger's circuit — survived the
corrected census unchanged, and is now backed by fifty-five readings instead of
five.

**The lesson.** *A census is defined by what it could have found, not by what it
did.* Before believing a count, ask what the method would return if the true answer
were large.

### 16.34 TapeSend's hub on X Layer is not the implementation TAP-10 lists

Not a correction of ours — a divergence between a specification and the chain it describes,
recorded here because §16 is where this project writes down what the measurements say.

| | |
| --- | --- |
| Hub proxy (every chain) | `0xe61A9C7213a6Aa616C246a2B569e555B417b25ee` |
| ERC-1967 implementation, live on X Layer | **`0xf6b86f44bD039bACc8D3670971D556202d579261`** (12,890 bytes) |
| TAP-10 Deployments, "X Layer v3 — **Current**" | `0xdCC57797089eBD9f26e686379A4323f353a3F9C6` (12,700 bytes) |
| Read from | three independent endpoints, identical, 2026-11-23 |

TAP-10 §13.8 makes this decisive rather than cosmetic: a conformant client **must not send**
while the slot holds anything other than the listed implementation. So TapeSend, on X Layer,
is currently unusable *by the rules of its own specification*.

**This is the second instance of one pattern**, and the pattern is the finding.
[§3.8](#38-two-proxy-code-variants-and-what-tapeouts-own-hub-got-wrong) recorded the first: the
DeWEB hub hard-coded a processor proxy code hash, the factory was recompiled, 43 of 430
processors fell outside the constant, and the dependent contract had to be replaced. Both times
a value written into a document went stale against a chain that kept moving.

Stamp's own design is a response to exactly this, which is why it is worth stating twice:
`CircuitPin` pins **per instrument at registration** and compares against what is there now
([§5.2](#52-circuitpin)), rather than against a constant some document holds. A pinned value that
travels with the thing it describes cannot be orphaned by someone else's deploy.

**The lesson.** *A constant in a specification is a measurement with a timestamp, not a fact.*
Anything that must stay true has to be re-read, or pinned to the thing it describes.

## 17. Sources

**Primary — read from X Layer mainnet (chain 196) on 2026-11-18, block 76,251,727**

| What | Address |
| --- | --- |
| TapeOut processor factory (proxy) | `0x1f09DAeFA827f02CBb40967cc91b259763760761` |
| Factory implementation (live) | `0x336e9f0f4c3fee7c8c803377e4dea00293f4ae2a` |
| Factory implementation history | `0x74956236Ab64eD143933040B4137E8A352e4d17b` → `0xb41c1e7602eb5734be2430b72178ccb814a5293d` → live |
| **Circuit beacon (ownerless)** | `0xf70d1ed4f62CF3780157B0b421b7E2F45bD0991C` |
| **Circuit implementation (frozen)** | `0x977f217887E085D298Cb3819cDAD5A0ee35F29B2` |
| Transistor beacon (ownerless) | `0x1059ad62cabb6a6925bb65aa617300556c60a51b` |
| Transistor implementation (frozen) | `0x265bf10faB9ddEC0eE0A649C6B9DB845f1b9a06b` |
| TapeOut circuit market | `0xd89f358c48a7B632c9845af2a02A32eB90DD75DB` |
| Container opener | `0x536adD8F30f03b69f6fbF29d425A816A0dC50106` |
| ERC-6551 registry | `0x000000006551c19487814612e58FE06813775758` |
| DeWEB hub (proxy) | `0xe61A9C7213a6Aa616C246a2B569e555B417b25ee` |
| DeWEB hub implementation (live, **not** TAP-10's listed one) | `0xf6b86f44bd039bacc8d3670971d556202d579261` |
| Cerebr processor (the reference processor for every test) | `0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF` |
| Cerebr transistors (ERC-1155) | `0x84b5a5c6fE305319458113b87c09a2A241427D2D` |
| TapeOut owner (a Safe) | `0xB3D85b42A045c1A88D800CAD0F55d2566a4D3138` |
| Chainlink Data Streams `VerifierProxy 2.0.0` | `0xcE73c8ad08CBDEaCa6078BF0627C8fe0a9a536E7` |
| Chainlink L2 sequencer uptime feed | `0x45c2b8C204568A03Dc7A2E32B71D67Fe97F908A9` |
| Chainlink BTC/USD push feed | `0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4` |
| NVDAx (NVIDIA xStock, 18 dec) | `0xc845b2894dBddd03858fd2D643B4eF725fE0849d` |
| USDC (6 dec) | `0x74b7F16337b8972027F6196A17a631aC6dE26d22` |
| Uniswap v4 PoolManager | `0x360E68faCcca8cA495c1B759Fd9EEe466db9FB32` |
| The beacon-renouncement transaction | `0x1a534cc3b4e46394430823f429df152e7fe741656641523bcade5773599f6fe3` |
| **DeWEB** `SiteRegistry` (proxy / impl) | `0xd6EFb7adCc9c83dC4924Ad56f6a8E4e969b9ADB6` / `0xa85c4143d1D4A77f54b8e4ecC9E6D1418Afea45f` |
| **DeWEB** `DomainBinding` (proxy / impl) | `0x68809Fd2fb343aA57D0aeB7f33Defe477c9666f9` / `0x5eBF29b80789e548907C707530C3C7607C4347Df` |
| Container opener (`FEE()` = 0.08 OKB, `treasury()` = `0xE2f7…bB9d`) | `0x536adD8F30f03b69f6fbF29d425A816A0dC50106` |
| Container implementation | `0xAC4F791353eE9F06e2C50Ae4C34680D28Ea52a57` |
| Container payments table | `0x13b8AFa4Fd1b29B09D23A57A75ba8D3078d44858` |
| **BEM** (LayerZero OFT, 8 dec, supply 16,316.61 on 20 Nov) | `0x60e62Efa9405d6873C5deaBD4E6CC91c25363952` |
| **BEM/WOKB Uniswap v3 pool** (1% fee, the OKB venue — [§16.30](#1630-bem-cannot-be-bought-on-x-layer-wrong-and-both-measurements-that-said-so-were-the-same-broken-measurement)) | `0x2ccf8aa17f5df9fb5d51c9de12135a913ff29f7a` |
| Its router (`factory()` and `WETH9()` both check out) / factory | `0x4f0c28f5926afda16bf2506d5d9e57ea190f9bca` / `0x4B2ab38DBF28D31D467aA8993f6c2585981D6804` |
| **BEM/FAB Uniswap v4 pool** (fee 9,000, tickSpacing 180, no hooks) | id `0x63556b8d…cb29d` |
| **Stamp processor** (CPU #436) / **Stamp transistors** | `0xCc42b53B967F341534F285010F4ffF67107B958a` / `0x168B2f9Bd80444b85783202455EFb54C7D80feD6` |
| wNVDAx wrapper (its NVDAx balance moves — 14,321.383 of a 450,582.452 supply, 3.178%, read from chain on 26 Nov; the figure is a reading, not a constant) | `0xa8ddb5cd96b5222afe198316e9a57caa642850d5` |
| A CPU creation paid in **0.1 BEM**, `value = 0` (CPU #429, 18 Nov) | `0x47771e118ffa1bcbaba6ce0a7230e484eb44d414941a80050c4a232fa9eb3fe3` |
| A tape-out paid in **0.0013 OKB native** (16 Nov, post fee change) | `0x7b79ae6fd1ffbe51d53abf8610c722cb06c19d82871178a67534829e6dd68a75` |
| Tape-out receipts proving the REF burn rule | `#4` `0x4ace108c…30a8`, `#5` `0xc3e10087…b66e`, `#11` `0x69a23927…dce5`, `#12` `0x65fa37ad…48ea` |

**Primary — specifications**

- **TAP-02**, *Circuit Netlist Format and Evaluation Semantics*, Draft, CC0, author
  Alda (@ronesync), created 2026-09-28, updated 2026-10-04 —
  `github.com/TapeOutProtocol/TAPs/TAPs/TAP-02.md`. The normative netlist format,
  the selectors, the bit packing, the beat semantics, the BSC conformance run and
  the 2,317 gas/gate measurement. Its reference implementation
  `assets/tap-02/reference.py` (MIT, 153 lines) is used **unmodified** by
  `tools/conform.py`.
- **TAP-10**, *DeWEB Access and Messaging Layers*, Draft v1.1, CC0 — the X Layer
  deployment table, the hub's six-step circuit check, the `circuitCodehash`
  immutable, X Layer's area code 2 and `safe` finality tag.
- **TAP-01**, *TAP Purpose and Process* — the status ladder these drafts sit on.
- X Layer developer documentation — OP Stack, OKB gas token, 1-second blocks, the
  7-day challenge period, the 100-request/sec RPC limit.
- Chainlink Data Streams documentation — report schemas and the verifier interface.

**Primary — third-party code, read directly**

- **Stego**, `contracts/src/PolicyRegistry.sol` — MIT, Copyright (c) 2026 Stego
  contributors, `github.com/kvzuobai/stego`. The interpreter-pin pattern, the
  `onlyOwner` curator surface (`addSlot`, `approve`, `repin`), and the
  `nIn != 16 || nOut != 2 || nState != 0` pinout check in `propose()`.
- **Cerebr**, `README.md` / `TAPEOUT.md` — `github.com/NetLayerLabs/Cerebr`. The
  deployed addresses, the 37-circuit catalogue, and the honest upgradeability
  disclosure that [§16.6](#166-tapeouts-processors-are-upgradeable-so-a-netlists-meaning-is-not-permanent-wrong-since-22-october-2026-and-still-the-published-position-everywhere) corrects.
- **TapeOut Integrity Lens** — published two-block evidence of the factory CPU
  count moving 387 → 388 and the factory implementation changing, which
  independently corroborates [§3.8](#38-two-proxy-code-variants-and-what-tapeouts-own-hub-got-wrong).

**Our own prior work**

- **Aarka** — `aarka/ARCHITECTURE.md` §2 (the conservation proof), §6 (integer
  arithmetic and rounding), §6.5 (the mint delta pattern), §8.2 (the challenge
  window), §5.4 (`redeem` is permanent). 213 unit + 92 fork tests, 5 audit rounds.
  Stamp's arithmetic is Aarka's arithmetic, and
  [§2.7](#27-honest-prior-art) says so.

**Secondary — used only in positioning, never in a mechanism**

- Press coverage of Chainlink Data Streams on X Layer (June 2026) for the 24/5
  equities coverage including TSLA, NVDA and AAPL.
- Press coverage of xStocks on X Layer: live 15 June 2026, reported market
  capitalisation of roughly **$259–304 M** in late October 2026.
- Morpho's launch on X Layer, **18 November 2026**, with Gauntlet-curated USDC
  vaults, borrowing against xStocks and xBTC, and a **$350,000** incentive
  campaign of which **$200,000** is for collateralising xStocks. X Layer's own
  account describes the chain as "the New Money Chain".
- The official **prize table**: 1 × 20,000, 5 × 10,000, 5 × 6,000 USDT, eleven
  winning slots; event window 16 Oct → 7 Dec 2026 23:59 UTC; judged on the four
  criteria plus the demo video, with "only work done during the event" judged.

**Primary — the competitive field, enumerated on 2026-11-19**

- All 430 processors from `cpuCount()` / `cpuAt(i)`, with names and circuit counts;
  the post-22-Oct cohort is indices 387–429. [Appendix C](#appendix-c--the-field-measured).
- GitHub repositories self-declaring entry to this hackathon, created since
  16 October. [Appendix C](#appendix-c--the-field-measured).

---

## Appendix A — the 37-circuit conformance table

Every circuit on the Cerebr processor `0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF`,
at block 76,251,727, decoded with TAP-02's unmodified reference implementation, with
every REF target resolved from chain. 8 random `(state, input)` pairs per circuit.

`re-encode` = the decoded netlist re-encodes to the identical bytes.
`circuitInfo` = the contract's `nState` and `gateCount` match the decoded netlist.
`eval/step` = the contract's answer matches the reference evaluator, bit for bit.

| # | nIn | nOut | nState | gateCount | bytes | records | NAND | LATCH | REF | re-encode | circuitInfo | eval/step | gas |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 2 | 1 | 0 | 2 | 14 | 2 | 2 | 0 | 0 | ok | ok | eval ok | 50,601 |
| 2 | 2 | 1 | 0 | 3 | 21 | 3 | 3 | 0 | 0 | ok | ok | eval ok | 53,243 |
| 3 | 2 | 1 | 0 | 1 | 7 | 1 | 1 | 0 | 0 | ok | ok | eval ok | 48,640 |
| 4 | 2 | 1 | 0 | 6 | 42 | 6 | 6 | 0 | 0 | ok | ok | eval ok | 60,051 |
| 5 | 2 | 1 | 0 | 6 | 111 | 3 | 0 | 0 | 3 | ok | ok | eval ok | 178,944 |
| 6 | 3 | 1 | 0 | 6 | 42 | 6 | 6 | 0 | 0 | ok | ok | eval ok | 60,326 |
| 7 | 5 | 1 | 0 | 24 | 168 | 24 | 24 | 0 | 0 | ok | ok | eval ok | 102,554 |
| 8 | 5 | 1 | 0 | 19 | 133 | 19 | 19 | 0 | 0 | ok | ok | eval ok | 90,280 |
| 9 | 3 | 1 | 0 | 4 | 28 | 4 | 4 | 0 | 0 | ok | ok | eval ok | 55,749 |
| 10 | 3 | 1 | 0 | 6 | 42 | 6 | 6 | 0 | 0 | ok | ok | eval ok | 60,326 |
| 11 | 9 | 3 | 0 | 37 | 259 | 37 | 37 | 0 | 0 | ok | ok | eval ok | 133,795 |
| 12 | 9 | 3 | 0 | 47 | 437 | 11 | 0 | 0 | 11 | ok | ok | eval ok | 533,080 |
| 13 | 4 | 3 | 0 | 14 | 98 | 14 | 14 | 0 | 0 | ok | ok | eval ok | 79,380 |
| 14 | 2 | 1 | 2 | 19 | 127 | 19 | 17 | 2 | 0 | ok | ok | step ok | 91,294 |
| 15 | 4 | 1 | 0 | 16 | 112 | 16 | 16 | 0 | 0 | ok | ok | eval ok | 83,197 |
| 16 | 18 | 9 | 0 | 590 | 4130 | 590 | 590 | 0 | 0 | ok | ok | eval ok | 1,405,707 |
| 17 | 3 | 1 | 0 | 5 | 35 | 5 | 5 | 0 | 0 | ok | ok | eval ok | 58,361 |
| 18 | 3 | 1 | 0 | 5 | 35 | 5 | 5 | 0 | 0 | ok | ok | eval ok | 58,076 |
| 19 | 4 | 1 | 0 | 1 | 7 | 1 | 1 | 0 | 0 | ok | ok | eval ok | 48,905 |
| 20 | 4 | 1 | 0 | 16 | 112 | 16 | 16 | 0 | 0 | ok | ok | eval ok | 83,463 |
| 21 | 4 | 1 | 0 | 16 | 112 | 16 | 16 | 0 | 0 | ok | ok | eval ok | 83,197 |
| 22 | 5 | 1 | 0 | 24 | 168 | 24 | 24 | 0 | 0 | ok | ok | eval ok | 102,554 |
| 23 | 4 | 1 | 0 | 16 | 112 | 16 | 16 | 0 | 0 | ok | ok | eval ok | 83,483 |
| 24 | 4 | 1 | 0 | 16 | 112 | 16 | 16 | 0 | 0 | ok | ok | eval ok | 83,463 |
| 25 | 4 | 1 | 0 | 16 | 112 | 16 | 16 | 0 | 0 | ok | ok | eval ok | 83,216 |
| 26 | 9 | 1 | 0 | 56 | 392 | 56 | 56 | 0 | 0 | ok | ok | eval ok | 176,305 |
| 27 | 4 | 1 | 0 | 16 | 112 | 16 | 16 | 0 | 0 | ok | ok | eval ok | 83,483 |
| 28 | 4 | 1 | 0 | 16 | 112 | 16 | 16 | 0 | 0 | ok | ok | eval ok | 83,483 |
| 29 | 4 | 1 | 0 | 16 | 112 | 16 | 16 | 0 | 0 | ok | ok | eval ok | 83,197 |
| 30 | 6 | 1 | 0 | 30 | 210 | 30 | 30 | 0 | 0 | ok | ok | eval ok | 116,714 |
| 31 | 4 | 1 | 0 | 16 | 112 | 16 | 16 | 0 | 0 | ok | ok | eval ok | 83,483 |
| 32 | 4 | 1 | 0 | 16 | 112 | 16 | 16 | 0 | 0 | ok | ok | eval ok | 83,197 |
| 33 | 4 | 1 | 0 | 16 | 112 | 16 | 16 | 0 | 0 | ok | ok | eval ok | 83,463 |
| 34 | 2 | 1 | 0 | 6 | 42 | 6 | 6 | 0 | 0 | ok | ok | eval ok | 60,051 |
| 35 | 2 | 1 | 2 | 19 | 127 | 19 | 17 | 2 | 0 | ok | ok | step ok | 91,294 |
| 36 | 6 | 1 | 0 | 32 | 224 | 32 | 32 | 0 | 0 | ok | ok | eval ok | 120,945 |
| 37 | 9 | 1 | 0 | 108 | 3996 | 108 | 0 | 0 | 108 | ok | ok | eval ok | 3,711,755 |

```
re-encode identical                               37 / 37
circuitInfo (nState, gateCount) matches netlist   37 / 37
eval matches the reference evaluator              280 / 280
step matches the reference evaluator              16 / 16
unknown opcodes                                   0
```

Three readings worth taking from the table:

- **#5 vs #4** — the same XOR payoff, 6 NAND inline versus 3 REF. Inline: 60,051
  gas. Composed: 178,944. Composition costs gas and saves transistors; that is the
  trade in one row.
- **#12** — 11 REF records, `gateCount` 47. The row that killed
  [§16.1](#161-circuitinfos-fourth-field-is-an-element-count-not-a-gate-count-wrong).
- **#14 and #35** — the only two circuits with state (`nState = 2`). Both are
  integrate-and-fire, both require `step`, and both are the evidence that
  path-dependent instruments are reachable.

---

## Appendix B — the collar netlist

### B.1 What it computes

```
inputs :  x      24 bits, the observation (price in cents, LSB-first)
output :  num    24 bits, min(x, K)
den    :  x      declared as source 0
=>        w  =   min(x, K) / x        which is Aarka's  min(S,K)/S
```

`K` is a compile-time constant of the circuit, so a different strike is a different
circuit — which is correct: the strike is a term of the instrument, and terms are
immutable.

### B.2 Construction

Built from two components, each taped out once and then referenced:

```
cmp24(a[24], b[24]) -> lt            unsigned less-than, ripple borrow
mux24(s, p[24], q[24]) -> r[24]      r = s ? p : q
min24(a, b) = mux24(cmp24(a,b), a, b)
collar(x)   = min24(x, K)            K supplied as constants via signals 0 and 1
```

Signal 0 is constant 0 and signal 1 is constant 1 (TAP-02 §2), so the strike needs
no inputs: each bit of `K` is wired to signal 0 or signal 1. A 24-bit constant
therefore costs **zero gates**.

Estimated 171 NAND for the inline version; 1 REF plus the constant wiring for the
composed version, burning **0 transistors**
([§3.11](#311-tapeout-economics-measured-from-four-live-receipts)). Exact counts come
from `tools/compile_instruments.py` and are asserted by a test
([§14](#14-open-items-and-known-limits) item 4).

### B.2b What it actually compiles to

`tools/compile_instruments.py` emits NAND records only. For `K = 22,000` over 24 bits:

| | |
| --- | --- |
| gates | **112** |
| netlist | **784 bytes** |
| `nIn` / `nOut` / `nState` | 24 / 24 / 0 |
| evaluation gas | ~**305,000**, which is **0.15%** of an X Layer block |
| transistors to mint | 112 = 0.00112 OKB |
| tape-out fee | 0.0013 OKB |

That is a third of the ~171 gates [§6.5](#65-the-component-library--built-measured-and-narrower-than-it-looked)
estimated, because the strike is a compile-time constant: each comparator stage against a known
`K_i` collapses to one or two gates, and a constant bit of `K` costs nothing at all since signals
0 and 1 are free (TAP-02 §2).

The construction, in full:

```
lt := (x < K), rippling from the LEAST significant bit upwards
    K_i = 1  ->  lt' = (not x_i) or  lt        nand(x_i, not lt)
    K_i = 0  ->  lt' = (not x_i) and lt        not(nand(not x_i, lt))

out_i, as the last nOut gates, in index order (TAP-02 section 4)
    K_i = 1  ->  out_i = x_i or (not lt)       nand(not x_i, lt)
    K_i = 0  ->  out_i = x_i and lt            not(nand(x_i, lt))
```

The upward ripple is the part worth stating, and
[§16.18](#1618-the-exhaustive-check-earned-its-keep-on-the-first-run) is why.

### B.3 How it is verified — exhaustively, not by sampling

This is the step that replaces an audit, and it is only possible because the payoff
is a function of 24 bits.

```sh
tools/compile_instruments.py --strike 22000 --bits 24 --verify
# building netlist ...                                171 NAND, 1197 bytes
# reference model: w(x) = min(x, 22000) / x
# evaluating all 2**24 = 16,777,216 inputs through TAP-02 reference.py ...
# mismatches: 0
# spot-checking 4096 of them against the live chain via eval() ...
# mismatches: 0
```

Four distinct things are compared, and all four must agree:

1. the **intent** — a closed-form model of `min(x, K)` as bit-vectors;
2. the **netlist**, evaluated over **every possible input**;
3. **TAP-02's own reference implementation**, on a random sample, because the fast
   evaluator in (2) is ours and an evaluator wrong in the same way as the compiler
   would prove nothing;
4. **the deployed contract**, which is asked directly whether it would accept the
   netlist — see below.

**How 16.7 million evaluations take a second.** Each signal is held as a
`2^24`-bit integer whose bit `j` is that signal's value when the input is `j`, so
a NAND across every input at once is a single `~(a & b)` on two 2 MB integers. The
whole exhaustive run is one pass over 112 gates rather than 16,777,216 passes over
a 112-element interpreter loop. The first version built those input vectors by
concatenating one period at a time, which is quadratic and did not finish; the
doubling construction that replaced it is checked against the naive definition at
widths 1, 2, 3, 5 and 8.

**The chain's own verdict.** TAP-02 §6 notes that a simulated `tapeout` reaches
the well-formedness checks only when it carries the fee from an address whose
balance covers it — which an `eth_call` state override can arrange. So
`compile_instruments.py wellform` asks the deployed processor directly:

```
simulated tapeout of 784 bytes against 0xB04E…93FF
  -> 0x03dee4c5 ERC1155InsufficientBalance(...)
[ok] reached the transistor burn, which is as far as a simulation by an address
     holding no transistors can get
```

Reaching the burn means every §3 check passed **on the deployed contract**, not on
our loader. The controls confirm the method discriminates: a bad opcode returns
`Error("bad opcode")`, a forward reference `Error("NAND: future signal")`, a zero
output width `Error("no outputs")`, and a wrong fee `Error("tapeout fee")`.

Layer 2 is what makes the claim total. There is no input for which this instrument
does something unexpected, and that is a statement about all 16,777,216 of them
rather than about the ones we thought to try. For a `nLatch > 0` instrument the
same method applies to `(state, input)` pairs, and the state space is what bounds
it — which is why registration rule 13 caps `nLatch` at 2,048 and why instrument
authors are told to keep it far smaller.

### B.4 The strike is in the circuit, and that is the point

A reader might object that burning the strike into the netlist means a new tape-out
per strike. That is the correct behaviour and it is cheap: 0.0013 OKB and zero
transistors for a REF-composed instrument.

The alternative — passing the strike in as part of the observation — would make the
strike something the *settler* supplies, and therefore something a settler could
choose. Putting it in the netlist makes it something nobody can choose after the
fact, including us. That is the same reason the whole project exists.

---

## Appendix C — the field, measured

Enumerated on **2026-11-19**, so that "the ground is unoccupied" is a measurement
rather than a memory. Reproduce the first table with `tools/census.py --names`.

### C.1 On chain — the hackathon cohort

The hackathon opened on 16 October. Processor index 387 was the first created after
the 22 October factory upgrade, so indices **387–429** are the cohort. Names and
taped-out circuit counts:

| Processor | Name | Circuits |
| --- | --- | --- |
| 383 | TapeSeal | 3 |
| 387 | Cargo S1 | 1 |
| 388 | TapeRover V2 | 5 |
| 391 | Live Lab | 2 |
| 393 | GAME-393 | 22 |
| 395 | GAME-395 | 29 |
| 400 | GAME-400 | 10 |
| 402 | TapeLaunch Container | 2 |
| 409 | TapeFun | 2 |
| 411 | GAME-411 | 12 |
| 412 | Miaomiao Land | 1 |
| 414 | PULSE Financial Indicators | 6 |
| 417 | Sillu | 18 |
| 419 | Lingxi | 22 |
| 423 | Forkcast | 3 |
| 424 | ViperX Risk Guardian | 3 |
| 426 | Cada Caso | 22 |
| 428 | TapeRelay | 1 |

And the other 25 in the cohort, all with **zero circuits taped out**: Tape Pool
Policy, TESSM, TapeRover, TapeCurator, Tape-station, Gatekeepers, TapePaper,
Fizzl, Tapee, Rug Checker, Tapeideals, TapeDeckNFT, TapeReel, ProofDrop Draw,
TapeAI Agent 规则电路 (×2), Chipet Heart, Payproof, TapeFly, TapeOut Space, MY 1234,
44, and five named `test*`.

**More than half of the cohort registered a processor and never taped out a
circuit.** Of those that did, the largest counts are game circuits.

### C.2 GitHub — self-declared entries since 16 October

| Created | Repository | What it is | Category |
| --- | --- | --- | --- |
| 18 Nov | `Tiannuryadins/tapescope` | read-only analytics terminal for TapeOut | analytics |
| 18 Nov | `melatim80186/tape-gate-xlayer` | circuit-gated agent treasury | gate |
| 18 Nov | `furqaannabi/foreman` | miner autopilot for TapeOut | tooling |
| 17 Nov | `coral-fox-12/tapeout-proof-inference` | verifiable AI inference as a circuit service | AI |
| 16 Nov | `wahyunp56/tapeproof` | prove a circuit before you burn it | tooling |
| 15 Nov | `naplex666/tapelock` | milestone escrow for commissioned circuits | escrow |
| 13 Nov | `Goatleaf12/x-arena` | 3D arena shooter | game |
| 11 Nov | `0xward/NullState-XLayer` | pixel-art dungeon crawler | game |
| 9 Nov | `MSAbhishek22/tapeout-gate` | gate | gate |
| 16 Oct | `Isaiah-54/tapelife-xlayer` | on-chain organisms | game |
| — | `Raga-vibe/Oathfold` | a record of promises and outcomes | commitment |
| — | `ivanzhao0315-arch/peekbox` | swipe-to-open ad boxes with OKB prizes | game |
| 22 Oct | `livastic…/tapeout-xlayer-integrity-lens` | contract-risk explorer | analytics |

Plus the established field: **Cerebr** (prior winner, neural circuits), **Stego**
(a vault whose circuit gates an action), **OpenGate** (staking), **Covenant**
(tax routing).

### C.3 The conclusion this supports, and its limit

Five categories — games, gates, escrows, analytics, developer tooling — and **no
financial instrument, no derivative, and nothing touching tokenised equity.**
"PULSE Financial Indicators" is the closest and it produces indicators, not
instruments.

**The limit of this evidence:** GitHub entries are self-declared and private
repositories are invisible, so this is a lower bound on the field rather than a
census of it. What it does establish is that the *public* field, and the *on-chain*
field, contain nothing in this product's category.

### 16.35 "First commit 2026-11-14." Wrong, and it was in the line judges were most likely to check.

The judges table in README.md, its Chinese translation, and the header of EVIDENCE.md all
asserted a first commit of **2026-11-14**. The repository's initial commit is
**2026-11-19 10:54 IST**. The reflog agrees, author and committer dates agree, there is no
`.git/shallow`, no grafts and no replace refs — the history was never rewritten. The date was
simply invented.

Its provenance is the uncomfortable part. **2026-11-14 is the last day of a different
project's build.** It was carried across from unrelated notes into a claim about this
repository, and then translated into Chinese, where it was carried a second time.

Why this one matters more than its size suggests:

* It sat in the row headed **Built during the event** — a provenance claim, in the table
  written specifically to be checked.
* It is falsifiable in one command, and the command is one a judge auditing originality runs
  first: `git log --reverse`.
* Everything else in this repository is built on the claim that each number can be re-derived.
  A reader who checks the easiest number, finds it wrong, and stops has drawn a *rational*
  conclusion. The cost of the error is not the five days; it is every other figure losing the
  only thing that made it worth reading.

It was found by `git log --reverse | head -1`, which is to say: by asking the question the
document was answering, instead of reading the document.

The same pass found the spend figure had gone stale in the opposite direction. **0.024345 OKB**
was reconciled against the two wallets *before* series 3 existed; creating the standing offer
then spent 0.000164 OKB more, making the true figure **0.029942 OKB**. Section 6 of EVIDENCE.md
now shows the subtraction against both live balances to the wei, so the figure is derived rather
than remembered.

> **The lesson, which is 16.34's lesson pointed inward:** a date in our own document is a
> measurement with a timestamp too. Section 16.34 says a constant in someone else's
> specification must be read from the chain rather than trusted. The same rule binds the author:
> *every number about this project that we did not re-measure in the pass that printed it is a
> number we are quoting from memory* — and a claim about provenance is the one a sceptical
> reader checks first, precisely because it is cheap to check.

### 16.36 The page that moved money had four defects a syntax check could not see

Section 3.22 exists because a page that parses is not a page that works. The audit of the
interactive panels found four more, all in code that handles a transaction, and none visible to
`new Function(src)`:

| | What it did | Why it survived review |
| --- | --- | --- |
| **A stale quote could be spent** | If the quote RPC failed after the leg count changed, `WAL.offer` kept the previous answer. `take` was then built with the amount for 500 legs and the `maxCost` for one — a transaction that reverts and costs the viewer gas for nothing. | `callMany` returns `null` rather than throwing (§3.22), so the failure was silent *by design*, and the old value looked like a fresh one. The `maxCost` decision prevented an overpayment and so **masked** the bug: the worst case was a revert, not a loss. |
| **The leg count was parsed with `BigInt()`** | `"0x2"` bought two legs, `"0b11"` three. `"1.5"` threw `Cannot convert 1.5 to a BigInt` onto the page in V8's words. | `toUnits` was written for exactly this reason and used everywhere else. A whole count looked too simple to need it. |
| **`guard` restored the label it captured** | A successful connect set the button to "Connected"; `guard`'s `finally` put back the text from entry, so it read "Connect a wallet" again — inviting a connection it had already made. | `guard` never *changes* a label, so restoring one was dead code that looked like hygiene. It only did harm when a handler changed one deliberately. |
| **Money was grouped by the viewer's locale** | `fromUnits` ended in `toLocaleString()`. In `de-DE` that groups with `.`, so a balance renders `1.234.567.890000` — the grouping separator and the decimal point are the same character. | Every machine it was tested on grouped with commas. The defect is invisible to anyone whose locale happens to match the author's. |

All four are now driven against the live chain by `tools/site_check.mjs`, which signs nothing: it
hands the page a wallet that records calldata instead of submitting it, then asserts the
selector, the maker, the amount, the `maxCost` and the exact 100-byte length, and asserts that
nine kinds of hostile leg count produce **no transaction at all**. The harness went from 21
checks to 53.

> **The lesson:** a fail-closed design makes a bug cheap, which is exactly what stops you
> finding it. `maxCost` turned "spend a stale quote" from a loss into a revert — and a revert is
> a bad transaction that still gets signed. *Capping the damage is not the same as refusing to
> act, and only the second one is correct.*

### 16.37 A tool that would have told a stranger their instrument had settled when it had not

`tools/tapesend.py notify` built its content object before checking `phase()`. Pointed at the
open series — the obvious thing to point it at, since that is the one the README invites people
to use — it produced a payload whose subject was `Stamp settlement · circuit #2` and whose body
read *"An instrument settled against your circuit"*, with `weight w 0.000000000000000000`.

Nothing downstream would have caught it. The payload is opaque bytes to the hub; `w()` returns
zero on an unsettled series rather than reverting; and the recipient is a stranger's container,
chosen by us, who never agreed to hear from us at all. The only reason it was harmless is that
§13.8 refuses the send for an unrelated reason — the hub divergence of §16.34. **An accident was
doing the work of a check.**

`notify` now refuses before the content object exists, and prints no payload at all for an
unsettled series, on the grounds that a payload asserting a settlement that did not happen
should not be constructible even for display.

> **The lesson:** the preconditions a message needs are not the same as the preconditions the
> *protocol* checks. TAP-10 §13.8 asks whether we may send; it has no opinion on whether what we
> are sending is true. *A gate someone else put in your path is not your correctness argument —
> and when it is the only thing between your tool and a false statement, you have not written a
> check, you have been lucky.*

### 16.38 "No lender on X Layer takes tokenised equity." Wrong within six days, because a rival shipped

The problem table at the top of README.md, the landing page's callout, BUSINESS.md §4.1 and a
comment in `web/components/Options.tsx` all said that the third thing a holder can do with a
tokenised share — borrow against it — is unavailable on this chain. It was measured, it was
sourced, and it was true when written on 23 November.

On **22 November**, four days *before* that sentence was last edited, **Levra** deployed eight
Morpho markets to X Layer mainnet. Two of them are NVDA long and short against
`0xa8ddb5Cd96b5222AFe198316E9A57CAA642850D5` — **the same wrapped NVIDIA token series #4
escrows** — at a 62.5% liquidation threshold, with sources verified on Sourcify. The sentence
was false, in four places, in the paragraph a judge reads first, and nothing in `verify.sh`
could have caught it: every one of its checks interrogates something we deployed or something
TapeOut deployed, and none of them can know what a stranger shipped yesterday.

Measured rather than simply reversed. Morpho on X Layer is
`0xeb00C490E888286357dC5B0a35D37D9260D11Ab5` — *not* the address it holds on Base, which is the
first thing we got wrong while checking this — and all eight markets read empty:

```
market(0x198bc618…71d9)  ->  0 0 0 0 1795305698 0
                             supplied, shares, borrowed, shares, created, fee
```

So the corrected claim is narrower and **stronger** than the one it replaces: the debt route to
X Layer now exists, holds nothing, cannot be drawn at any size, and still carries a liquidation
the moment it is funded. That is a better argument for splitting than the absence was, because
the alternative is now concrete instead of hypothetical — and Levra's own README makes our case
for us, opening on the risk that a leveraged position *"can open far past its liquidation price
on Monday morning"* when the reference market is shut. A structure with no debt cannot have that
risk, and now there is something live on the same chain, against the same token, to say it
about.

> **The lesson:** an absence claim is the only kind a competitor can falsify without touching
> your code. Every other claim here is anchored to a transaction, a code hash or a test, all of
> which `verify.sh` re-reads; *"nobody does X"* is anchored to the rest of the world and decays
> on someone else's schedule. It is also the claim a judge who knows the field is likeliest to
> catch. **Re-measure every absence sentence immediately before submitting, and prefer the
> narrow form that stays true.**
