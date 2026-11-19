# Deployments

Every address Stamp has on chain, and the transaction that put it there.

**Nothing is deployed yet.** This file is the record the mainnet session fills, and it is
committed empty-but-structured on purpose: a deployment log written afterwards is a deployment
log written from memory. The dependencies below are already live and already verified — the
things this project does not deploy but does depend on — and `./verify.sh` re-checks every one of
them against the chain on every run.

---

## X Layer mainnet (chain 196)

### Stamp

| What | Address | Transaction | Deployed |
| --- | --- | --- | --- |
| `SeriesDeployer` | — | — | — |
| `StampFactory` | — | — | — |
| `StampLens` | — | — | — |
| `Observation` (library) | — | — | — |
| `CircuitPin` (library) | — | — | — |
| `PayoffCircuit` (library) | — | — | — |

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

| Series | Collateral | Payoff | Observation | `observeAt` | Address |
| --- | --- | --- | --- | --- | --- |
| — | — | — | — | — | — |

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
