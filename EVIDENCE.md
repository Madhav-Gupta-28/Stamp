# Evidence

Every claim Stamp makes, and the thing on chain or in this repository that proves it. Nothing
here is asserted from memory: each row names a mainnet transaction, a named test, or a check in
`./verify.sh`, and `./verify.sh` re-runs **84 of them** (87 with `--full`) against live X Layer on every invocation.

Read with [ARCHITECTURE.md](./ARCHITECTURE.md) (the specification and the reasoning) and
[DEPLOYMENTS.md](./DEPLOYMENTS.md) (the live record). This file is the index between them.

- **Chain:** X Layer mainnet, chain id **196**
- **Dates:** built 2026-11-19 → 2026-11-23; mainnet sessions on **20 Nov** (18 transactions) and
  **23 Nov** (4). Both dates are the chain's, read back from the blocks in section 2
- **Site:** <https://stamp-xlayer.vercel.app>
- **Total real spend:** **0.029942 OKB** (≈ $2.43) and **0.14 BEM**, from a 0.1 OKB float.
  A further **0.025 OKB** left the float to buy the wNVDAx that series #4 escrows — an asset
  the vault holds, not a cost, so it is on its own line rather than folded into the total

---

## 1. What exists on mainnet

### The protocol

| What | Address | Created by |
| --- | --- | --- |
| `StampFactory` | `0x162942242A8DFED144fD7a756AA8c6c6849f999C` | deployment session, 20 Nov |
| `SeriesDeployer` | `0x58a446b2D88eD67ac4151C50756E80E64D5D8fE4` | " |
| `StampLens` | `0xeC6dD80879aC41aDbC2e3c9d7a6f5DE4Fa669De7` | " |
| library `CircuitPin` | `0x062e3353Dc346d4E9E8218747212166f6F5D1DA9` | " |
| library `Observation` | `0x0C100601F9fDD570bdc8e3206F3BaB5279453db2` | " |
| library `PayoffCircuit` | `0xC16dbB9a2a95D46555266e84ac6AC6eAa33449da` | " |

### Our own silicon

| What | Address / id | Transaction |
| --- | --- | --- |
| Buy 0.1375 BEM for 0.0172 OKB | Uniswap v3 BEM/WOKB, 1% | `0xa94357520fd9650209d25f7b2458e5c2451c2deb52ceaed817adaac1adba0c47` |
| **Stamp processor** (CPU #436) | `0xCc42b53B967F341534F285010F4ffF67107B958a` | `0x89a7bccd4eec0d019a5878b4799d5a0434e5adffb5c031d9f708208088bd3e1f` |
| **Stamp transistors** (`mintPrice` 0) | `0x168B2f9Bd80444b85783202455EFb54C7D80feD6` | — returned by `createCPU` |
| Mint 112 transistors | — | `0xf23f530c8d9677f20e3156b620745c7c9b962698474465cee7b201bd2e47d608` |
| **Circuit #1** — collar, `min(x, 22,000)` | 24/24/0, **112 gates** | `0xfdfd9001532fcc624d1623a9cc5a9ed421dc9c025d831faaa80d9a81b578a4a5` |
| Mint 385 transistors (one fee) | — | `0x54cdf2dae5c7794871883ac0ec458e022ca85207d03a3a4beba1f366101c000a` |
| **Circuit #3** — `cmp24` | 48/1/0, **312 gates** | `0x887cf34e56316cccff90d744134e9067da768ba922b0692b89d3636231f8dad1` |
| **Circuit #4** — `mux24` | 49/24/0, **73 gates** | `0x469df7bf1eb2e923133e840ec3aecbe3baec0445f3e53637b8fe9e934e383a48` |
| **Circuit #5** — `min24`, **composed** | 48/24/0, **385 reported**, 0 burned | `0xab54a5cbf0b62e6b08194314bec3aca07b30e9eb05ad2ab95c6ac344a419adff` |

Circuit **#2** (the BTC collar, `min(x, 5,000,000)` = a $50,000.00 floor) is on the same processor
and is what series **#2 and #3** settle against.

### The standing offer

| What | Value |
| --- | --- |
| **Series #3** | `0xeB8A7e010E725026a0d5D51545e139213FAC8d70` |
| Floor / upside claims | `0x6fbFAd1e1C9BF1A229EB258D095d4753326e782d` / `0x00DE90F1185186143C9426cb07892f793a129046` |
| Create | `0xa157bb007fe568e028a0e5367a290c6d27b8d1d7a6383a364d5b2a0a2f2ea75b` |
| Open the offer | `0xa4d9f1edfc1d93e185715c366c2651c688105e35e9e424bf1701c0d951ea052a` |
| Resting | **995 legs at 1 sQUOTE each**, takeable by anyone |
| `observeAt` | 1803193377 — **2027-02-21**, so trading stays open long past judging |
| `authorFeeBps` | **50** (the protocol maximum, 0.50%) |

Series 1 and 2 are finished lifecycles, which proves the mechanism and proves nothing to someone
who arrives today. This one exists only to stay open.

**The author fee is visible here and nowhere else**, because series 1 and 2 set it to zero:

```
deposited    1,000.000000 sCOLL
legs minted    995.000000           <- the 5.000000 difference went to ownerOf(circuit 2)
```

Disclosed plainly: we hold circuit 2, so on this series the fee returns to us. The claim is that
the path **runs**, unprivileged — [BUSINESS.md](./BUSINESS.md).

---

## 2. The two lifecycles, event by event

Both ran end to end on mainnet with **two separate wallets**: the maker
`0x3Db269371064CE030856778340E2053a2d77e5fa` and the taker
`0xb5d5bB577EEB7F2Ada9dA72ddf8b6D313934B919`. Recovered here from the series' own logs, not from
notes.

### Series #1 — `0x752706fF54C93C2Bd699578b31D58c459138a903`

Payoff: **Cerebr's circuit 16** — a circuit we did not write, cannot change and have never
reviewed. Deliberate: it is the sharpest demonstration of §4.2.

| Block | Event | Transaction |
| --- | --- | --- |
| 76,388,226 | series created | (CREATE2 from the factory) |
| 76,388,237 | `Minted` + `Offered` | `0x117ac815ff5cb99a2ae2a57d6115ef3184fd13c440fb50ccbb518d9e2261a5f3` |
| 76,388,264 | `Taken` (taker's own wallet) | `0xe20254ca17d209f28057ec44ffbb7f5d9dca296c126302cf1f453906cf441415` |
| 76,389,267 | `Observed` | `0x0b7e1f741adadebcb5433240c282f8e682693747129c0b2343f6b7d38546614c` |
| 76,416,912 | `Claimed` (floor) | `0xdb2623c77d37651929607badc1f6d7ef9eea96296cbab7933173964c5af9dc6e` |
| 76,416,930 | `Claimed` (upside) | `0xdbec125e557d4c5eeda58c86e35838c80046b5c0fb95e68aa46c328808b4716f` |

```
BTC/USD                       $61,876
w             0.001956947162426614      settledByFallback: false
observedDrift              4,399 s
floor      100,000,000 burned ->      195,694 paid
upside     100,000,000 burned ->   99,804,305 paid
                                  -----------
                                   99,999,999  against 100,000,000 deposited; 1 unit of dust
```

### Series #2 — `0x865a6a7575fA788e4C591904E694a93F605e1cC6`

Payoff: **circuit #2 on our own processor** — compiled here, proved on all 16,777,216 inputs,
taped out, and byte-identical on chain to `tools/collar_btc_vectors.json`.

| Block | Event | Transaction |
| --- | --- | --- |
| 76,424,344 | series created | (CREATE2 from the factory) |
| 76,424,353 | `Minted` + `Offered` | `0xa8317c9586ca1625ca85210872288375d31d7360beb15baaa63047340ad72725` |
| 76,424,379 | `Taken` (taker's own wallet) | `0x30e56bd3c233619cece9452471fda7aeedb380700380227771f3880b15292df8` |
| 76,424,578 | `Observed` | `0x1325bbfe822caf5b10747fe0a1353f5d5ffda93d143291bfd0e1cbd2b56f1fda` |
| 76,428,197 | `Claimed` (floor) | `0x1f4722dba7c78fc647e09f1ae242b58e19860457cc9edbb6ae554e68901dfec4` |
| 76,428,212 | `Claimed` (upside) | `0x51c32cd8be60228126cb5dca0f91db520a06cc667e2e4035dd765662274c3c0c` |

```
BTC/USD                    $59,425.28   (5,942,528 cents; expo -2)
w             0.841392754060224873      = min(5,000,000, 5,942,528) / 5,942,528
observedDrift                925 s      settledByFallback: false
floor      100,000,000 burned ->   84,139,275 paid
upside     100,000,000 burned ->   15,860,724 paid
                                  -----------
                                   99,999,999  against 100,000,000 deposited; 1 unit of dust
```

`w` was **identical to the fork rehearsal's, to the last digit**, before any money moved.

**The one unit of dust is the predicted bound, not a leak.** The two legs are burned by different
people at different times, so neither payout can be the other's remainder and both floor
independently (§8.3, corrected in §16.27). There is no sweep, because a sweep would be a
privileged withdrawal and this protocol has none.

---

## 3. What was tested, and how

| Layer | What it establishes | Size |
| --- | --- | --- |
| **Exhaustive circuit proof** | the payoff is correct on **every** input, not a sample | 16,777,216 inputs for each 24-bit circuit, against TAP-02's reference implementation (`make circuits`) |
| **Unit tests** | each contract's own rules, including hostile tokens and hostile callers | 17 files, 171 tests |
| **Fork tests** | the real factory, real feed, real interpreter, real processors | 20 files, 176 tests, all against X Layer state |
| **Stateful invariants** | 10 properties survive arbitrary call sequences | 256 × 64 by default; re-run for the audit at **2,000 runs × 256 depth — ~358,000 calls, zero reverts, zero discards** |
| **`./verify.sh`** | every claim in the specification, re-checked against the live chain | **84 checks**, 87 with `--full` |
| **The site's own script** | that the page *works*, not merely that it parses | `tools/site_check.mjs` drives `site/index.html`'s JavaScript against live X Layer in Node — **52 checks**, including hostile input and the whole take path against a recording wallet |
| **Mainnet** | that it works where it cannot be mocked | 2 full lifecycles, 6 circuits, 3 series, 2 wallets |

### The things only mainnet could establish

| Finding | Why a fork could not |
| --- | --- |
| **Every fork test chose a schedule mainnet cannot choose** (§16.29) | they `vm.warp` beside a round they already know about; on mainnet the newest round was **73 minutes old** and `observe` reverted `OutsideWindow`. The series needed `window = 1 days`. |
| **The interpreter computes what the compiler claims** | the fork proof is against TAP-02's *reference* implementation, which is not the deployed evaluator. Circuit #1 answers correctly at all 11 probes on X Layer's own frozen interpreter. |
| **`createCPU` returns the transistor token, not the processor** | only visible against the real factory; taking the return value for the processor is silent and wrong. |
| **A composed circuit burns 0 transistors while `circuitInfo` reports 385** | the economic claim of the component library, measurable only where transistors are real. |
| **The netlist on chain is byte-identical to the fixture here** | closes the chain of custody from source to settlement. |

### The `--full` scans

```
section 3.3  census            437 / 437 processors resolved, code size {295: 437},
                               one distinct executable prefix, the same renounced beacon in all
section 3.4  TAP-02 conformance  re-encode 37/37 · circuitInfo 37/37 · eval 280/280 · step 16/16
```

Our own processor is **in** that census and embeds the same ownership-renounced beacon as the
other 436, so §3.2's frozen-interpreter claim covers our own circuit by measurement.

---

## 4. Vulnerabilities found and fixed

Found by auditing this code against this document, and each one is pinned by a test that fails
without the fix.

| Severity | What | Fix | Pinned by |
| --- | --- | --- | --- |
| **Medium** | **Author-fee DoS.** A blocklisting collateral plus a frozen circuit-NFT holder bricked **every deposit** on a series, permanently. | `_tryPay` reports a failed fee instead of reverting the deposit | `test/unit/AuthorFee.t.sol`, §16.25 |
| **Medium** | **Collapsible observation path.** Overlapping windows let **one** feed round answer several points of a declared path, so a four-point barrier could be settled with one sample. | registration rule 4c: same-feed instants must be more than `2 × window` apart | `test/fork/BarrierPath.t.sol`, §16.26 |
| **Medium** | **Sideways-walk on `challenge`.** Per-source instants broke `challenge`, which compared every reading to the global `observeAt`; a settler could improve one point while worsening another, resetting the challenge window forever and freezing all claims. | `observedDrift` = max over sources of \|reading − its own appointed instant\|, which a challenge must strictly reduce | `test/unit/Drift.t.sol` |
| **Low** | **Lens/vault arithmetic mismatch.** Plain `*` where the vault uses `Math.mulDiv`, so the lens could refuse a trade the vault would accept. | `Math.mulDiv` in all three places | §16.28 |
| — | Five ways a hostile contract could turn a detected failure into a blocked one | all closed | `test/unit/Hostile.t.sol`, §16.12 |

**Second pass, 21 Nov** — full report in [AUDIT.md](./AUDIT.md):

| Severity | What | Status | Pinned by |
| --- | --- | --- | --- |
| **Low** | **A-1 challenge griefing.** Repeated *legitimate* challenges hold claims shut ~25 days (599 challenges, 598 extra hours, measured). | **accepted and bounded** — the attack costs one transaction per hour sustained, and anyone owed money ends it in **one** transaction | `test/unit/ChallengeGrief.t.sol` |
| **Low** | **A-2 opener dependency.** A reverting, empty-returning or dirty-returning container opener blocked **every** new series, permanently, for a metadata field. | **fixed** (`_containerOf` staticcalls and decodes strictly); live exposure nil — the real opener is 2,604 bytes, not a proxy, no owner | `test/unit/OpenerDependency.t.sol` |
| Informational | **A-3** `PayoffCircuit.split`'s comment asserted the claim §16.27 retracted, and `src/` never calls it. | **fixed**, and the divergence pinned so nobody closes it from the wrong end | `Envelope.t.sol::test_theVaultDoesNotSplitTheWayThisLibraryDoes`, §16.32 |

---

## 5. Known limits, stated rather than hidden

| # | Limit | Status |
| --- | --- | --- |
| 1 | **The collateral on both live series is an openly mintable stand-in.** WBTC has ~**$126** of liquidity across every Uniswap v4 pool on X Layer; a real position would move the market. | inherent to the chain today; `sCOLL`/`sQUOTE` are labelled as stand-ins |
| 2 | **A mis-declared `expo` settles plausibly rather than failing loudly**, and the lens **cannot** catch it — it sweeps the already-scaled value. Protection is disclosure (`expo` is in the terms digest, hence the address), not detection. | §16.31, §14 item 16; fix named and not done |
| 3 | **A tight observation window is a bet that the feed publishes in a particular hour.** Measured gaps run minutes → three hours, which is what makes a four-point barrier hard to settle in practice. | §16.29; the real fix is the Data Streams path |
| 4 | `StampSeries` has **153 bytes** of growth before `SeriesDeployer` exceeds EIP-170. | watched: `verify.sh` prints the margin, `make sizes` fails the build |
| 5 | **Latched (sequential) circuits are refused at registration.** | a design boundary, not a gap: a latch buys only *unbounded* history, which needs a keeper — §4.5 exists to refuse one |
| 6 | Data Streams (`SourceKind.DataStreamsV3`) is refused at registration. | the push-feed path is what ships |
| 7 | `forge lint` reports 71 style/typecast advisories (40 in `src/`). | reported by `verify.sh`, not enforced |
| 8 | **Claims can be held shut ~25 days** by repeated legitimate challenges (A-1). | accepted and bounded; one transaction by anyone owed money ends it |
| 9 | **The deployed factory is one commit behind `src/`** (it predates A-2's fix), and `verify.sh` does not compare bytecode to source. | stated in [DEPLOYMENTS.md](./DEPLOYMENTS.md); not redeployed, because the live opener's code is fixed and cannot begin reverting |
| 10 | **TapeSend cannot be used on X Layer by its own specification.** The DeWEB hub's implementation slot holds `0xf6b86f44…9261`; TAP-10 lists `0xdCC57797…F9C6` as Current, and §13.8 says a client MUST NOT send. Implemented in full and refusing. | §3.23, §16.34; not ours to fix |
| 11 | **The DeWEB term sheet is built and not published.** `tools/termsheet.py publish` prints the three ready-to-sign commands and the page's digest already matches the chain, but opening the container costs **0.08 OKB** and the maker holds **0.0725**. | blocked on ~0.01 OKB, nothing else |

---

## 6. What it cost

| | |
| --- | --- |
| Series #1: deploy the protocol and run one lifecycle | 0.000444 OKB |
| Buy BEM | 0.017200 OKB |
| Five tape-outs (circuits #1–#5, 0.0013 OKB each) | 0.006500 OKB |
| Mints (112, 112, 385) | 0.03 BEM |
| Processor | 0.10 BEM |
| Gas, everything in this session | 0.000197 OKB |
| Series #3: create, mint, approve, open the standing offer | 0.000164 OKB |
| **Total** | **0.029942 OKB ≈ $2.43**, and 0.14 BEM |
| Remaining | 0.072498 OKB, 0.0075 BEM, plus 0.002992 still in the taker wallet |

The taker wallet spent **0.0000079 OKB** of a 0.003 float across both lifecycles, and 0.002992
of it is still there. Reconciled against the wallets, to the wei:

```
0.1  -  0.042064942491135418  -  0.002992160678336766  =  0.054942896830527816
         maker, now               taker, now                left the float

0.054942896830527816  -  0.025000000000000000  =  0.029942896830527816
   left the float            bought collateral          protocol spend
         maker, now               taker, now                total spent
```

Series #3 cost **0.000164 OKB** of that, and it is the reason this figure is not the 0.024345
an earlier version of this file reported: creating the standing offer spent real gas after that
reconciliation was taken. The line above is read from the two wallets' live balances, so it
cannot drift from them without `verify.sh` noticing.

---

## 7. What is not done

- **The video** (build step 14).
- **The TAP-02 pull request** (step 12) — the beacon-renouncement finding is worth upstreaming.
- A session with a **real** collateral, which this chain cannot currently supply.
