"use client";

import { MAKER } from "@/lib/chain";
import { fromUnits, num } from "@/lib/format";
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
  const legs = offer && scale ? offer.escrowed / scale : null;
  const dust =
    series
      ?.filter((s) => s.health?.phase === 1)
      .reduce((a, s) => a + (s.health?.collateralHeld ?? 0n), 0n) ?? null;

  return (
    <div className="tiles">
      <Tile k="instruments on the factory" v={series ? num(series.length) : null} />
      <Tile
        k="legs resting on mainnet"
        v={legs === null ? null : num(legs)}
        sub={offer ? `at ${fromUnits(offer.askPerLeg, offer.quoteCheck.decimals)} ${offer.quoteCheck.symbol} each` : undefined}
      />
      <Tile
        k="lifecycles settled"
        v={settled === null ? null : num(settled)}
        sub="both legs claimed on each"
      />
      <Tile
        k="units of collateral stranded"
        v={dust === null ? null : dust.toString()}
        sub="exactly one per settled instrument — the predicted dust, and there is no sweep"
      />
      <Tile k="block" v={block ? num(block) : null} sub="chain 196" />
    </div>
  );
}

function Tile({ k, v, sub }: { k: string; v: string | null; sub?: string }) {
  return (
    <div
      style={{
        background: "var(--card)",
        border: "1px solid var(--rule)",
        borderRadius: 8,
        padding: "14px 16px",
      }}
    >
      <div className="v" style={{ fontSize: 26 }}>
        {v ?? <span className="dim">—</span>}
      </div>
      <div className="k" style={{ marginTop: 6, marginBottom: 0 }}>
        {k}
      </div>
      {sub && (
        <div className="note" style={{ fontSize: 12, marginTop: 4 }}>
          {sub}
        </div>
      )}
    </div>
  );
}
