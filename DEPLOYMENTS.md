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

### What the whole thing cost

| | |
| --- | --- |
| Gas across every transaction | **~24.2 M** |
| Real spend | **0.000444 OKB ≈ $0.038** |
| Of the 0.1 OKB funded | **0.0966 left** |

Twelve transactions: three libraries, the deployer, the factory, the bind, the lens, two stand-in
tokens, the series, a mint, an approve, `open`, `take`, `observe`, and two claims. The taker
wallet was floated 0.003 OKB and used **0.000004** of it.

**Two honest caveats, both forced by X Layer's liquidity rather than by the design:**

*The collateral is a stand-in.* WBTC has about **0.002** of liquidity across every Uniswap v4
pool on X Layer — roughly **$126** — the same problem as NVDAx's 0.311. A real position in it
would move the market. `sCOLL` and `sQUOTE` are openly mintable and labelled as stand-ins.

*The processor is not ours.* Creating one costs **0.10 BEM**, and BEM recorded **zero transfers
on X Layer in 22,000 blocks** (about twelve hours) while its only venue is a Uniswap v4 pool
sitting at a price boundary. It trades properly on BNB Chain — $11.77 against $155,000 of
PancakeSwap liquidity — so the fix is to buy there and bridge the LayerZero OFT, not to swap on
X Layer. Cerebr's own transistors cannot substitute: minting them reverts with `"supply cap"`,
for anyone, at any price.

---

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
