"use client";

import { fromUnits, num } from "@/lib/format";
import { Count, Rise } from "@/components/Motion";
import { useBlockNumber, useOffer, useSeries } from "@/lib/useStamp";

/**
 * Four numbers, read live, above the fold.
 *
 * The point of putting them here rather than in prose is that a reader deciding
 * in eight seconds whether this is real needs evidence, not adjectives — and
 * "995 legs resting" is evidence in a way "live on mainnet" is not. Every one of
 * them is an `eth_call` from the reader's browser, and the legs figure is the
 * one we do not control: anybody can take them away.
 */
export default function Stats() {
  const { data: series } = useSeries();
  const { data: block } = useBlockNumber();
  const open = series?.find((s) => s.health?.phase === 0);
  const scale = open?.claimScale ?? null;
  const { data: offer } = useOffer(open?.addr, scale);

  const settled = series?.filter((s) => s.health?.phase === 1).length ?? null;
  // Leg counts are in the hundreds, so narrowing to Number below is exact. It would
  // not be for a raw token balance, which is why only counts are passed to <Count>.
  const legs = offer && scale ? offer.escrowed / scale : null;
  const dust =
    series
      ?.filter((s) => s.health?.phase === 1)
      .reduce((a, s) => a + (s.health?.collateralHeld ?? 0n), 0n) ?? null;

  return (
    <div className="tiles">
      <Tile i={0} k="instruments on the factory" n={series ? series.length : null} />
      <Tile
        i={1}
        k="legs resting on mainnet"
        n={legs === null ? null : Number(legs)}
        sub={offer ? `at ${fromUnits(offer.askPerLeg, offer.quoteCheck.decimals)} ${offer.quoteCheck.symbol} each` : undefined}
      />
      <Tile i={2} k="lifecycles settled" n={settled} sub="both legs claimed on each" />
      <Tile
        i={3}
        k="units of collateral stranded"
        n={dust === null ? null : Number(dust)}
        sub="exactly one per settled instrument — the predicted dust, and there is no sweep"
      />
      <Tile i={4} k="block" n={block === undefined ? null : Number(block)} sub="chain 196" />
    </div>
  );
}

/**
 * A figure counts up the first time it is seen.
 *
 * The em dash is not a zero and never animates: a figure the chain has not
 * answered for yet must not spend a second looking like a small number on its
 * way up to the real one. Only a value we actually have is allowed to move.
 */
function Tile({ i, k, n, sub }: { i: number; k: string; n: number | null; sub?: string }) {
  return (
    <Rise
      delay={i * 70}
      style={{
        background: "var(--card)",
        border: "1px solid var(--rule)",
        borderRadius: 8,
        padding: "14px 16px",
      }}
    >
      <div className="v" style={{ fontSize: 26 }}>
        {n === null || !Number.isFinite(n) ? (
          <span className="dim">—</span>
        ) : (
          <Count value={n} format={(v) => num(Math.round(v))} />
        )}
      </div>
      <div className="k" style={{ marginTop: 6, marginBottom: 0 }}>
        {k}
      </div>
      {sub && (
        <div className="note" style={{ fontSize: 12, marginTop: 4 }}>
          {sub}
        </div>
      )}
    </Rise>
  );
}
