import { defineChain } from "viem";

/**
 * Multicall3, at the address it holds on every chain that has it -- X Layer
 * included. **This was measured, not assumed**, and it is the single most
 * important fact in this file.
 *
 * The page it replaces could not use it. It was one static file with no build
 * step, so it hand-rolled JSON-RPC batching, and X Layer's public nodes impose
 * two rules on that which cost real debugging to find: a batch of more than ten
 * calls is refused outright, and a batch reply comes back **without the `id`
 * field**, so an id-keyed lookup matches nothing and every value reads as
 * missing. Both are worked around in `site/index.html`, correctly and at length.
 *
 * Through Multicall3 neither rule applies, because a page load stops being a
 * batch of JSON-RPC calls and becomes one `eth_call`. The limit that remains is
 * the node's `eth_call` gas cap of 50,000,000, which is far away for ordinary
 * reads: 500 `lens.health` calls in a single request answered in ~400 ms
 * against all three endpoints.
 *
 * It is **not** far away for `payoffCurve`. See `lib/curve.ts`.
 */
export const MULTICALL3 = "0xcA11bde05977b3631167028862bE2a173976CA11" as const;

/**
 * The node's `eth_call` gas cap, measured on all three endpoints: 1,000
 * `health` calls in one aggregate3 returns
 * `out of gas: gas required exceeds: 50000000`.
 */
export const ETH_CALL_GAS_CAP = 50_000_000;

/**
 * Three endpoints, tried in order. Any one of them answers every read on this
 * site; the list exists so that one operator rate-limiting a visitor is not an
 * outage. **Adding one here means adding it to `connect-src` in
 * next.config.mjs**, or the browser blocks it.
 */
export const RPCS = [
  "https://xlayerrpc.okx.com",
  "https://rpc.xlayer.tech",
  "https://xlayer.drpc.org",
] as const;

export const xLayer = defineChain({
  id: 196,
  name: "X Layer",
  nativeCurrency: { name: "OKB", symbol: "OKB", decimals: 18 },
  rpcUrls: { default: { http: [...RPCS] } },
  blockExplorers: {
    default: { name: "OKX Explorer", url: "https://www.okx.com/web3/explorer/xlayer" },
  },
  contracts: { multicall3: { address: MULTICALL3 } },
});

/* ---- Stamp, deployed 20 November 2026. See DEPLOYMENTS.md. ------------------------------ */

/** Permissionless, deterministic series creation. No owner, no registry approval. */
export const FACTORY = "0x162942242A8DFED144fD7a756AA8c6c6849f999C" as const;
export const DEPLOYER = "0x58a446b2D88eD67ac4151C50756E80E64D5D8fE4" as const;

/** Read-only aggregation. Every figure on this site comes through it. */
export const LENS = "0xeC6dD80879aC41aDbC2e3c9d7a6f5DE4Fa669De7" as const;

export const LIBRARIES = {
  CircuitPin: "0x062e3353Dc346d4E9E8218747212166f6F5D1DA9",
  Observation: "0x0C100601F9fDD570bdc8e3206F3BaB5279453db2",
  PayoffCircuit: "0xC16dbB9a2a95D46555266e84ac6AC6eAa33449da",
} as const;

/* ---- TapeOut ---------------------------------------------------------------------------- */

/** CPU #436, ours, created on mainnet. Circuits #1-#5 are taped out on it. */
export const STAMP_CPU = "0xCc42b53B967F341534F285010F4ffF67107B958a" as const;

/** Transistors for our own processor, with `mintPrice` set to zero. */
export const STAMP_TRANSISTORS = "0x168B2f9Bd80444b85783202455EFb54C7D80feD6" as const;

/**
 * Cerebr's processor. Series #1 settles against its circuit 16 -- a circuit we
 * did not write, cannot change and have never reviewed. That is the point of it.
 */
export const CEREBR = "0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF" as const;

/**
 * The circuit beacon whose ownership was renounced on 22 October 2026, which is
 * why every published description of TapeOut -- including TAP-02, TAP-10 and
 * Cerebr's own README -- is out of date about whether an interpreter can be
 * replaced. `/verify` re-reads `owner()` in the visitor's browser.
 */
export const CIRCUIT_BEACON = "0xf70d1ed4f62CF3780157B0b421b7E2F45bD0991C" as const;

/* ---- the five instruments that exist ---------------------------------------------------- */

/**
 * The series are **discovered from the factory**, not read from here: this list
 * is for naming and for the static event history, and a sixth series would
 * appear on the site without touching this file. `seriesCount()` is the source
 * of truth.
 *
 * `line` is the one sentence the landing page prints under a settled series. It
 * lives here, per series, because the page used to choose between two hardcoded
 * sentences with `circuitId === 16n ? ... : "our own $50,000 collar"` -- which
 * silently labelled **every** other settled series a $50,000 BTC collar. Series
 * #5 settles on 1 December, inside the judging window, and would have arrived on
 * the page wearing series #2's name.
 */
export const KNOWN_SERIES = [
  {
    n: 1,
    addr: "0x752706fF54C93C2Bd699578b31D58c459138a903",
    title: "Cerebr's circuit 16",
    line: "A payoff a stranger wrote. We have never read it.",
    blurb:
      "A payoff we did not write, cannot change and have never read. Settled against the live " +
      "BTC/USD round at $61,876. Its curve comes back jagged, because circuit 16 really is " +
      "jagged — it is a logic circuit, not a financial payoff.",
  },
  {
    n: 2,
    addr: "0x865a6a7575fA788e4C591904E694a93F605e1cC6",
    title: "The $50,000 BTC collar",
    line: "Our own collar, proved on all 16,777,216 inputs first.",
    blurb:
      "Circuit #2 on our own processor: min(x, 5,000,000) over 24 bits, proved correct on all " +
      "16,777,216 inputs before it was taped out. Settled at $59,425.28 -> w = 0.8413927540602248" +
      "73, identical to the fork rehearsal's last digit.",
  },
  {
    n: 3,
    addr: "0xeB8A7e010E725026a0d5D51545e139213FAC8d70",
    title: "The standing offer",
    line: "The same collar, still open, so there is something to take.",
    blurb:
      "The same $50,000 collar, open until 21 February 2027 with 1,004.95 legs resting at 1 sQUOTE " +
      "each. It exists so that there is something to take today: series 1 and 2 are finished " +
      "lifecycles, which prove the mechanism and prove nothing to someone who arrives now.",
  },
  {
    n: 4,
    addr: "0xEC10A1C759B7Ba6d292E2fa6DaBe08040f8c04ad",
    title: "The $156.00 NVIDIA collar",
    line: "Real wrapped NVIDIA, split at $156.00.",
    blurb:
      "Real wrapped NVIDIA stock as collateral, not a stand-in. Circuit #6 on our own " +
      "processor: min(x, 15,600) over 24 bits, proved on all 16,777,216 inputs before it was " +
      "taped out. Its price source is an oracle WE operate and say so — every third-party " +
      "equity price on X Layer is paywalled or absent, which is measured rather than asserted.",
  },
  {
    n: 5,
    addr: "0xD1b9a66A8f8377Ad2bbcc4F5c4a5Cb01028199AD",
    title: "The $70.00 OKB collar",
    line: "Settles against Chainlink. No oracle of ours anywhere in it.",
    blurb:
      "The instrument that needs nothing we control. Circuit #7 on our own processor: " +
      "min(x, 7,000) over 24 bits, proved on all 16,777,216 inputs and then asked again on X " +
      "Layer's own interpreter. It settles against Chainlink OKB/USD — free to read and open " +
      "to anyone — so unlike series #4 its weakest external link is Chainlink's DON and " +
      "nothing of ours. It observes on 1 December, which is why it, and not series #3, can " +
      "complete a third lifecycle inside the event.",
  },
] as const;

/**
 * The NVDA attestation oracle, deployed 2026-11-25.
 *
 * Author-operated, and it says so itself: `description()` returns
 * "NVDA / USD (Stamp first-party attestation, NOT a decentralised oracle)". It exists
 * because every third-party equity price on X Layer is closed -- Data Streams is $150/mo,
 * the push feeds are crypto only, Pyth is not deployed, RedStone's gateway answers 403.
 * No owner, no pause, no transfer; append-only rounds; 300 bps move cap.
 */
export const NVDA_ATTESTOR = "0xeC6799ADF9779Ca3709c372bba507aFaeDAeC4E8" as const;

/**
 * Circuit #6 on CPU #436: the $156.00 NVDA collar, `min(x, 15600)` over 24 bits.
 *
 * 112 gates, 784 bytes, 0 latches. Proved on all 16,777,216 inputs before it was taped out,
 * and X Layer's own interpreter agrees on both sides of the strike:
 *   eval(6, 0x623c00) -> 0x623c00   15,458 passes through
 *   eval(6, 0x204e00) -> 0xf03c00   20,000 clamps to 15,600
 * The maker holds its NFT, so the author fee on anything built against it accrues here.
 */
export const NVDA_CIRCUIT_ID = 6;

/** Wrapped NVIDIA xStock. The WRAPPER, because raw NVDAx rebases via `multiplier()`. */
/**
 * The rebasing NVIDIA stock token, and the Uniswap v4 singleton.
 *
 * Both are here so the site can MEASURE the thing it claims rather than printing a figure
 * somebody typed. v4 keeps every pool's reserves in one contract, so the PoolManager's
 * balance of a token is that token's entire v4 depth -- one `balanceOf` answers "how much
 * of this is tradeable on the chain's main venue".
 */
/**
 * The stand-in quote asset the live offers are priced in.
 *
 * A maker picks the quote when they call `open`, so this is a DEFAULT and not a protocol
 * constant -- the contract takes any ERC-20 except the collateral itself. It is the one
 * the resting offers use, and its faucet is public, which is why the floor desk offers it.
 */
export const SQUOTE = "0x2a3074DB80DC6E6B68ff88Ef0E56833bCEA52121" as const;

export const NVDAX = "0xc845b2894dBddd03858fd2D643B4eF725fE0849d" as const;
export const POOL_MANAGER = "0x360E68faCcca8cA495c1B759Fd9EEe466db9FB32" as const;

export const WNVDAX = "0xa8ddb5Cd96b5222AFe198316E9A57CAA642850D5" as const;

/** Chainlink OKB/USD on X Layer. Free to read, 8 decimals, verified answering "OKB / USD". */
export const OKB_USD_FEED = "0x4Ff345b18a2bF894F8627F41501FBf30d5C5e7BE" as const;

/** The maker resting the standing offers on series #3, #4 and #5. */
export const MAKER = "0x3Db269371064CE030856778340E2053a2d77e5fa" as const;
/** The wallet that took the other side of both finished lifecycles. */
export const TAKER = "0xb5d5bB577EEB7F2Ada9dA72ddf8b6D313934B919" as const;

/* ---- links ------------------------------------------------------------------------------ */

const SCAN = "https://www.okx.com/web3/explorer/xlayer";
export const scanAddr = (a: string) => `${SCAN}/address/${a}`;
export const scanTx = (h: string) => `${SCAN}/tx/${h}`;
export const scanBlock = (b: number | bigint) => `${SCAN}/block/${b}`;

export const REPO = "https://github.com/Madhav-Gupta-28/Stamp";
/**
 * `main`, not `master`. This repository has no `master` branch, so every link built
 * with one was a 404 -- and they are the links that carry the whole "check it
 * yourself" argument, which makes a dead one worse than no link.
 */
export const repoFile = (p: string) => `${REPO}/blob/main/${p}`;
/** ARCHITECTURE.md is the specification. Section anchors are GitHub's slugs. */
export const spec = (anchor?: string) =>
  `${REPO}/blob/main/ARCHITECTURE.md${anchor ? "#" + anchor : ""}`;
