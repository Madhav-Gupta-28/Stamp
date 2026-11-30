import type { PublicClient } from "viem";
import { factoryAbi, lensAbi, seriesAbi, tapeOutAbi } from "./abi";
import { FACTORY, LENS, MAKER, STAMP_CPU } from "./chain";

/**
 * The read layer.
 *
 * One rule governs all of it: **a call that did not answer renders as nothing,
 * never as a zero.** Every contract here is read with `allowFailure: true` and
 * every failure becomes `null`, which the components show as an em dash. A page
 * whose whole argument is "every figure is read from the chain as you look at
 * it" cannot afford to show a confident 0 for a value it does not have -- a
 * solvency flag or a resting-leg count that fails closed to zero is worse than
 * a blank, because a blank is obviously missing and a zero is a claim.
 *
 * This is not hypothetical. The single-file page that came before this had a
 * silent-zero bug of exactly that shape (ARCHITECTURE.md 16.30): a capped
 * `eth_getLogs` error was discarded as "no trades", and a false claim went into
 * the README on the strength of it.
 */

export type Terms = {
  collateral: `0x${string}`;
  collateralSymbol: string;
  decimals: number;
  senior: `0x${string}`;
  junior: `0x${string}`;
  processor: `0x${string}`;
  circuitId: bigint;
  container: `0x${string}`;
  instrumentHash: `0x${string}`;
  termsDigest: `0x${string}`;
  observeAt: bigint;
  window: number;
  fallbackDelay: number;
  fallbackW: bigint;
  authorFeeBps: number;
  denomKind: number;
  denomConst: bigint;
  denomSource: number;
};

export type Health = {
  interpreterFrozen: boolean;
  pinIntact: boolean;
  phase: number;
  settledByFallback: boolean;
  isFinal: boolean;
  w: bigint;
  observedTs: bigint;
  challengeUntil: bigint;
  seniorSupply: bigint;
  juniorSupply: bigint;
  collateralHeld: bigint;
  solvent: boolean;
};

export type CircuitInfo = {
  nIn: number;
  nOut: number;
  nLatch: number;
  nGates: number;
  netlistHash: `0x${string}`;
  implementation: `0x${string}`;
  netlistBytes: bigint;
};

export type Source = {
  kind: number;
  feedId: `0x${string}`;
  feed: `0x${string}`;
  bits: number;
  /** Signed. `shift = feed.decimals() + expo`, so -2 reads an 8-decimal feed in cents. */
  expo: number;
  cap: bigint;
  /** Signed. Negative means "this many seconds before the settlement instant". */
  offset: number;
};

export type Series = {
  addr: `0x${string}`;
  /** 1-based, in factory order. */
  index: number;
  terms: Terms | null;
  health: Health | null;
  circuit: CircuitInfo | null;
  sources: Source[];
  claimScale: bigint | null;
  observedDrift: bigint | null;
  /**
   * The maker's resting offer, if there is one.
   *
   * Read here rather than per page so that "how many are open to take" is a
   * measurement instead of a sentence somebody has to remember to update. The
   * landing page counted one resting offer in prose for a week after there were
   * three of them.
   *
   * `takeable` is the lens's own flag, not ours: it is false for an empty
   * offer, a dust fill that would cost zero, a series past `observeAt` and a
   * settled one. So counting it is counting what a stranger could actually do.
   */
  offer: { escrowed: bigint; askPerLeg: bigint; takeable: boolean } | null;
  /**
   * Can a stranger take *this offer* right now -- as opposed to the one-unit fill
   * the lens was asked about.
   *
   * `lens.offer` answers for an amount, and the probe amount here is 1, which is
   * one wei. Against an 18-decimal collateral `mulDiv(1, askPerLeg, 1e18)` floors
   * to **zero**, and a zero-cost fill is refused by the vault -- correctly, since
   * it would drain an offer for free. So the lens reported series #4's live
   * offer as not takeable, and the landing page counted two resting offers when
   * three were resting. The flag was right about the question it was asked.
   *
   * Takeability of the offer is the question the page actually has, and it is
   * the three conditions `StampSeries.take` enforces that do not depend on size:
   * something is escrowed, the series is still Open, and `observeAt` has not
   * passed.
   */
  takeableNow: boolean;
};

/** `null` for anything the chain did not answer. Never a zero. */
const ok = <T,>(r: { status: string; result?: unknown } | undefined): T | null =>
  r && r.status === "success" ? (r.result as T) : null;

/**
 * `lens.offer` returns five values, and viem hands a multi-return `view` back as
 * an array. Only the first two and the last are wanted here; `cost` is the price
 * of one leg and belongs to whoever is quoting a size.
 */
const offerOf = (r: { status: string; result?: unknown } | undefined) => {
  const v = ok<readonly [bigint, bigint, `0x${string}`, bigint, boolean]>(r);
  return v ? { escrowed: v[0], askPerLeg: v[1], takeable: v[4] } : null;
};

/**
 * Discover the instruments, then read all of them, in **two** round trips.
 *
 * It used to say two and do four: count, then addresses, then the per-series
 * reads, then the sources -- each one waiting for the one before it. On a public
 * node that is four times the latency, and latency is the whole cost here; the
 * calls themselves are views that cost nothing.
 *
 * Both limits that forced the sequence are soft. `seriesAt(i)` past the end and
 * `sourceAt(k)` past a series' count both just fail, and `allowFailure` turns a
 * failure into a `null` rather than an exception -- so the counts can be read in
 * the *same* batch as the values they would have gated, by asking for more than
 * can exist and discarding what did not answer. `MAX_SERIES` is headroom over
 * `seriesCount`; `MAX_SOURCES` is the bound `Instrument.sol` enforces.
 *
 * The old page issued six sequential batches **per series**, because X Layer
 * refuses a JSON-RPC batch of more than ten -- a limit that stops applying the
 * moment the calls travel inside one `eth_call` instead of beside each other.
 *
 * Deliberately **not** in here: `payoffCurve`. See lib/curve.ts for why.
 */

/** The size-independent half of what `StampSeries.take` requires. See `takeableNow`. */
const takeable = (
  offer: { escrowed: bigint } | null,
  health: Health | null,
  terms: Terms | null,
  now: bigint,
) => !!offer && offer.escrowed > 0n && health?.phase === 0 && !!terms && now < terms.observeAt;

/** Speculative headroom for discovery. Over-asking is free; a second round trip is not. */
const MAX_SERIES = 16;
/** `Instrument.sol` refuses an instrument with more than this many sources. */
const MAX_SOURCES = 4;
/** Reads per series in the second batch, before the speculative `sourceAt` calls. */
const PER_SERIES = 7;

export async function readAllSeries(client: PublicClient): Promise<Series[]> {
  // ---- round trip 1: how many, and which. Asked together.
  const discovery = await client.multicall({
    allowFailure: true,
    // Wrapped in a flatMap for the same reason the batch below is: a bare array
    // literal makes TypeScript infer its element type from the first entry, so a
    // `seriesCount` call with no args and a `seriesAt` call with one cannot sit in
    // it. Inside a flatMap the inference is a union and both fit.
    contracts: [0].flatMap(() => [
      { address: FACTORY, abi: factoryAbi, functionName: "seriesCount" },
      ...Array.from({ length: MAX_SERIES }, (_, i) => ({
        address: FACTORY,
        abi: factoryAbi,
        functionName: "seriesAt",
        args: [BigInt(i)],
      })),
    ]),
  });

  const count = Number(ok<bigint>(discovery[0]) ?? 0n);
  if (!count) return [];
  // Trust the count over the speculative reads: a `seriesAt` that answered past
  // it would be a factory bug, and taking only `count` of them means this cannot
  // invent an instrument out of a stale or hostile reply.
  const addrs = discovery
    .slice(1, 1 + Math.min(count, MAX_SERIES))
    .map((r) => ok<`0x${string}`>(r))
    .filter((a): a is `0x${string}` => !!a);
  if (!addrs.length) return [];

  // ---- round trip 2: everything about every one of them, sources included.
  const base = await client.multicall({
    allowFailure: true,
    contracts: addrs.flatMap((addr) => [
      { address: LENS, abi: lensAbi, functionName: "terms", args: [addr] },
      { address: LENS, abi: lensAbi, functionName: "health", args: [addr] },
      { address: LENS, abi: lensAbi, functionName: "circuit", args: [addr] },
      { address: addr, abi: seriesAbi, functionName: "claimScale" },
      { address: addr, abi: seriesAbi, functionName: "sourceCount" },
      { address: addr, abi: seriesAbi, functionName: "observedDrift" },
      { address: LENS, abi: lensAbi, functionName: "offer", args: [addr, MAKER, 1n] },
      ...Array.from({ length: MAX_SOURCES }, (_, k) => ({
        address: addr,
        abi: seriesAbi,
        functionName: "sourceAt" as const,
        args: [BigInt(k)],
      })),
    ]),
  });

  const stride = PER_SERIES + MAX_SOURCES;
  const now = BigInt(Math.floor(Date.now() / 1000));
  return addrs.map((addr, i) => {
    const at = i * stride;
    const declared = Number(ok<bigint>(base[at + 4]) ?? 0n);
    const sources: Source[] = [];
    for (let k = 0; k < Math.min(declared, MAX_SOURCES); k++) {
      const r = ok<Source>(base[at + PER_SERIES + k]);
      if (r) sources.push(r);
    }
    return {
      addr,
      index: i + 1,
      terms: ok<Terms>(base[at]),
      health: ok<Health>(base[at + 1]),
      circuit: ok<CircuitInfo>(base[at + 2]),
      claimScale: ok<bigint>(base[at + 3]),
      observedDrift: ok<bigint>(base[at + 5]),
      offer: offerOf(base[at + 6]),
      takeableNow: takeable(offerOf(base[at + 6]), ok<Health>(base[at + 1]), ok<Terms>(base[at]), now),
      sources,
    };
  });
}

export type Offer = {
  escrowed: bigint;
  askPerLeg: bigint;
  quote: `0x${string}`;
  cost: bigint;
  takeable: boolean;
  /**
   * What can honestly be said about the quote token from a `view`.
   *
   * The lens returns this as a sixth value from `offerWithQuote` and the page
   * before this one decoded past it. Worth showing: fee-on-transfer is not
   * detectable from a view at all, but a quote address that is not a
   * well-formed ERC-20 -- no code, a `decimals()` that will not answer -- is a
   * typo or a wrong-chain address, and a taker should see that before they
   * approve anything.
   */
  quoteCheck: {
    hasCode: boolean;
    decimalsOk: boolean;
    symbolOk: boolean;
    totalSupplyOk: boolean;
    balanceOfOk: boolean;
    decimals: number;
    symbol: string;
    wellFormed: boolean;
  };
};

/**
 * The resting offer, and what `amount` of it would cost.
 *
 * `cost` is the price of **this** amount and nothing else, which is why the desk
 * records what it quoted for and refuses to sign if the two have drifted apart.
 * A quote that survives a failed refresh and gets spent on the next press is a
 * transaction that reverts and costs gas for nothing (ARCHITECTURE.md 16.36).
 */
export async function readOffer(
  client: PublicClient,
  series: `0x${string}`,
  maker: `0x${string}`,
  amount: bigint,
): Promise<Offer | null> {
  try {
    const r = await client.readContract({
      address: LENS,
      abi: lensAbi,
      functionName: "offerWithQuote",
      args: [series, maker, amount],
    });
    const [escrowed, askPerLeg, quote, cost, takeable, quoteCheck] = r as unknown as [
      bigint, bigint, `0x${string}`, bigint, boolean, Offer["quoteCheck"],
    ];
    return { escrowed, askPerLeg, quote, cost, takeable, quoteCheck };
  } catch {
    return null;
  }
}

/** A wallet's position in one series, plus what it has approved. */
export async function readWallet(
  client: PublicClient,
  account: `0x${string}`,
  series: `0x${string}`,
  quote: `0x${string}`,
  junior: `0x${string}`,
  senior: `0x${string}`,
) {
  const { erc20Abi } = await import("./abi");
  const r = await client.multicall({
    allowFailure: true,
    contracts: [
      { address: quote, abi: erc20Abi, functionName: "balanceOf", args: [account] },
      { address: quote, abi: erc20Abi, functionName: "allowance", args: [account, series] },
      { address: junior, abi: erc20Abi, functionName: "balanceOf", args: [account] },
      { address: senior, abi: erc20Abi, functionName: "balanceOf", args: [account] },
    ],
  });
  return {
    quoteBalance: ok<bigint>(r[0]),
    allowance: ok<bigint>(r[1]),
    upside: ok<bigint>(r[2]),
    floor: ok<bigint>(r[3]),
  };
}

/**
 * The component library: circuits #3, #4 and #5 on our own processor.
 *
 * #5 is `min(a, b)` composed from the other two as two REF records and nothing
 * else. It burned **zero** transistors and `circuitInfo` still reports its
 * resolved 385 gates -- which is the whole economic claim, in two numbers that
 * disagree only if you expected composition to hide something.
 */
export const LIBRARY_CIRCUITS = [
  { id: 3n, name: "cmp24", note: "a < b" },
  { id: 4n, name: "mux24", note: "s ? a : b" },
  { id: 5n, name: "min24", note: "composed — no gates of its own" },
] as const;

export async function readLibrary(client: PublicClient) {
  const r = await client.multicall({
    allowFailure: true,
    contracts: LIBRARY_CIRCUITS.map((c) => ({
      address: STAMP_CPU,
      abi: tapeOutAbi,
      functionName: "circuitInfo" as const,
      args: [c.id],
    })),
  });
  return LIBRARY_CIRCUITS.map((c, i) => {
    const v = ok<readonly [bigint, bigint, bigint, bigint]>(r[i]);
    return {
      ...c,
      nIn: v ? Number(v[0]) : null,
      nOut: v ? Number(v[1]) : null,
      nLatch: v ? Number(v[2]) : null,
      nGates: v ? Number(v[3]) : null,
    };
  });
}
