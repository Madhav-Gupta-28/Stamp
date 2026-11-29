# Audit — 21 November 2026

A line-by-line review of `src/` (2,280 lines, ten contracts) against
[ARCHITECTURE.md](./ARCHITECTURE.md), plus an attempt to break the protocol and each of its five
external integrations. This is the second such pass; the first ran on 19–20 November and its
findings are [§16.25–§16.28](./ARCHITECTURE.md#16-corrections--claims-that-were-wrong-and-how-they-were-caught).

> **Scope note, added later.** This pass reviewed `src/` as it stood on 21 November. The tree has
> grown since — it is **15 files and 2521 lines** today, having gained `StampPriceAttestor` and the
> multi-source observation path — so the line count above is the audited scope, not the current
> one. The findings and their fixes all still stand, and `verify.sh` re-checks them on every run.

**Three findings, no critical or high.** Every one is reproduced by a test that fails without its
fix, or — where the right answer was to accept the behaviour — by a test that states the bound in
arithmetic. Nothing found puts deposited collateral at risk.

| # | Severity | What | Status |
| --- | --- | --- | --- |
| **A-1** | **Low** (liveness) | Claims can be held shut for ~25 days by repeated, individually legitimate challenges | **accepted, bounded and tested** |
| **A-2** | **Low** (availability) | A broken container opener could permanently block *all* new series, for a metadata field | **fixed** |
| **A-3** | Informational | A library function's comment asserted the very claim §16.27 retracted, and the vault does not use it | **fixed** |

---

## A-1 · Repeated challenges can hold claims shut for about 25 days

**Low. Liveness only; no funds at risk, and any party owed money ends it in one transaction.**

`challenge` refuses an observation that does not **strictly** reduce `observedDrift` — that is the
rule that stopped the sideways walk ([§16.26](./ARCHITECTURE.md#16-corrections--claims-that-were-wrong-and-how-they-were-caught)).
It then sets `challengeUntil = block.timestamp + CHALLENGE_WINDOW`, and nothing caps how many
times that may happen. `_claim` requires `isFinal()`, so every extension postpones every claim.

Measured rather than argued, in `test/unit/ChallengeGrief.t.sol` against a feed carrying one round
per second of lateness inside a 600-second window:

```
successful challenges                                      599
hours claims were held shut beyond the first window        598      (~25 days)
```

Each of those 599 challenges is a *legitimate* improvement — the griefer is walking the recorded
observation closer to the truth at every step. Two things bound it, and both are tested:

- **The extension is measured from `block.timestamp`, not from the existing deadline**, so
  challenges inside one block buy nothing. Twenty in a row leave `challengeUntil` untouched. The
  attack costs one transaction per hour, sustained.
- **The floor is reachable by anyone.** A reading exactly on its appointed instant has drift zero
  and cannot be improved on, so whoever is owed money ends the griefing in **one** transaction and
  claims open an hour later, for good. More generally the best round available bounds it: a
  defender jumps straight to that round and no further challenge is possible.

**Why this is accepted rather than fixed.** A cap would have to live in `StampSeries`, which has
**153 bytes** of growth before `SeriesDeployer` breaks EIP-170
([§14 item 14](./ARCHITECTURE.md#14-open-items-and-known-limits)) — and the behaviour being
capped is the mechanism working as designed, converging on the best-timed reading. Paying the last
of the size margin to slow convergence, in exchange for a griefing vector whose remedy is one
transaction, is the wrong trade. It is recorded as
[§14 item 17](./ARCHITECTURE.md#14-open-items-and-known-limits) with the bound stated, so an
author choosing `window` knows what they are choosing: **the worst-case delay is one hour per
distinct improving reading the feed can supply inside the window.** A tight window is therefore
not only harder to settle ([§16.29](./ARCHITECTURE.md#16-corrections--claims-that-were-wrong-and-how-they-were-caught))
but also cheaper to grief.

---

## A-2 · A broken container opener could have blocked every new series

**Low, and fixed. Live exposure is effectively zero, for a reason worth stating.**

`StampFactory._prepare` derived a circuit's DeWEB container with a plain external call:

```solidity
container: opener.accountOf(ins.processor, ins.circuitId),
```

`container` is **metadata**. It is stored on the series, read back by `StampLens.terms`, and no
settlement, claim or accounting path touches it. But `opener` is `immutable`, so a third party's
contract sat on the critical path of `create`: an opener that reverted, returned nothing, or
returned a dirty address word would have stopped **every new series on this factory, permanently**.
All three are reproduced in `test/unit/OpenerDependency.t.sol`, and all three failed against the
original code — `abi.decode` reverts on the last two, so "returns garbage" was as fatal as
"reverts".

`StampSeries` already refuses this trade twice, and that is what made it a defect rather than a
judgement call: `_authorOrZero` and `_tryPay` both fetch with a raw call and a strict decode so
that a hostile or broken counterparty degrades the feature instead of blocking the vault. The fix
applies the same rule one contract up — `_containerOf` staticcalls, decodes through `Decode`, and
returns `address(0)` when the opener will not answer.

**What this does not justify.** The deployed factory predates the fix, and redeploying it is
*not* warranted: the live opener `0x536adD8F30f03b69f6fbF29d425A816A0dC50106` is **2,604 bytes,
is not an ERC-1967 proxy (its implementation slot is zero), and exposes no `owner()`** — its code
is fixed and cannot begin reverting. So the realistic probability of this ever firing on the live
deployment is nil, and the value of the fix is to anyone deploying Stamp against a *different*
opener. This is stated here rather than used as a reason to redeploy, because redeploying would
change the submission's addresses and orphan the registry for no measurable gain.

**One residual gap, named.** `./verify.sh` checks the deployed factory's code size and its
bindings, but not that the deployed bytecode matches this repository's source — so nothing detects
that the live factory is now one commit behind `src/`. Closing it properly needs reproducible
builds; until then the divergence is recorded in [DEPLOYMENTS.md](./DEPLOYMENTS.md).

---

## A-3 · A library comment asserted the claim §16.27 retracted

**Informational, and fixed. The danger was to the next person to read the code.**

`PayoffCircuit.split` carried this:

> *The conservation envelope. Exact by construction: the junior claim is the remainder, so no
> rounding dust is created or destroyed at any `w`.*

Three things were wrong with that sitting in `src/`:

1. **The vault does not use `split`.** `grep` finds callers only in tests. `StampSeries._claim`
   floors **each** leg independently with `mulDiv(amount, weight, ONE)`.
2. **"The junior claim is the remainder" is exactly what [§16.27](./ARCHITECTURE.md#16-corrections--claims-that-were-wrong-and-how-they-were-caught)
   retracted** as wrong about the vault, and the reason is structural: the two legs are burned by
   different people at different times, so there is no instant at which both are in hand and
   neither payout can be computed as the other's remainder.
3. **The dust it denies is real** — one unit, observed on *both* live mainnet series.

So an auditor reading `PayoffCircuit.sol` alone would have concluded the vault pays the junior leg
as a remainder and that dust cannot exist, and a well-meaning contributor might have "fixed" the
vault to match. The comment now states that the vault deliberately diverges and why, and
`test_theVaultDoesNotSplitTheWayThisLibraryDoes` pins the divergence against series #2's real
weight:

```
split(100,000,000, w)   ->  84,139,275 + 15,860,725 = 100,000,000   exact
the vault pays          ->  84,139,275 + 15,860,724 =  99,999,999   one unit short
```

The senior legs agree to the wei; the whole divergence is the single unit in the junior leg.

---

## What was examined and found sound

Each line below was read against the specification, not skimmed.

| Area | Checked |
| --- | --- |
| **Money can only leave three ways** | `claimSenior`, `claimJunior`, `redeem` — all burn claims first; plus the author fee, taken before any claim is minted against it. No owner, no pause, no upgrade, no privileged withdrawal anywhere in `src/`. |
| **Conservation envelope** | `weigh` returns `mulDiv(min(num, den), ONE, den)`, so `w ≤ ONE` for every numerator a circuit can return, including a hostile one. Fuzzed. |
| **Payout ≥ deposit is impossible** | each leg floors independently, and `floor(a·w) + floor(a·(ONE−w)) ≤ a` for all `a, w`. `redeem` pays par against burning both legs, which is exactly `w + (1−w)`. |
| **Claims and `w` can never interleave** | `_claim` needs `block.timestamp ≥ challengeUntil`; `challenge` needs `<`. Mutually exclusive at every instant, and a challenge pushes the deadline forward, so no claim can be priced by a weight that later changes. |
| **Reentrancy** | `ReentrancyGuardTransient` on all ten state-changing entry points; CEI ordering in `take` (escrow decremented before both transfers), `_claim` (burn before transfer) and `redeem`. |
| **Claim tokens** | `mint`/`burn` are `onlySeries`, and the series only ever burns `msg.sender`'s balance — no path burns a third party's claims. No owner, no pause. |
| **Deployer binding** | `bind` is creator-only and one-shot; `deploy` is factory-only; `_pending` is set and cleared inside one call, and the series constructor cannot re-enter it. |
| **Observation of untrusted feed data** | proof must be exactly 32 bytes; `roundId` bound-checked to `uint80`; a nonexistent round (`updatedAt == 0`) and a non-positive answer are both faults, not prices; the sign bit is read without ever casting a negative to unsigned; the window is two-sided. |
| **Circuit pin** | three code hashes plus a beacon read and a netlist read, every decode strict and non-reverting, so a hostile beacon turns into a *detected* break rather than a blocked settlement. |
| **Bounds** | sources ≤ 4, output bits ≤ 64, window 60 s – 1 day, collateral decimals ≤ 36, author fee ≤ 50 bp, and the `nOut < 64` guard that stops `1 << 64` overflowing a `uint64`. |
| **Registration** | 14 rules, including the two the first audit added: offsets must be ≤ 0 and not reach before the instrument existed (4b), and same-feed instants must be more than `2 × window` apart (4c). |
| **Stateful invariants** | 10 properties at **2,000 runs × 256 depth** — roughly **358,000 calls**, **zero reverts and zero discards** across all seven handlers. |

### Integrations, each attacked rather than assumed

| Integration | How it is held at arm's length |
| --- | --- |
| TapeOut processor and interpreter | pinned by three code hashes and two strict reads; the beacon's ownership is renounced, which the 437-processor census confirms covers our own processor too |
| Chainlink push feed | strictly decoded, nonexistent rounds rejected, two-sided window, challengeable |
| Collateral ERC-20 | balance-delta accounting (so fee-on-transfer cannot break I-1), `SafeERC20`, and `_tryPay` for the fee so a blocklist cannot brick deposits |
| Quote ERC-20 | never held by the protocol; moves taker → maker directly. Fee-on-transfer is undetectable from a `view`, which `StampLens.checkQuote` says plainly instead of pretending otherwise |
| Container opener | **A-2**, now non-blocking |

---

## Accepted, with reasons

- **The author fee uses `(received * authorFeeBps) / BPS` rather than `Math.mulDiv`.** With
  `authorFeeBps ≤ 50`, overflow needs a balance delta above `2²⁵⁶/50 ≈ 2.3 × 10⁷⁵`, which no token
  can produce and which only the depositor could attempt. Left alone rather than spend bytes.
- **A hostile collateral can make its own series insolvent.** It is the token; it can move its own
  balances. Series are one-collateral and fully isolated, the depositor chose the token, and
  `test/unit/HostileCollateral.t.sol` covers the class. This is the boundary of what a vault can
  promise about an asset it does not control.
- **A taker who splits a fill into many pays marginally less**, because `cost` floors each time.
  Bounded by one quote unit per fill and by `ZeroCost`, which refuses a fill that would pay
  nothing — measured at 30 against 33 across ten fills in
  [§16.27](./ARCHITECTURE.md#16-corrections--claims-that-were-wrong-and-how-they-were-caught).
- **`observe` is permissionless and first-come**, so a settler may pick a reading that flatters
  them. That is what `challenge` is for, and A-1 is the cost of having it.

---

## What this audit did not do

Stated so the coverage is not overread.

- **No formal verification.** The exhaustive circuit proof is exhaustive over a circuit's inputs
  (16,777,216 for 24 bits) — that is not the same as proving the Solidity.
- **No economic or game-theoretic modelling** of maker/taker behaviour beyond the rounding and
  griefing bounds above.
- **The front end was reviewed, not audited.** Four real bugs were found and fixed by executing
  it against mainnet under Node ([§3.22](./ARCHITECTURE.md#322-the-site-a-stranger-reads-an-instrument-with-no-wallet));
  it holds no keys and sends no transactions, so its blast radius is a wrong number on a screen.
- **The 71 `forge lint` advisories (40 in `src/`) were not worked through.** They are style and
  typecast notes; `verify.sh` reports the count rather than hiding it.
- **Nothing here re-audits TapeOut, Chainlink or OpenZeppelin.** The claim is that Stamp holds each
  at arm's length, not that they are correct.
