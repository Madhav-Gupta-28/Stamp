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
 * Discover the instruments, then read all of them.
 *
 * Two requests, independent of how many series exist: one to count them, then a
 * single Multicall3 `aggregate3` carrying every read for every series. At five
 * series that is 35 calls; at thirty it would be 210 and still two requests. The
 * old page issued six sequential batches **per series** because X Layer refuses a
 * JSON-RPC batch of more than ten -- a limit that stops applying the moment the
 * calls travel inside one `eth_call` instead of beside each other.
 *
 * Deliberately **not** in here: `payoffCurve`. See lib/curve.ts for why.
 */
export async function readAllSeries(client: PublicClient): Promise<Series[]> {
  const count = Number(
    await client.readContract({ address: FACTORY, abi: factoryAbi, functionName: "seriesCount" }),
  );
  if (!count) return [];

  const addrResults = await client.multicall({
    allowFailure: true,
    contracts: Array.from({ length: count }, (_, i) => ({
      address: FACTORY,
      abi: factoryAbi,
      functionName: "seriesAt",
      args: [BigInt(i)],
    })),
  });
  const addrs = addrResults
    .map((r) => ok<`0x${string}`>(r))
    .filter((a): a is `0x${string}` => !!a);
  if (!addrs.length) return [];

  // Pass one: everything whose shape is known before anything is read.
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
    ]),
  });

  const partial = addrs.map((addr, i) => {
    const at = i * 7;
    return {
      addr,
      index: i + 1,
      terms: ok<Terms>(base[at]),
      health: ok<Health>(base[at + 1]),
      circuit: ok<CircuitInfo>(base[at + 2]),
      claimScale: ok<bigint>(base[at + 3]),
      sourceCount: Number(ok<bigint>(base[at + 4]) ?? 0n),
      observedDrift: ok<bigint>(base[at + 5]),
      offer: offerOf(base[at + 6]),
      sources: [] as Source[],
    };
  });

  // Pass two: the sources, whose count pass one just told us. Still one request
  // for all of them across all series.
  const srcCalls = partial.flatMap((s) =>
    Array.from({ length: s.sourceCount }, (_, k) => ({
      address: s.addr,
      abi: seriesAbi,
      functionName: "sourceAt" as const,
      args: [BigInt(k)],
    })),
  );
  if (srcCalls.length) {
    const srcs = await client.multicall({ allowFailure: true, contracts: srcCalls });
    let at = 0;
    for (const s of partial) {
      for (let k = 0; k < s.sourceCount; k++) {
        const r = ok<Source>(srcs[at++]);
        if (r) s.sources.push(r);
      }
    }
  }

  return partial.map(({ sourceCount: _drop, ...s }) => s);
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
