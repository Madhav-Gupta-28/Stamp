import type { PublicClient } from "viem";
import { feedAbi, lensAbi } from "./abi";
import { LENS } from "./chain";
import type { Series } from "./reads";

/**
 * The payoff curve, and the one read on this site that must never be batched.
 *
 * `payoffCurve` asks TapeOut's interpreter to evaluate the netlist once per
 * point. That is not a cheap `view`, and on one of the three live instruments it
 * is very close to the node's ceiling. Measured on all three X Layer endpoints:
 *
 *   series #1 (Cerebr's circuit 16)    9 pts   12,425,778 gas
 *                                     17 pts   23,400,785
 *                                     33 pts   45,351,354   <- 91% of the cap
 *                                     41 pts   56,326,917   out of gas, refused
 *   series #2 / #3 (our 112-gate collar)
 *                                     33 pts    9,805,515
 *
 * The cap is the node's `eth_call` limit of 50,000,000 gas. Three consequences,
 * and all three are the reason this file exists rather than a `points` constant
 * sitting in a component:
 *
 * 1. **Curves are never put in a multicall.** `aggregate3` executes its calls
 *    inside one `eth_call`, so their gas adds up against one cap. The three
 *    curves this site draws come to about 65 M together and would fail as a
 *    unit -- including the two that are cheap. One request each.
 * 2. **The point count is a budget, not a constant.** 33 points is right for
 *    our own circuit and is 91% of the ceiling on a stranger's. The page it
 *    replaces hardcoded 33 for every series, which worked and was one node
 *    configuration change away from drawing nothing.
 * 3. **A refusal is retried smaller, not reported.** If the node says no, ask
 *    for half as many points. A coarser curve is a true picture of the payoff;
 *    an empty panel is not.
 *
 * Nobody should have to rediscover this. `npm run verify:reads` re-measures the
 * gas of each live series' curve against mainnet and fails if a budget here has
 * gone stale.
 */

/** The node's `eth_call` gas cap, measured. */
/**
 * The node's `eth_call` gas cap, measured on all three endpoints: 1,000 `health`
 * calls in one `aggregate3` comes back
 * `out of gas: gas required exceeds: 50000000`.
 *
 * This used to be declared twice -- once here and once in lib/chain.ts, where
 * nothing read it. One measured limit with two homes is one that can drift, so
 * it lives next to the only code that reasons about it.
 */
export const GAS_CAP = 50_000_000n;

/**
 * Leave a fifth of the cap unspent. The measurements above are what the call
 * costs today, on today's netlists, at today's opcode prices -- and the whole
 * point of an open instrument set is that somebody else's circuit, with a gate
 * count we do not control, can turn up on the factory tomorrow.
 */
export const GAS_BUDGET = (GAS_CAP * 4n) / 5n;

/** Point counts to try, in order. Each is an odd number so a knee lands on a point. */
export const POINT_LADDER = [33, 17, 9, 5] as const;

export type Curve = {
  xs: bigint[];
  ws: bigint[];
  faults: number[];
  /** How many points came back -- which may be fewer than asked for. */
  points: number;
  /** True when the node refused the first ask and a coarser curve was used. */
  degraded: boolean;
  /** The source's exponent, needed to turn `xs` back into dollars. */
  expo: number;
  /** Set when nothing could be drawn. Shown to the reader rather than swallowed. */
  error?: string;
};

/**
 * Where to sweep.
 *
 * Around the feed's live price, so the window shown is the one that matters --
 * a collar plotted from 0 is mostly a flat line nobody needs to see. Clamped to
 * what the source's declared `bits` can carry, because past the cap the
 * instrument's own terms stop the reading rather than the circuit.
 */
export async function sweepRange(
  client: PublicClient,
  s: Series,
): Promise<{ from: bigint; to: bigint; expo: number } | null> {
  const src = s.sources[0];
  if (!src) return null;

  let centre: bigint;
  try {
    const [round, feedDecimals] = await Promise.all([
      client.readContract({ address: src.feed, abi: feedAbi, functionName: "latestRoundData" }),
      client.readContract({ address: src.feed, abi: feedAbi, functionName: "decimals" }),
    ]);
    const answer = (round as unknown as readonly [bigint, bigint, bigint, bigint, bigint])[1];
    // `shift = decimals() + expo`. An 8-decimal feed read in cents needs
    // expo = -2, and a negative shift must not become a division by 10^-n.
    const shift = BigInt(Number(feedDecimals) + src.expo);
    centre = shift > 0n ? answer / 10n ** shift : answer;
  } catch {
    // No live round: centre on the middle of the declared range instead of
    // refusing to draw. The curve is a property of the circuit, not of today.
    centre = src.cap / 2n;
  }
  if (centre <= 0n) centre = src.cap / 2n;

  let from = (centre * 60n) / 100n;
  let to = (centre * 140n) / 100n;
  if (to > src.cap) to = src.cap;
  if (from < 1n) from = 1n;
  if (from >= to) {
    from = 1n;
    to = src.cap;
  }
  return { from, to, expo: src.expo };
}

/**
 * Read one curve, descending the point ladder until the node agrees.
 *
 * `estimateGas` first rather than straight to `eth_call`: the estimate is cheap,
 * it is the number the cap is applied to, and it lets the budget be enforced
 * here -- where it can be explained -- instead of surfacing as a bare
 * "out of gas" from an endpoint.
 */
export async function readCurve(client: PublicClient, s: Series): Promise<Curve | null> {
  const range = await sweepRange(client, s);
  if (!range) return null;
  const { from, to, expo } = range;

  let degraded = false;
  for (const points of POINT_LADDER) {
    const args = [s.addr, from, to, BigInt(points)] as const;
    try {
      const gas = await client.estimateContractGas({
        address: LENS,
        abi: lensAbi,
        functionName: "payoffCurve",
        args,
      });
      if (gas > GAS_BUDGET) {
        degraded = true;
        continue;
      }
      const r = await client.readContract({
        address: LENS,
        abi: lensAbi,
        functionName: "payoffCurve",
        args,
      });
      const [xs, ws, faults] = r as unknown as [readonly bigint[], readonly bigint[], readonly number[]];
      if (!xs.length) {
        degraded = true;
        continue;
      }
      return {
        xs: [...xs],
        ws: [...ws],
        faults: faults.map(Number),
        points: xs.length,
        degraded,
        expo,
      };
    } catch {
      // Out of gas, or the endpoint declined. Try a coarser curve.
      degraded = true;
    }
  }
  return {
    xs: [], ws: [], faults: [], points: 0, degraded: true, expo,
    error:
      "The interpreter could not be run across this range within the node's gas limit, " +
      "even at five points. Nothing is drawn rather than a curve that is partly guessed.",
  };
}
