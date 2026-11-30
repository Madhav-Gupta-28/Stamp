# Deployments

Every address Stamp has on chain, and the transaction that put it there.

**The Stamp is live on X Layer mainnet**, deployed 20 November 2026, and one complete lifecycle
has been executed on it: a series created, a two-party trade, a settlement against the live
Chainlink feed through TapeOut's own interpreter, and both legs claimed. Addresses and costs
below. `./verify.sh` re-checks every dependency against the chain on every run.

---

## X Layer mainnet (chain 196)

### Stamp

| What | Address | Deployed |
| --- | --- | --- |
| **`StampFactory`** | **`0x162942242A8DFED144fD7a756AA8c6c6849f999C`** | 20 Nov 2026 |
| `SeriesDeployer` | `0x58a446b2D88eD67ac4151C50756E80E64D5D8fE4` | 20 Nov 2026 |
| **`StampLens`** | **`0xeC6dD80879aC41aDbC2e3c9d7a6f5DE4Fa669De7`** | 20 Nov 2026 |
| `CircuitPin` (library) | `0x062e3353Dc346d4E9E8218747212166f6F5D1DA9` | 20 Nov 2026 |
| `Observation` (library) | `0x0C100601F9fDD570bdc8e3206F3BaB5279453db2` | 20 Nov 2026 |
| `PayoffCircuit` (library) | `0xC16dbB9a2a95D46555266e84ac6AC6eAa33449da` | 20 Nov 2026 |

The factory and the deployer are bound to each other and to the real TapeOut factory
(`factory.tapeOut()` = `0x1f09…0761`); `deployer.creator()` is the deploying wallet and `bind` is
spent, so no second factory can ever be attached. **Cost: 12,691,419 gas = 0.000193 OKB ($0.017).**
The three deployed libraries (`Observation`, `CircuitPin`, `PayoffCircuit`) were created in the
same script run and are linked into the factory's bytecode by address.

### The processor and its circuits

| What | Address / id | Gates | Transaction |
| --- | --- | --- | --- |
| Stamp processor (TapeOut CPU) | — | — | — |
| Stamp transistors (ERC-1155) | — | — | — |
| `collar` — `min(x, K)`, 24→24 | — | 112 | — |
| `digital` — `x >= K`, 24→1 | — | 73 | — |
| `minof2` — `min(a, b)`, 24→12 | — | 193 | — |

Gate counts are asserted by `test_componentGateCounts_areUnchanged`; each circuit has been
verified on all 16,777,216 of its inputs and cross-checked against TAP-02's own reference
implementation.

### Series

| What | Address |
| --- | --- |
| **Series #1** | **`0x752706fF54C93C2Bd699578b31D58c459138a903`** |
| Floor claim (`sCOLL` senior) | `0xa043d6B1e9Eee24442Ac82065d287330dEcc4402` |
| Upside claim (`sCOLL` junior) | `0x4E333846a16b98cCd7926bdF81ccDA66Cc2C0511` |
| Stand-in collateral `sCOLL` (6 dec) | `0x9eF22a0cFfBB29766a5AC634B724916afa10eea3` |
| Stand-in quote `sQUOTE` (6 dec) | `0x2a3074dB80DC6e6B68Ff88EF0E56833Bcea52121` |
| Maker | `0x3Db269371064CE030856778340E2053a2d77e5fa` |
| Taker | `0xb5d5bB577EEB7F2Ada9dA72ddf8b6D313934B919` |

**The payoff is Cerebr's circuit 16** — `0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF`, 18 inputs,
9 outputs, no latches. **We did not write it, cannot change it, and have never reviewed it.** The
vault accepted it anyway, which is the point: the pin and the conservation envelope make
reviewing it unnecessary, and that is the claim
[§4.2](./ARCHITECTURE.md#42-the-separation-that-makes-an-open-instrument-set-safe) makes.
Settling against a stranger's silicon demonstrates a permissionless instrument set better than
settling against our own would. 18 bits is exactly enough to carry a BTC price in whole dollars
without the clamp engaging, so the weight moves with the real price through a function neither
side of the trade controls.

### Series #2 — the same vault, settling against our own circuit

| What | Address |
| --- | --- |
| **Series #2** | **`0x865a6a7575fA788e4C591904E694a93F605e1cC6`** |
| Floor claim (senior) | `0x7237dC2f9485D94e9D1f7F8311A98c9760C74079` |
| Upside claim (junior) | `0x00e9467F477e43b657739CC15b8Fb34A902Ec503` |
| Payoff | **circuit #2 on the Stamp processor** — `min(x, 5,000,000)`, a **$50,000.00 BTC floor** |
| Source | BTC/USD, `bits 24`, `expo -2` (cents), `cap 16,777,215` → $167,772.15 |
| Denominator | `DenomKind.Source` index 0 — the observation is its own denominator |

It reuses series #1's stand-in tokens rather than deploying new ones: they are openly mintable and
already labelled as stand-ins, and two fewer deployments is two fewer transactions of real money
for no extra proof.

**What makes this the half a reader can check all the way down.** The deployed lens reports the
netlist stored on chain as **byte-identical** to `tools/collar_btc_vectors.json` in this
repository, and names its implementation as `0x977f217887E085D298Cb3819cDAD5A0ee35F29B2` — the
same frozen interpreter series #1 pins. The same 784 bytes were compiled here, proved correct on
**all 16,777,216 inputs** against TAP-02's reference implementation, stored on chain unchanged,
and are evaluated by an interpreter whose beacon ownership has been renounced. `interpreterFrozen()`
is `true` on our own processor too: **owning the CPU does not own the beacon.**

```
BTC/USD      5,942,528 cents   ($59,425.28)
w            841392754060224873   = min(5,000,000, 5,942,528) / 5,942,528
floor share  8,413 bp
drift          925 s
```

That weight is identical, to the last digit, to the one the fork rehearsal produced before any
money moved.

**Its payoff curve, from the deployed lens, with no account:**

| BTC | weight | floor | upside | fault |
| --- | --- | --- | --- | --- |
| $40,000 | 1.000000 | 100.00% | 0.00% | 0 |
| $50,000 | 1.000000 | 100.00% | 0.00% | 0 |
| $60,000 | 0.833333 | 83.33% | 16.67% | 0 |
| $80,000 | 0.625000 | 62.50% | 37.50% | 0 |

Flat at the floor, then exactly `50,000 / price`. Series #1's curve over the same lens comes back
jagged because circuit 16 is a logic circuit, not a payoff. **The lens flatters neither.**

**How it ended.** Both legs were burned by the people who held them, at different times, from
different wallets:

```
floor   100,000,000 burned  ->  84,139,275 paid   (maker)
upside  100,000,000 burned  ->  15,860,724 paid   (taker)
                               ------------
                                 99,999,999   against a 100,000,000 deposit
left behind    1 unit        both supplies zero, settledByFallback false
```

One unit of dust, the same bound as series #1 and for the same reason: the two legs are burned
independently, so neither payout can be the other's remainder and both floor. There is no sweep,
because a sweep would be a privileged withdrawal and this protocol does not have one.

**What series #2 cost**

| | |
| --- | --- |
| Buying 0.1375 BEM | 0.017200 OKB |
| Two tape-out fees (circuits #1 and #2) | 0.002600 OKB |
| Gas, everything else | **0.000158 OKB** |
| **Total for the processor, both circuits and the whole second lifecycle** | **0.019958 OKB ≈ $1.56** |
| BEM left at that point | 0.0175 (0.0075 after the component mints that followed — see [EVIDENCE.md](./EVIDENCE.md)) |
| Taker's spend, of a 0.003 float | **0.000004 OKB** |

Setting this up produced the more useful finding, recorded as
[§16.31](./ARCHITECTURE.md#1631-the-lens-will-expose-a-mis-declared-exponent-wrong-it-cannot-and-that-is-worth-knowing):
a mis-declared `expo` settles **plausibly** rather than failing loudly, and the lens cannot catch
it, because it sweeps the already-scaled value. What protects a counterparty is that `expo` is in
the terms digest and therefore in the address — disclosure, not detection.

### Reading it as a stranger, with no wallet

`StampLens` is deployed, so the whole instrument can be read from the chain by anyone with an
RPC endpoint and no account at all. Against series #1, live:

```
terms()    collateral sCOLL (6 dec) | processor 0xB04E…93FF | circuit 16
           denomKind Constant, denomConst 511 | window 86,400 | authorFeeBps 0
health()   interpreterFrozen true | pinIntact true | phase Settled
           settledByFallback false | w 0.001956947162426614 | solvent TRUE
circuit()  nIn 18 | nOut 9 | nLatch 0 | nGates 590 | netlist 4,130 bytes
           implementation 0x977f2178… — the frozen interpreter
```

And the payoff curve, each point evaluated by **TapeOut's own interpreter** rather than modelled:

| BTC | `w` |
| --- | --- |
| $50,000 | 0.1252 |
| $54,000 | 0.0020 |
| $58,000 | 0.0020 |
| $62,000 | **0.5010** |
| $66,000 | 0.0020 |
| $70,000 | 0.0020 |
| $74,000 | 0.0020 |

No faults at any point. **The curve is jagged, and that is the honest result** — circuit 16 is a
logic circuit, not a financial payoff, so it has no business looking like a collar. The lens
reports the function that will actually settle, however strange, which is exactly the property
[§5.9](./ARCHITECTURE.md#59-stamplens--the-payoff-curve-is-the-circuit-not-a-model) claims: it is
the circuit, not a model of it. A lens that smoothed this into something plausible would be
lying.

### What it settled at

```
BTC/USD, live round         $61,876        (round timestamp 1,795,153,729)
circuit 16's numerator  ->  w = 0.001956947162426614
                            floor  19 basis points
                            upside 99.81%
observedDrift               4,399 s        the round was 73 minutes from the appointed instant
settledByFallback           false          a real observation, not the declared fallback
payouts()                   0.001956947162426614 + 0.998043052837573386 = exactly 1.0
observedProof               0xf0cb82d365a0f8a5e850cd0070ed03aebf6b040d50acb75c5206d1303308c612
```

The weight matched the fork rehearsal to the wei before anything was broadcast
(`test/fork/MainnetLive.t.sol`), which is the whole point of rehearsing: the only thing the
broadcast proved that the fork did not was that the chain agrees.

### How it ended

Both legs were claimed, each by the wallet that held it:

```
floor   100,000,000 burned by the maker  ->        195,694 paid
upside  100,000,000 burned by the taker  ->     99,804,305 paid
                                            ---------------
                                                 99,999,999   against a 100,000,000 deposit
senior totalSupply  0
junior totalSupply  0
left in the vault   1 unit
```

**Conservation held to the unit, and the one unit left behind is the predicted dust.** The two
legs are burned by different people at different times, so neither payout can be the other's
remainder and both floor independently — which is exactly the bound
[§8.3](./ARCHITECTURE.md#83-rounding-has-exactly-one-safe-direction) states and
[§16.27](./ARCHITECTURE.md#1627-the-junior-payout-is-the-remainder-and-fill-rounding-does-not-compound-wrong-twice)
corrected. There is no sweep function for that unit, because a sweep would be a privileged
withdrawal and this protocol does not have one. It stays there forever.

### What series #1 cost

| | |
| --- | --- |
| Gas across every transaction | **~24.2 M** |
| Real spend | **0.000444 OKB ≈ $0.038** |

Twelve transactions: three libraries, the deployer, the factory, the bind, the lens, two stand-in
tokens, the series, a mint, an approve, `open`, `take`, `observe`, and two claims. The taker
wallet was floated 0.003 OKB and used **0.000004** of it.

**One honest caveat, forced by X Layer's liquidity rather than by the design:**

*The collateral is a stand-in.* WBTC has about **0.002** of liquidity across every Uniswap v4
pool on X Layer — roughly **$126** — the same problem as NVDAx's 0.311. A real position in it
would move the market. `sCOLL` and `sQUOTE` are openly mintable and labelled as stand-ins.

*The second caveat is withdrawn, because it was wrong.* This file previously said a processor
could not be bought on X Layer, on the evidence of zero BEM transfers in 22,000 blocks. That
scan was broken — the RPC caps `eth_getLogs` at 100 blocks and the error was being discarded as
a zero. BEM trades in a Uniswap **v3** pool holding **2,734 BEM against 227 WOKB**, 130 swaps in
3,000 blocks, at **0.1251 OKB each** executed through its 1% fee — so the 0.10 BEM `createCPU`
charge costs **0.0125 OKB**. The Stamp processor was bought and created for **0.0172 OKB
of BEM** and the reference collar is taped out on it. The full account is in
[ARCHITECTURE.md §16.30](./ARCHITECTURE.md#1630-bem-cannot-be-bought-on-x-layer-wrong-and-both-measurements-that-said-so-were-the-same-broken-measurement).

### The Stamp processor — ours, created 20 November

| What | Address |
| --- | --- |
| **Stamp processor** (CPU #436, `isCPU` true, interpreter frozen) | `0xCc42b53B967F341534F285010F4ffF67107B958a` |
| **Stamp transistors** (ERC-1155, `mintPrice() == 0`, cap 1,000,000) | `0x168B2f9Bd80444b85783202455EFb54C7D80feD6` |
| **Circuit #1** — the reference collar, `min(x, 22,000)` over 24 bits | nIn 24, nOut 24, **nState 0**, **nGates 112** |

| Step | Cost | Transaction |
| --- | --- | --- |
| Buy 0.1375 BEM with OKB | 0.01720 OKB | `0xa94357520fd9650209d25f7b2458e5c2451c2deb52ceaed817adaac1adba0c47` |
| `createCPU` | 0.10 BEM | `0x89a7bccd4eec0d019a5878b4799d5a0434e5adffb5c031d9f708208088bd3e1f` |
| `mint(0, 112)` | 0.01 BEM | `0xf23f530c8d9677f20e3156b620745c7c9b962698474465cee7b201bd2e47d608` |
| `tapeout(netlist, 24, 24)` | 0.0013 OKB | `0xfdfd9001532fcc624d1623a9cc5a9ed421dc9c025d831faaa80d9a81b578a4a5` |
| Gas, all six transactions (the four above plus two `approve`s) | 1,642,932 ≈ 0.000033 OKB | |
| **Total** | **0.018533 OKB** and **0.11 BEM** | matches the wallet delta to the wei |

All 112 transistors were burned by the tape-out, one per gate, leaving a balance of zero. Asked
on X Layer's own interpreter, circuit #1 returns `min(x, 22,000)` at all eleven probes the
exhaustive verification recorded — including both sides of the strike and both 24-bit extremes.

Series #1 below still settles against **Cerebr's circuit 16**, and that is left exactly as it is:
settling against a stranger's circuit is the sharper demonstration of the permissionless claim,
and it is now joined rather than replaced.

---

### The component library — circuits 3, 4 and 5

| Circuit | Shape | Gates | What it is |
| --- | --- | --- | --- |
| **#3** `cmp24` | 48 in, 1 out | 312 | `a < b` for two 24-bit operands |
| **#4** `mux24` | 49 in, 24 out | 73 | `s ? a : b`, bitwise |
| **#5** `min24` | 48 in, 24 out | **385 reported** | composed from #3 and #4 — 353 bytes, no gates of its own |

| Step | Cost | Transaction |
| --- | --- | --- |
| Mint 385 transistors (one transaction, `mintPrice` 0) | 0.01 BEM | `0x54cdf2dae5c7794871883ac0ec458e022ca85207d03a3a4beba1f366101c000a` |
| Tape out `cmp24` | 0.0013 OKB | `0x887cf34e56316cccff90d744134e9067da768ba922b0692b89d3636231f8dad1` |
| Tape out `mux24` | 0.0013 OKB | `0x469df7bf1eb2e923133e840ec3aecbe3baec0445f3e53637b8fe9e934e383a48` |
| Tape out the **composed** `min24` | 0.0013 OKB, **0 transistors, 0 BEM** | `0xab54a5cbf0b62e6b08194314bec3aca07b30e9eb05ad2ab95c6ac344a419adff` |

`circuitInfo(5)` reports **385** — the fully resolved count through both references, not the local
zero — and X Layer's own interpreter computes `min(a, b)` at every probe including both 24-bit
extremes. Composition is free only at full generality, though: a composed *collar* runs 385 gates
against a monolithic 112, which is why series #2 settles against circuit #2 and not circuit #5.

### Series #3 — a standing offer, created 23 November

The first two series are finished: minted, taken, observed, both legs claimed. This one exists
only to stay **open**, so that reading is not the only thing a stranger can do with the protocol.

| | |
| --- | --- |
| Series | `0xeB8A7e010E725026a0d5D51545e139213FAC8d70` |
| Floor claim | `0x6fbFAd1e1C9BF1A229EB258D095d4753326e782d` |
| Upside claim | `0x00DE90F1185186143C9426cb07892f793a129046` |
| Payoff | circuit **#2** on the Stamp processor — the $50,000 BTC collar, the same one series #2 settled against |
| Create | `0xa157bb007fe568e028a0e5367a290c6d27b8d1d7a6383a364d5b2a0a2f2ea75b` |
| Mint the collateral | `0x70de5a94b84d667128ad78f9e9708e787c59764514c98997274331d4bbf39eae` |
| Approve | `0x14fe24cf0d87c714f20fcd0745a089cfd8226cfaa52cf58390e05d65d9bf8be5` |
| Open the offer | `0xa4d9f1edfc1d93e185715c366c2651c688105e35e9e424bf1701c0d951ea052a` |
| Resting **at creation** | **995 legs**, ask **1 sQUOTE** per whole leg, quote `0x2a3074dB80DC6e6B68Ff88EF0E56833Bcea52121`. Topped up to **1,004.95** later the same week — see "Keeping the floor, exercised" below |
| `observeAt` | `1803193377` — **2027-02-21T07:02:57Z** |
| `authorFeeBps` | **50**, the protocol maximum of 0.50% |
| Cost | 0.000164 OKB |

```
deposited    1,000.000000 sCOLL
legs minted    995.000000     <- 5.000000 taken as the author fee, paid to ownerOf(circuit 2)
```

Series 1 and 2 set `authorFeeBps` to zero, so this is the only place the author-fee path is
visible on chain. **We hold circuit 2, so here the fee returns to us** — stated plainly, because
the claim being made is that the path *runs* without privilege, not that we earned anything.

Anyone can take part of this offer: the quote asset has a permissionless `mint(address,uint256)`,
so no permission of ours is involved at any step. `./verify.sh` fails if the series closes or the
offer empties.

### The site

**<https://xstamp.vercel.app>** — the application in `web/`: four pages, no backend. It
discovers the instruments from the factory, reads them through the deployed lens, and plots each
payoff curve from the circuit's own answers.

Reads go through Multicall3 at the canonical address, so a page load is one `eth_call` whatever
the number of instruments. Payoff curves are deliberately excluded from that: `aggregate3` runs
its calls inside a single `eth_call` against a single 50,000,000 gas cap, and series #1's 33-point
curve alone is 45,351,354 of it. Each curve is its own request, with a budget that degrades to a
coarser sweep rather than failing.

`site/index.html` is the earlier single-file version. It is still in the repository and still
driven against the live chain by `tools/site_check.mjs`, but it is no longer what is deployed —
not to Vercel, and, since the second publication on 30 November, not to DeWEB either. **Both
live copies are built from `web/`**, so there is one site rather than two that disagree.

Three things on it are not reading:

- **Price it yourself** — a settlement price goes to `StampLens.payoffCurve(series, p, p, 1)`,
  which runs the netlist on TapeOut's interpreter and returns the weight. The same call the vault
  makes. No wallet, nothing moves.
- **Take the live offer** — connect, mint the stand-in quote token from its own public faucet,
  approve, take part of series #3. `maxCost` is the exact quoted cost rather than a blank cheque.

- **Verify** — `/verify` re-runs thirteen of `verify.sh`'s assertions as live `eth_call`s in the
  reader's own browser, each stating its expectation before it runs and handing over the `cast`
  command that made it.

The page never holds a key; each button builds one transaction and hands it to the wallet. It
also sends `frame-ancestors 'none'` and `X-Frame-Options: DENY`, because a dapp inside somebody
else's iframe is how a signature gets taken from a person who thought they were pressing something
else. `verify.sh` checks both.
`tools/site_check.mjs` drives the page's own JavaScript against live X Layer in Node — 53 checks,
including hostile input — and `./verify.sh` runs it.

### DeWEB and TapeSend — built, and not live, for two different reasons

| | |
| --- | --- |
| **DeWEB term sheet** | `tools/termsheet.py publish --series <addr>` prints the three ready-to-sign commands, and the rendered page's SHA-256 already matches the chain's `termsDigest`. **Not published by argument, not by ordering** — see [§2.10](./ARCHITECTURE.md#210-why-the-term-sheet-is-derived-from-the-chain-not-published-to-it). If it is ever wanted: **0.08 OKB once (≈ $6.73)** for circuit #2's container, the name free (`monthlyFee()` is 0), and one `putFile` carrying 3,349 bytes — no chunking, ~$0.004 of gas. The maker holds **0.040650 OKB**, so the top-up would be **0.03935 OKB**, not the cost. |
| **TapeSend receipt** | `tools/tapesend.py notify --series <addr>` builds the whole message and **refuses to send**. TAP-10 §13.8 accepts the hub only when its implementation slot holds the address the TAP lists as Current; X Layer's holds `0xf6b86f44…9261` where TAP-10 lists `0xdCC57797…F9C6`. See [§16.34](./ARCHITECTURE.md#1634-tapesends-hub-on-x-layer-is-not-the-implementation-tap-10-lists). **Not ours to fix.** |

Both want the **same** container opened — circuit #2's, at
`0x2F1af447a9F74d8D1948B06a3f93b0625bd3925D` — so one 0.08 OKB payment unlocks the DeWEB half.
The TapeSend half stays shut regardless, by the specification's own rule.

### One divergence between this repository and the chain, stated

The deployed `StampFactory` predates finding **A-2** in [AUDIT.md](./AUDIT.md): `src/` now wraps
the container-opener call so a broken opener cannot block series creation, and the live factory
still calls it plainly. It is **not** being redeployed, and the reason is measurable rather than
convenient: the live opener `0x536adD8F30f03b69f6fbF29d425A816A0dC50106` is 2,604 bytes, is not an
ERC-1967 proxy (its implementation slot reads zero) and exposes no `owner()`, so its code is fixed
and cannot begin reverting. The two live series are unaffected either way — `container` is
metadata that no settlement or claim path touches.

`./verify.sh` checks the deployed factory's size and its bindings but **not** that its bytecode
matches `src/`, so nothing automated detects this. Closing that properly needs reproducible
builds; until then it is written here.

## Dependencies — live, and re-checked by `./verify.sh` on every run

These are not ours. They are the contracts the design rests on, and the reason the
specification's claims are checkable rather than remembered.

| What | Address | Why it matters |
| --- | --- | --- |
| TapeOut processor factory | `0x1f09DAeFA827f02CBb40967cc91b259763760761` | mints processors; still **unsealed**, which is why pinning is per instrument |
| **Circuit beacon** | `0xf70d1ed4f62CF3780157B0b421b7E2F45bD0991C` | `owner() == 0x0` — ownership renounced, so the interpreter cannot be swapped |
| **Circuit implementation** | `0x977f217887E085D298Cb3819cDAD5A0ee35F29B2` | the frozen interpreter every series pins |
| Transistor beacon | `0x1059ad62cabb6a6925bb65aa617300556c60a51b` | also ownerless |
| Transistor implementation | `0x265bf10faB9ddEC0eE0A649C6B9DB845f1b9a06b` | frozen |
| Container opener | `0x536adD8F30f03b69f6fbF29d425A816A0dC50106` | ERC-6551 container per circuit |
| ERC-6551 registry | `0x000000006551c19487814612e58FE06813775758` | the canonical one |
| Chainlink BTC/USD feed | `0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4` | 8 decimals; the only usable push feed on X Layer today |
| Chainlink Data Streams verifier | `0xcE73c8ad08CBDEaCa6078BF0627C8fe0a9a536E7` | free, no access controller — the intended equities path (build step 11) |
| WBTC | `0xEA034fb02eB1808C2cc3adbC15f447B93CbE08e1` | 8 decimals; the rehearsal's collateral |
| USDC | `0x74b7F16337b8972027F6196A17a631aC6dE26d22` | 6 decimals; the quote asset |
| BEM | `0x60e62Efa9405d6873C5deaBD4E6CC91c25363952` | pays for processors and transistors |
| NVDAx | `0xc845b2894dBddd03858fd2D643B4eF725fE0849d` | 18 decimals; no meaningful local liquidity (0.311 in the v4 singleton) |

---

## How the session runs

Three phases, in this order, each printing what the next one needs. Three short transactions
rather than one long one that can half-fail — and each has been rehearsed against a fork of
mainnet head by `test/fork/DeployScript.t.sol`.

```sh
make deploy-tapeout ACCOUNT=<name>   # creates the CPU, mints transistors, tapes out a circuit
make deploy-stamp   ACCOUNT=<name>   # SeriesDeployer + StampFactory, then binds them
FACTORY=0x.. PROCESSOR=0x.. CIRCUIT_ID=1 OBSERVE_AT=<unix> \
  make deploy-series ACCOUNT=<name>  # one series over a collateral
```

Run any phase without `ACCOUNT` to simulate it against mainnet state and broadcast nothing.
The script refuses any chain but 196.

### What it costs

Measured on a fork in `test/fork/MainnetSequence.t.sol` and
`test/fork/DeployScript.t.sol`:

| Phase | Gas | Fees |
| --- | --- | --- |
| tapeout | ~1.9 M | 0.10 BEM (CPU) + 0.01 BEM (mint) + 0.0013 OKB (tape-out) |
| stamp | ~12.5 M | — |
| series | ~4 M | — |

`mintPrice` is a `createCPU` parameter and is set to 0, so minting transistors costs only the
0.01 BEM protocol fee rather than the per-gate price a post-migration CPU would charge.

## 25 November 2026 — a real tokenised equity

| What | Address / hash |
| --- | --- |
| `StampPriceAttestor` — NVDA/USD, author-operated and says so on chain | `0xeC6799ADF9779Ca3709c372bba507aFaeDAeC4E8` |
| deploy | `0x079f8943fe48f52f6fc24d46df8fd068f33afc671d5bb3cc2a771df1be7a4f1b` |
| first attested price — $154.59, round 1 | `0xa7b685936d3fbc4569e2e9a5e3f8e7e22cef5ec8e6650c922ec550615ed1c7a4` |
| BEM top-up, Uniswap v3 BEM/WOKB 1% tier | `0x49590b6e1a1c3e4db6f0f8decd816569360d653a8725655d4ade1f75ca1d6420` |
| circuit **#6** — `min(x, 15600)`, the $156.00 NVDA collar | `0x4f9ea3e214ee21db21ba728b6a53ef57b8a247552d7f3ebd10017cba1e8a5998` |
| **series #4** — real wNVDAx collateral | `0xEC10A1C759B7Ba6d292E2fa6DaBe08040f8c04ad` |
| **series #5** — the OKB collar, settles against **Chainlink** `OKB / USD` | `0xD1b9a66A8f8377Ad2bbcc4F5c4a5Cb01028199AD` |
| series #5 floor / upside claims | `0x12a9eBF88D224700E43Cd09CB2d1eDF0AEAE0329` / `0x6e0B889559Ba61B9CeB5FdBf4FBD837e27C95933` |
| Chainlink `OKB / USD` (8 decimals, `description()` returns "OKB / USD") | `0x4Ff345b18a2bF894F8627F41501FBf30d5C5e7BE` |
| circuit **#7** `min(x, 7,000)` on CPU #436 — 113 gates, 791 bytes, taped out 27 Nov | mint `0xad29d174a8782e587edd5408c94bb8d0d4ca02f4eff61f8afe9395f1b2d5c822`, tape-out `0x84c707e15d5609748ae40a46d4f6e2fcf8255d4f5933b930d2cbb8f10ee126aa` |
| series #4 create | `0xa56c35f9c9fe2c6b318dcb559fdae84cb85ccb21be2fe71ee45f07e2c062460d` |
| series #4 mint + open | `0xac0b937cc6635d7c894f0da7edd73e1e79b463b9c3673ad9c9a97ed89039df2b` |
| wNVDAx (the **wrapper** — raw NVDAx rebases via `multiplier()`) | `0xa8ddb5Cd96b5222AFe198316E9A57CAA642850D5` |
| Chainlink OKB/USD, free to read, 8 decimals | `0x4Ff345b18a2bF894F8627F41501FBf30d5C5e7BE` |

Circuit #6 was proved on all 16,777,216 inputs before it was taped out, and X Layer's own
interpreter agrees on both sides of the strike:

```sh
cast call $CPU "eval(uint256,bytes)(bytes)" 6 0x623c00 ...   # 0x623c00  15,458 passes through
cast call $CPU "eval(uint256,bytes)(bytes)" 6 0x204e00 ...   # 0xf03c00  20,000 clamps to 15,600
```

The author fee fired on a real equity: **13,241,584,659,653,276** deposited,
**13,175,376,736,355,010** of claims minted, the difference of **66,207,923,298,266** being
exactly 0.50% to `ownerOf(6)`.

Series #4 declares an oracle we operate, because every third-party equity price on X Layer
is closed — eight routes, measured, in `ORACLE_ROUTES` and on `/proof#oracle`.

### Keeping the floor, exercised

`open(amount, askPerLeg, quote)` mints both legs, hands the senior to the caller and escrows
the junior at the caller's own price — so "keep the floor, sell the upside" is one call the
contract always had, and was only ever missing from the page.

| | |
| --- | --- |
| `open(10 sCOLL, 1 sQUOTE, sQUOTE)` on series #3 | [`0x69ce8609…`](https://www.okx.com/web3/explorer/xlayer/tx/0x69ce86091e92648c0ff2e280c36e60b0eae01e42d165b82ce3b14f4494da4e9c) |
| gas | 109,355 |
| minted | 9.95 of each leg — 10 sCOLL in, **0.05 to `ownerOf(2)`**, exactly 0.50% |
| the offer | 995,000,000 → **1,004,950,000** units |
| the floor | stayed with the maker: `senior.balanceOf(maker)` = 1,004,950,000 |

The collateral is `sCOLL`, whose `mint` is public, so a reader can hold a real floor claim on
a real vault for the price of gas.

## 30 November 2026 — the site, published on chain

The application in `web/` is served from circuit #2's own ERC-6551 container, on X Layer, with
no host. **The whole site, not a reduced copy**: every page, every JavaScript chunk, the
stylesheet, and a prerendered page for each of the five instruments.

| | |
| --- | --- |
| **On-chain name** | **`2.2.436.tape`** — circuit #2 · area code 2 (X Layer) · processor #436 |
| **URL** | `tape://2.2.436.tape/` · gateway [`2-2-436.tapekit.org`](https://2-2-436.tapekit.org/) |
| Container (ERC-6551) | [`0x2F1af447a9F74d8D1948B06a3f93b0625bd3925D`](https://www.okx.com/web3/explorer/xlayer/address/0x2F1af447a9F74d8D1948B06a3f93b0625bd3925D) |
| Published | **53 files, 1,857,554 bytes**, from `DEWEB=1 next build` |
| Manifest | [`deweb.json`](./deweb.json) — every path with the SHA-256 of its bytes |
| Name paid until | **2027-11-25** (12 months; `monthlyFee()` is 0, so the name itself is free) |
| Cost | **0.08 OKB** container, once ([`0x802420e7…`](https://www.okx.com/web3/explorer/xlayer/tx/0x802420e76ffcbded4da8134a928a5d346021390107b275cb997a68b015fdec78)), plus **0.009926 OKB** of gas: 111 transactions for the first pass (429,233,179 gas), then 25 files republished (67,065,523) and 3 orphans removed |

The first publication, earlier the same day, was the legacy single-file page
(`site/index.html`, 62,532 bytes, three chunks). It worked, and it was the wrong artifact: a
judge opening `2-2-436.tapekit.org` saw an **older site** than the one at
`xstamp.vercel.app`, with a different headline. Two sites claiming to be the same project
is worse than one site, so the container now holds the real application and `index.html` was
replaced in the final transaction of the run.

### How it is published, and why in that order

`tools/deweb_manifest.py` writes [`deweb.json`](./deweb.json) from `web/out/`, which is a build
artifact and is not committed — the manifest is the join that lets `./verify.sh` tell whether
the copy on chain is the copy this repository builds.

The publisher writes **`index.html` last**. Every other file goes up first, so a run that stops
for any reason — gas, a flaky node — leaves the previous working entry point in place rather
than a half-published site. It is also resumable: each file's declared SHA-256 is read from the
chain before anything is sent, and a file that already matches is skipped. The first run reported `published 53, skipped 0, gas 429,233,179` with zero retries; a second,
after a change to `web/lib/facts.ts`, reported `published 25, skipped 28` — the skips being
files it read back from the chain and found already correct.

**A container is a directory, not a deployment.** Nothing removes a file because the next build
stopped emitting it, so three paths from the previous build id were deleted explicitly with
`removeFile`, and `pathCount` is 53 against a manifest of 53 rather than 56 against 53.

The DeWEB build also pins `generateBuildId`. Next puts a fresh build id in every page and in
`_next/static/<id>/…`, so rebuilding **identical source** churned 25 of 53 files and would have
cost a republish every time. Chunk filenames already carry content hashes, which is what
actually busts caches, so the id is fixed and an unchanged rebuild now produces byte-identical
output. The Vercel build keeps the default.

### Where the time actually went

Measured before changing anything, because "it feels slow" names a symptom and not a cause.
Three things were costing real time and only one of them was the code.

| | Was | Now |
| --- | --- | --- |
| Chain reads on first paint | **4 sequential round trips** — count, then addresses, then the per-series reads, then the sources. The last one started **1.66 s** after the first | **2**, issued as two parallel waves. The last starts **0.33 s** after the first |
| The HTML document, first request after a deploy | **10.1 s** — a cold edge cache, paid by whoever arrives first | **0.13–0.28 s**, because `tools/warm.sh` fills it on purpose |
| `lenis`, the smooth-scroll library | in the 151 KB motion chunk on the critical path of **every** page, to smooth a scroll that has not happened yet | its own chunk, imported inside the effect, fetched after mount |

`readAllSeries` is the interesting one. Both limits that forced it into four steps are soft:
`seriesAt(i)` past the end and `sourceAt(k)` past a series' count both simply fail, and
`allowFailure` turns a failure into a `null` rather than an exception. So the counts can be
read in the **same batch** as the values they would have gated, by asking for more than can
exist and discarding what did not answer. Its own docstring had claimed "two requests" for
weeks while the code did four.

The RPC endpoints were measured rather than assumed, and the order in `lib/chain.ts` turned out
to be a genuine ranking — `xlayerrpc.okx.com` ~215 ms, `rpc.xlayer.tech` ~390–590 ms,
`xlayer.drpc.org` ~410–740 ms. What the single transport did not give was a second chance, so
it is a `fallback` across all three now: one operator rate-limiting a visitor during judging no
longer takes the site with it.

**A unit probe is not a test of an offer.** Reading `lens.offer(series, maker, 1)` to decide
whether an offer is takeable worked for the 6-decimal collaterals and silently failed for
series #4: against an 18-decimal `wNVDAx`, `mulDiv(1, askPerLeg, 1e18)` floors to **zero**, and
the vault refuses a zero-cost fill — correctly, since it would drain an offer for free. The
lens was right about the question it was asked and the question was wrong, so the landing page
counted **two** resting offers while three were resting. Takeability of an *offer* is now
derived from the three conditions `take` enforces that do not depend on size: something
escrowed, the series Open, `observeAt` not passed.

### Writing index.html last is necessary and not sufficient

The publisher writes the entry point last so that a run which stops early leaves the previous
working page in place. That held: a later run ran out of gas on `index.html` itself and the
gateway kept serving the previous copy, intact.

**The gap is inside a multi-chunk file.** `putFile` replaces the file and writes chunk 0
immediately, so between that transaction and the final `appendChunk` the entry point is
*truncated* — on the next run the balance covered `putFile` and not the 1,362-byte append, and
`index.html` sat on chain at 24,000 of its 25,362 bytes until the append landed a minute later.
Nothing else was wrong and no other file was touched, but for that minute the site was broken,
and the ordering rule did not prevent it.

Two things follow, both now true of the tooling:

1. **Size `--gas-limit` against the balance, not against expected usage.** A transaction is
   rejected when `gasLimit × gasPrice` exceeds the balance even if it would have used a tenth of
   it, and the reservation observed here was twice the limit passed. The limit came down from
   8,000,000 to 6,000,000, and the 1,362-byte append went through at 900,000 — using 459,208.
2. **An entry point that fits in one chunk has no such window.** `putFile` is then atomic for
   that file. 25,362 bytes is 1,362 over the 24,000-byte limit, which is worth knowing before a
   run rather than during one.

### What had to change in the application

`output: "export"` is selected by `DEWEB=1` in `web/next.config.mjs`, so the Vercel build is
untouched — it keeps its security headers and its `/verify` → `/proof` redirect, neither of
which a static host can apply. Two things the export forced:

1. **`/orders/[series]` needed `generateStaticParams`.** It was a client component, which is
   not allowed to export one, so the route is now a server shell that lists the known series
   and renders the client view. Every instrument has a real file on chain instead of being
   generated on request.
2. **Assets resolve from the origin root** (`/_next/static/…`), which is exactly what a gateway
   subdomain and a native `tape://` origin both give.

### What the gateway's own status page reports

TAP-10 §8.8 requires every site to expose `/.tape/status`. Loading the landing page reads 36
files, and the status page lists each one **verified against chain**, under the name paid to
25/11/2027 on processor **#436 · Stamp**.

Checked in a real browser rather than assumed: the Service Worker takes control, and `/`,
`/app/`, `/how/`, `/orders/`, `/proof/` and `/orders/0xD1b9…99AD/` all render from the chain —
the last of those being series #5's own page.

