# Evidence

Every claim Stamp makes, and the thing on chain or in this repository that proves it. Nothing
here is asserted from memory: each row names a mainnet transaction, a named test, or a check in
`./verify.sh`, and `./verify.sh` re-runs **101 of them** (103 with `--full`) against live X Layer on
every invocation. Every address and hash below links to the explorer, so no claim here needs to be
taken on trust.

Read with [ARCHITECTURE.md](./ARCHITECTURE.md) (the specification and the reasoning) and
[DEPLOYMENTS.md](./DEPLOYMENTS.md) (the live record). This file is the index between them.

- **Chain:** X Layer mainnet, chain id **196**
- **Dates:** first commit 2026-11-19. Mainnet sessions on **20 Nov** (18 transactions),
  **23 Nov** (4), **25 Nov** (the attestor, circuit #6 and series #4) and **27 Nov** (circuit #7
  and series #5). Every date is the chain's, read back from the blocks below
- **Site:** <https://xstamp.vercel.app>
- **Total real spend:** **0.130746 OKB** (≈ $11.39 at Chainlink's $87.13) and **0.15 BEM**, from
  a 0.172 OKB float. **0.099380 of that is DeWEB** — the one-time 0.08 OKB container fee plus
  0.019380 of gas to put the whole application on chain and keep it current across four
  republishes. Two further amounts left the float and are **not** protocol spend, so they sit on
  their own lines: **0.025 OKB** bought the wNVDAx series #4 escrows (an asset the vault holds),
  and **0.003 OKB** funded the wallet used to record the demo. Reconciled against the live
  wallet balances in section 6

---

## 1. What exists on mainnet

### The protocol

| What | Address | Created by |
| --- | --- | --- |
| `StampFactory` | [`0x162942242A8DFED144fD7a756AA8c6c6849f999C`](https://www.oklink.com/x-layer/address/0x162942242A8DFED144fD7a756AA8c6c6849f999C) | deployment session, 20 Nov |
| `SeriesDeployer` | [`0x58a446b2D88eD67ac4151C50756E80E64D5D8fE4`](https://www.oklink.com/x-layer/address/0x58a446b2D88eD67ac4151C50756E80E64D5D8fE4) | " |
| `StampLens` | [`0xeC6dD80879aC41aDbC2e3c9d7a6f5DE4Fa669De7`](https://www.oklink.com/x-layer/address/0xeC6dD80879aC41aDbC2e3c9d7a6f5DE4Fa669De7) | " |
| library `CircuitPin` | [`0x062e3353Dc346d4E9E8218747212166f6F5D1DA9`](https://www.oklink.com/x-layer/address/0x062e3353Dc346d4E9E8218747212166f6F5D1DA9) | " |
| library `Observation` | [`0x0C100601F9fDD570bdc8e3206F3BaB5279453db2`](https://www.oklink.com/x-layer/address/0x0C100601F9fDD570bdc8e3206F3BaB5279453db2) | " |
| library `PayoffCircuit` | [`0xC16dbB9a2a95D46555266e84ac6AC6eAa33449da`](https://www.oklink.com/x-layer/address/0xC16dbB9a2a95D46555266e84ac6AC6eAa33449da) | " |

### Our own silicon

| What | Address / id | Transaction |
| --- | --- | --- |
| Buy 0.1375 BEM for 0.0172 OKB | Uniswap v3 BEM/WOKB, 1% | [`0xa9435752…`](https://www.oklink.com/x-layer/tx/0xa94357520fd9650209d25f7b2458e5c2451c2deb52ceaed817adaac1adba0c47) |
| **Stamp processor** (CPU #436) | [`0xCc42b53B967F341534F285010F4ffF67107B958a`](https://www.oklink.com/x-layer/address/0xCc42b53B967F341534F285010F4ffF67107B958a) | [`0x89a7bccd…`](https://www.oklink.com/x-layer/tx/0x89a7bccd4eec0d019a5878b4799d5a0434e5adffb5c031d9f708208088bd3e1f) |
| **Stamp transistors** (`mintPrice` 0) | [`0x168B2f9Bd80444b85783202455EFb54C7D80feD6`](https://www.oklink.com/x-layer/address/0x168B2f9Bd80444b85783202455EFb54C7D80feD6) | — returned by `createCPU` |
| Mint 112 transistors | — | [`0xf23f530c…`](https://www.oklink.com/x-layer/tx/0xf23f530c8d9677f20e3156b620745c7c9b962698474465cee7b201bd2e47d608) |
| **Circuit #1** — collar, `min(x, 22,000)` | 24/24/0, **112 gates** | [`0xfdfd9001…`](https://www.oklink.com/x-layer/tx/0xfdfd9001532fcc624d1623a9cc5a9ed421dc9c025d831faaa80d9a81b578a4a5) |
| Mint 385 transistors (one fee) | — | [`0x54cdf2da…`](https://www.oklink.com/x-layer/tx/0x54cdf2dae5c7794871883ac0ec458e022ca85207d03a3a4beba1f366101c000a) |
| **Circuit #3** — `cmp24` | 48/1/0, **312 gates** | [`0x887cf34e…`](https://www.oklink.com/x-layer/tx/0x887cf34e56316cccff90d744134e9067da768ba922b0692b89d3636231f8dad1) |
| **Circuit #4** — `mux24` | 49/24/0, **73 gates** | [`0x469df7bf…`](https://www.oklink.com/x-layer/tx/0x469df7bf1eb2e923133e840ec3aecbe3baec0445f3e53637b8fe9e934e383a48) |
| **Circuit #5** — `min24`, **composed** | 48/24/0, **385 reported**, 0 burned | [`0xab54a5cb…`](https://www.oklink.com/x-layer/tx/0xab54a5cbf0b62e6b08194314bec3aca07b30e9eb05ad2ab95c6ac344a419adff) |
| **Circuit #6** — `min(x, 15,600)`, the $156.00 NVDA collar | 24/24/0, **112 gates**, 784 bytes | [`0x4f9ea3e2…`](https://www.oklink.com/x-layer/tx/0x4f9ea3e214ee21db21ba728b6a53ef57b8a247552d7f3ebd10017cba1e8a5998) |
| **Circuit #7** — `min(x, 7,000)`, the $70.00 OKB collar | 24/24/0, **113 gates**, 791 bytes | mint [`0xad29d174…`](https://www.oklink.com/x-layer/tx/0xad29d174a8782e587edd5408c94bb8d0d4ca02f4eff61f8afe9395f1b2d5c822), tape-out [`0x84c707e1…`](https://www.oklink.com/x-layer/tx/0x84c707e15d5609748ae40a46d4f6e2fcf8255d4f5933b930d2cbb8f10ee126aa) |
| `StampPriceAttestor` — NVDA/USD, author-operated and says so on chain | [`0xeC6799ADF9779Ca3709c372bba507aFaeDAeC4E8`](https://www.oklink.com/x-layer/address/0xeC6799ADF9779Ca3709c372bba507aFaeDAeC4E8) | [`0x079f8943…`](https://www.oklink.com/x-layer/tx/0x079f8943fe48f52f6fc24d46df8fd068f33afc671d5bb3cc2a771df1be7a4f1b) |

Circuit **#2** (the BTC collar, `min(x, 5,000,000)` = a $50,000.00 floor) is on the same processor
and is what series **#2 and #3** settle against. Circuits **#6** and **#7** were each proved on
all **16,777,216** inputs against TAP-02's unmodified `reference.py` before they were taped out,
and then asked again on X Layer's own frozen interpreter.

### The three instruments created after the first two lifecycles

Series 1 and 2 are finished lifecycles, which prove the mechanism and prove nothing to someone who
arrives today. These three came after. **Series #3 and #4 both rest legs a stranger can take for
the price of gas.** Series #4's original offer was bought out in full on 1 December by a wallet
outside this project — the first fill by anyone unconnected to it — and has since been re-opened
with what remained of the real wNVDAx. Series #5 settled against Chainlink on 4 December and both
its legs have been claimed. All the figures below are read from the chain, not recorded here by
hand — `./verify.sh` re-reads them on every run.

| | **Series #3** | **Series #4** | **Series #5** |
| --- | --- | --- | --- |
| Vault | [`0xeB8A7e010E725026a0d5D51545e139213FAC8d70`](https://www.oklink.com/x-layer/address/0xeB8A7e010E725026a0d5D51545e139213FAC8d70) | [`0xEC10A1C759B7Ba6d292E2fa6DaBe08040f8c04ad`](https://www.oklink.com/x-layer/address/0xEC10A1C759B7Ba6d292E2fa6DaBe08040f8c04ad) | [`0xD1b9a66A8f8377Ad2bbcc4F5c4a5Cb01028199AD`](https://www.oklink.com/x-layer/address/0xD1b9a66A8f8377Ad2bbcc4F5c4a5Cb01028199AD) |
| What it is | the $50,000 BTC collar, kept open | a **real** $156.00 NVIDIA collar | the $70.00 OKB collar |
| Collateral | `sCOLL` (stand-in) | **`wNVDAx`**, a real tokenised equity | `sCOLL` (stand-in) |
| Circuit | #2, 112 gates | #6, 112 gates | #7, 113 gates |
| Price source | our attestor | our attestor | **Chainlink `OKB / USD`** |
| Status | **Open** | **Open** | **Settled and fully claimed**, 4 Dec, against Chainlink |
| Resting | **1,004.95 legs** | **0.000065 legs** — re-opened after the first offer sold out | — |
| Who took it | nobody yet | [`0x3078…5785`](https://www.oklink.com/x-layer/address/0x30785a75D4b27c97B2326a6880c9782286eb5785), **a wallet outside this project**, took the original offer in full on 1 Dec 06:44 UTC | nobody; the upside went unsold and was reclaimed |
| `observeAt` | 1803193377 — **2027-02-21** | 1804000000 — **2027-03-02** | 1796126400 — **2026-12-01**, observed at 13:18:50Z |
| `authorFeeBps` | **50** (the 0.50% maximum) | **50** | 0 |

Series #3's claims are [`0x6fbFAd1e1C9BF1A229EB258D095d4753326e782d`](https://www.oklink.com/x-layer/address/0x6fbFAd1e1C9BF1A229EB258D095d4753326e782d) and
[`0x00DE90F1185186143C9426cb07892f793a129046`](https://www.oklink.com/x-layer/address/0x00DE90F1185186143C9426cb07892f793a129046); it was created by
[`0xa157bb00…`](https://www.oklink.com/x-layer/tx/0xa157bb007fe568e028a0e5367a290c6d27b8d1d7a6383a364d5b2a0a2f2ea75b), its offer opened by
[`0xa4d9f1ed…`](https://www.oklink.com/x-layer/tx/0xa4d9f1edfc1d93e185715c366c2651c688105e35e9e424bf1701c0d951ea052a) and topped up by
[`0x69ce8609…`](https://www.oklink.com/x-layer/tx/0x69ce86091e92648c0ff2e280c36e60b0eae01e42d165b82ce3b14f4494da4e9c) — which is why it rests
1,004.95 legs and not the 995 it opened with.

Series #4 was created by [`0xa56c35f9…`](https://www.oklink.com/x-layer/tx/0xa56c35f9c9fe2c6b318dcb559fdae84cb85ccb21be2fe71ee45f07e2c062460d)
and minted and offered by [`0xac0b937c…`](https://www.oklink.com/x-layer/tx/0xac0b937cc6635d7c894f0da7edd73e1e79b463b9c3673ad9c9a97ed89039df2b).
Series #5's claims are [`0x12a9eBF88D224700E43Cd09CB2d1eDF0AEAE0329`](https://www.oklink.com/x-layer/address/0x12a9eBF88D224700E43Cd09CB2d1eDF0AEAE0329) and
[`0x6e0B889559Ba61B9CeB5FdBf4FBD837e27C95933`](https://www.oklink.com/x-layer/address/0x6e0B889559Ba61B9CeB5FdBf4FBD837e27C95933), and it settles against Chainlink
[`0x4Ff345b18a2bF894F8627F41501FBf30d5C5e7BE`](https://www.oklink.com/x-layer/address/0x4Ff345b18a2bF894F8627F41501FBf30d5C5e7BE) — free to read and operated by nobody here.

**Series #5 is the one that answers the oracle objection.** Series #4 holds a real equity but
declares a price *we* publish; series #5 declares Chainlink's, so its weakest external link is a
DON rather than a key in our possession. It is also the only series that observes before the
deadline, which is why it — and not series #3 — can complete a third lifecycle inside the event.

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
| **Unit tests** | each contract's own rules, including hostile tokens and hostile callers | 18 files, **186 tests** |
| **Fork tests** | the real factory, real feed, real interpreter, real processors | 20 files, **176 tests**, all against X Layer state |
| **Stateful invariants** | 10 properties survive arbitrary call sequences | 256 × 64 by default; re-run for the audit at **2,000 runs × 256 depth — ~358,000 calls, zero reverts, zero discards** |
| **`./verify.sh`** | every claim in the specification, re-checked against the live chain | **101 checks**, 103 with `--full` |
| **All of it, in one command** | `forge test` | **372 tests across 39 suites, 0 failed** |
| **The site's own script** | that the page *works*, not merely that it parses | `tools/site_check.mjs` drives `site/index.html`'s JavaScript against live X Layer in Node — **52 checks**, including hostile input and the whole take path against a recording wallet |
| **Mainnet** | that it works where it cannot be mocked | 2 full lifecycles, **7 circuits**, **5 series**, 2 wallets |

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
| 1 | **Four of the five series hold an openly mintable stand-in.** Series #4 holds real `wNVDAx`; #1, #2, #3 and #5 hold `sCOLL`. WBTC has ~**$126** of liquidity across every Uniswap v4 pool on X Layer, so a real BTC position would move the market. | inherent to the chain today; `sCOLL`/`sQUOTE` are labelled as stand-ins everywhere they appear, and `verify.sh` asserts series #4's collateral is **not** one |
| 2 | **A mis-declared `expo` settles plausibly rather than failing loudly**, and the lens **cannot** catch it — it sweeps the already-scaled value. Protection is disclosure (`expo` is in the terms digest, hence the address), not detection. | §16.31, §14 item 16; fix named and not done |
| 3 | **A tight observation window is a bet that the feed publishes in a particular hour.** Measured gaps run minutes → three hours, which is what makes a four-point barrier hard to settle in practice. | §16.29; the real fix is the Data Streams path |
| 4 | `StampSeries` has **153 bytes** of growth before `SeriesDeployer` exceeds EIP-170. | watched: `verify.sh` prints the margin, `make sizes` fails the build |
| 5 | **Latched (sequential) circuits are refused at registration.** | a design boundary, not a gap: a latch buys only *unbounded* history, which needs a keeper — §4.5 exists to refuse one |
| 6 | Data Streams (`SourceKind.DataStreamsV3`) is refused at registration. | the push-feed path is what ships |
| 7 | `forge lint` reports **77** style/typecast advisories (**35** in `src/`); every `unused-import` it found has been removed. | reported by `verify.sh`, not enforced |
| 8 | **Claims can be held shut ~25 days** by repeated legitimate challenges (A-1). | accepted and bounded; one transaction by anyone owed money ends it |
| 9 | **The deployed factory is one commit behind `src/`** (it predates A-2's fix), and `verify.sh` does not compare bytecode to source. | stated in [DEPLOYMENTS.md](./DEPLOYMENTS.md); not redeployed, because the live opener's code is fixed and cannot begin reverting |
| 10 | **TapeSend cannot be used on X Layer by its own specification.** The DeWEB hub's implementation slot holds `0xf6b86f44…9261`; TAP-10 lists `0xdCC57797…F9C6` as Current, and §13.8 says a client MUST NOT send. Implemented in full and refusing. | §3.23, §16.34; not ours to fix |
| 11 | ~~The DeWEB page is built and not published.~~ **The whole application was published on 30 November**: all **55 files and 1,861,820 bytes** of the `web/` build are in circuit #2's container at `tape://2.2.436.tape`, name paid to 2027-11-25, for **0.017887 OKB** of writes on top of the one-time 0.08 container fee — three republishes since, each tidied of the chunks the previous build id left behind. `deweb.json` records every path and its SHA-256; `./verify.sh` reads the count from the manifest rather than carrying one, which is why that number has never been wrong here. | done — and the **term sheet** is still deliberately not published ([§2.10](./ARCHITECTURE.md#210-why-the-term-sheet-is-derived-from-the-chain-not-published-to-it)): DeWEB is a good host and a bad integrity anchor, and those are different jobs |

---

## 6. What it cost

Read from the two wallets' live balances, so it cannot drift from them without `verify.sh`
noticing.

**The site shows a smaller figure, on purpose.** `/proof` reports `0.120233`, which is the
reconciliation at the instant the application was published to DeWEB. It cannot report the
number below, because publishing the page spends gas that changes the number the page shows —
a page that reports its own cost cannot include the cost of reporting it. The boundary is drawn
at publication and stated here rather than chased with another republish.

It is stated *here*, and not in a comment in `web/lib/facts.ts`, for the same reason — which is
the neatest demonstration of the problem available. Adding that comment changed the module, which
changed its chunk's content hash, which changed the thirteen pages that reference the chunk: a
130 KB republish, to explain why a figure was not being republished. The explanation belongs in
a file nobody has to pay to correct.

| | |
| --- | --- |
| Series #1: deploy the protocol and run one lifecycle | 0.000444 OKB |
| Buy BEM | 0.017200 OKB |
| Seven tape-outs (circuits #1–#7, 0.0013 OKB each) | 0.009100 OKB |
| Transistor mints — five transactions (112, 112, 385, 112, 113 = **834** transistors) | 0.05 BEM (0.01 each) |
| Processor (CPU #436) | 0.10 BEM |
| Series #3: create, mint, approve, open the standing offer | 0.000164 OKB |
| Everything else, **by difference**: gas across all four sessions, the attestor deploy and its first round, the BEM top-up, and creating series #4 and #5 with their offers | 0.004458 OKB |
| **Publishing the application to DeWEB** — 0.08 container fee, then 55 files and 1,861,820 bytes on chain, republished four times and tidied of 23 orphans | 0.099380 OKB |
| **Total** | **0.130746 OKB ≈ $11.39**, and **0.15000000 BEM** |
| Remaining | 0.010262 OKB with the maker, 0.002992 with the taker, 0.02783143 BEM |

Every OKB row but one is a receipt. The "everything else" row is deliberately a **residual** —
the total is the measured quantity and the parts are what is known, so the line that absorbs the
remainder says so instead of inventing a per-transaction figure. They sum to the total exactly:
`0.000444 + 0.017200 + 0.009100 + 0.000164 + 0.004458 + 0.099380 = 0.130746`.

The BEM side needs no residual at all, because both purchases are on chain and the balance is
readable, and the three numbers agree to the satoshi:

```
0.13751864  +  0.04031279  -  0.02783143  =  0.15000000 BEM
  first buy      top-up        held now        spent

0.10  +  5 x 0.01  =  0.15000000 BEM
 CPU #436   five mint fees      spent
```

That is the whole TapeOut bill: one processor and five transistor mints. The 834 transistors
themselves were free, because `mintPrice` is a `createCPU` parameter and we set it to zero.

`0.130746` is the number the wallets themselves report, and the arithmetic is one line. The
float is 0.172 rather than 0.1 because 0.05 OKB was added on 30 November to cover the container
fee and 0.022 on 1 December to cover republishing:

```
0.172  -  0.010262330531029356  -  0.002992160678336766  =  0.158745508790633878
           maker, now                 taker, now                 left the float

0.158745508790633878  -  0.025  -  0.003  =  0.130745508790633878
   left the float          wNVDAx    demo wallet       protocol spend
```

The 0.025 OKB bought the real NVIDIA that series #4 escrows. It is an asset the vault holds
rather than a cost, which is why it is subtracted on its own line instead of being folded into
the total.

The taker wallet spent **0.0000079 OKB** of a 0.003 float across both lifecycles, and 0.002992 of
it is still there — so the entire protocol, seven circuits, five series, two complete lifecycles
and the whole application hosted on the chain itself cost **about eleven dollars**, and the receipt
is two balance reads.

Three quarters of that bill is hosting. 0.099380 of 0.130746 OKB went into the container — the
0.08 fee once, and then **every byte of every republish**, because a chunk whose content hash
changes is a chunk written again. The protocol itself, all seven circuits and all five series,
cost 0.031 OKB. Worth stating plainly: on this chain, publishing the interface costs three times
as much as deploying the thing it is an interface to.

Earlier versions of this file reported `0.031358`, `0.029942`, `0.024345`, `0.121582` and
`0.129253`. None was wrong when written: the standing offer, then circuit #7 and series #5, then the DeWEB
publication, then three republishes of it, each spent real money after the preceding
reconciliation. The figure is re-derived in the pass that prints it, which is the only way a cost
line stays true.

---

## 7. What is not done

- **The video** (build step 14).
- **A full lifecycle driven by a wallet nobody here controls.** The take itself has happened:
  [`0x3078…5785`](https://www.oklink.com/x-layer/address/0x30785a75D4b27c97B2326a6880c9782286eb5785)
  bought series #4's entire upside leg on 1 December 06:44 UTC
  ([`0xfd3c0f5d…015d`](https://www.oklink.com/x-layer/tx/0xfd3c0f5dc671145e4e85fb819f45f6d4dd07f3928a69b009cee9b6a962c0015d)),
  unprompted, with a real `maxCost` bound rather than a blank cheque. What has **not** happened is a
  stranger settling or claiming, because series #4 does not observe until 2027-03-02. Stated rather
  than dressed up.
- **Chainlink Data Streams.** `SourceKind.DataStreamsV3` is implemented and refused at
  registration; the credential never arrived, and it was the first thing
  [§13.1](./ARCHITECTURE.md#131-what-gets-cut-first-if-something-has-to-be) nominated to cut.
- A session with a **real** collateral on the BTC and OKB series, which this chain cannot
  currently supply at size.

Done since this list was last written: the **TAP-02 pull request** is open at
[TapeOutProtocol/TAPs#107](https://github.com/TapeOutProtocol/TAPs/pull/107), and series #4 put a
**real** tokenised equity under the mechanism.
