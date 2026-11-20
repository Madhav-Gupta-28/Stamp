# Stamp

**Sell the half of your position you don't want, under terms neither side can change.**

You hold a tokenised stock. You want to keep the downside protection and sell the
upside above a strike. Stamp lets you post exactly that offer, at a price you set,
and anyone can take it — and settles it against a payoff that is a **taped-out
circuit**, not a contract. A netlist has no opcode that could read the clock, see
the caller or touch storage, and the interpreter that runs it has no owner. So
neither side can change the terms afterwards, and the vault can accept an
instrument written by a stranger with no whitelist, no review, no bond and no
curator.

There is no pool, no market maker and no liquidity assumption. There are two
people who disagree about a price, and a chip that settles between them.

> *"So I deposit one token and get two, and then go sell one?"* No — that is a
> split-token vault, and it needs a market this chain does not have (**0.311
> NVDAx** across every Uniswap v4 pool, measured). Stamp creates the two legs
> **as a trade**: a maker names a price, a taker pays it, and both sides hold the
> leg they chose. See [§2.9](./ARCHITECTURE.md#29-a-counterparty-not-a-market).

> **[ARCHITECTURE.md](./ARCHITECTURE.md) is the specification.** It is complete
> enough to build this project from an empty directory, every number in it was read
> from X Layer mainnet at a pinned block, and §16 lists every claim this project got
> wrong and how it was caught. Read that, not this.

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

## Read it in a browser

**<https://stamp-xlayer.vercel.app>**

One static file. No backend, no keys, no wallet, no account — every figure on it is an `eth_call`
made from your own browser against a public X Layer node. It finds the instruments by asking the
factory, reads them through the deployed lens, and plots each payoff curve by sweeping the circuit
around the feed's live price. Put the two side by side and you can see the lens is not flattering
anything: series #2's curve is a clean collar, series #1's is jagged.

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

## Check it yourself, in one command

```sh
./verify.sh            # the repository's own proofs, plus every pinned X Layer fact
./verify.sh --offline  # the local proofs alone, no RPC
./verify.sh --full     # adds the 430-processor census and TAP-02 conformance (~8 min)
```

It re-checks the **live deployment** too — thirteen of those checks are against mainnet: that the
factory and deployer are bound to each other and to the real TapeOut factory, that series #1
still pins an ownerless interpreter and an intact circuit, that both claim supplies are zero and
**exactly one unit of dust** remains, and that the lens still evaluates the payoff curve without
faults.

**77 checks, and it passes** (80 with `--full`). It exits non-zero on any divergence, so the claims in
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
| `tools/census.py` | All 430 processors: code size, embedded beacon, distinct code prefixes. | 430/430 |
| `tools/conform.py` | The TAP-02 conformance run, on X Layer, for the first time. | 37/37 |

```
forge test
211 passed, 0 failed          # against real X Layer mainnet state, nothing mocked
                             # except the tamper cases, which exist to prove the pins fire
                             # 69 of them are an audit of the libraries: see ARCHITECTURE.md 12.0
```

The vault exists and settles a real collar: at `S = $250` against a `$220` strike it
records `w = 0.88`, and the floor and upside claims pay `0.88` and `0.12` of the
collateral with nothing stranded. Still to come is the on-chain deployment and the
DeWEB term sheet.
[§13](./ARCHITECTURE.md#13-build-order) is the order the rest goes in.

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
inside every processor proxy is a bytecode immutable rather than a storage slot. So
the interpreter is frozen for all 430 processors, nobody can change it, and TAP-02's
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
**Arka**, our own prior work, and are credited in
[§2.7](./ARCHITECTURE.md#27-honest-prior-art).
