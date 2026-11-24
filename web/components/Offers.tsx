"use client";

import { useEffect, useState } from "react";
import { usePublicClient } from "wagmi";
import type { PublicClient } from "viem";
import { readOffer, type Offer, type Series } from "@/lib/reads";
import Link from "next/link";
import { MAKER } from "@/lib/chain";
import { fromUnits } from "@/lib/format";

/*
  Every order anybody can take, read from the chain as you look at it.

  One row per instrument the factory knows about. For an open one the lens is
  asked what is actually resting on it and what a single leg would cost; for a
  settled one there is nothing to take and the row says so rather than showing
  a dash that could be mistaken for a price of zero.

  This is the only table on the site whose contents we do not control. The leg
  count falls when somebody takes one, so a reader who reloads and sees 994
  where we wrote 995 has watched the claim hold rather than caught it failing.
*/

type Row = { s: Series; offer: Offer | null };

export default function Offers({ series }: { series: Series[] }) {
  const client = usePublicClient();
  const [rows, setRows] = useState<Row[] | null>(null);
  const key = series.map((s) => s.addr).join(",");

  useEffect(() => {
    if (!client || series.length === 0) return;
    let dead = false;
    void (async () => {
      const out = await Promise.all(
        series.map(async (s) => ({
          s,
          // Quoted twice, because `takeable` is answered for the amount ASKED FOR and
          // both obvious amounts are wrong:
          //
          //   one whole leg  -> more than a fractional offer holds, takeable: false
          //   one unit       -> cost rounds to 0, and a take that costs nothing is
          //                     refused, so again takeable: false
          //
          // Both made a resting offer read "none resting". So: ask once for a nominal
          // amount to learn `escrowed`, then ask again for exactly that, which is the
          // honest question anyway -- can this offer be taken, in full, right now.
          offer: await (async () => {
            const probe = await readOffer(client as PublicClient, s.addr, MAKER, 1n);
            if (!probe || probe.escrowed === 0n) return probe;
            return readOffer(client as PublicClient, s.addr, MAKER, probe.escrowed);
          })(),
        })),
      );
      if (!dead) setRows(out);
    })();
    return () => {
      dead = true;
    };
  }, [client, key]); // eslint-disable-line react-hooks/exhaustive-deps

  if (!rows) return <p className="note">Reading the order book…</p>;

  return (
    <div className="wide">
      <table className="book">
        <thead>
          <tr>
            <th>Instrument</th>
            <th className="opt">Circuit</th>
            <th>Legs on offer</th>
            <th className="opt">Ask per leg</th>
            <th>Take it all</th>
            <th />
          </tr>
        </thead>
        <tbody>
          {rows.map(({ s, offer }) => {
            const open = s.health?.phase === 0;
            const live = open && offer && offer.escrowed > 0n && offer.takeable;
            const qd = offer?.quoteCheck.decimals ?? 6;
            const qsym = offer?.quoteCheck.symbol || "sQUOTE";
            // Legs are NOT whole. `claimScale` is 10**decimals of the collateral, so on an
            // 18-decimal token like wNVDAx a $2 position is 0.0132 legs and integer division
            // rendered it as "0" -- an offer that exists and looks empty. Shown at the
            // collateral's own precision instead.
            const legs =
              offer && s.terms ? fromUnits(offer.escrowed, s.terms.decimals, 6) : null;

            return (
              <tr key={s.addr}>
                <td className="name">
                  {/* The row goes to the instrument's own page rather than to a
                      block explorer. A reader clicking a series number wants
                      the terms and what happened to it, not raw calldata. */}
                  <Link href={`/orders/${s.addr}`}>
                    <strong>Series #{s.index}</strong>
                  </Link>
                  <br />
                  <span className="mono go dim">
                    {s.addr.slice(0, 6)}…{s.addr.slice(-4)}
                  </span>
                </td>
                <td className="opt">
                  #{String(s.terms?.circuitId ?? "?")}
                  <br />
                  <span className="dim go">
                    {s.circuit ? `${s.circuit.nGates} gates` : "—"}
                  </span>
                </td>
                <td>
                  {live ? (
                    <strong>{legs ?? "—"}</strong>
                  ) : (
                    <span className="dim">{open ? "none resting" : "settled"}</span>
                  )}
                </td>
                <td className="opt">
                  {live ? `${fromUnits(offer!.askPerLeg, qd)} ${qsym}` : <span className="dim">—</span>}
                </td>
                <td>
                  {/* The cost of taking the WHOLE offer, computed the way the vault
                      computes it: escrowed * askPerLeg / claimScale. More useful than the
                      price of one leg when the offer is a fraction of one. */}
                  {live ? (
                    <strong>
                      {fromUnits(offer!.cost, qd)} {qsym}
                    </strong>
                  ) : (
                    <span className="dim">—</span>
                  )}
                </td>
                <td>
                  <Link className="go" href={`/orders/${s.addr}`}>
                    {live ? "Take one →" : "Look →"}
                  </Link>
                </td>
              </tr>
            );
          })}
        </tbody>
      </table>
    </div>
  );
}
