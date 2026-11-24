"use client";

import { useEffect, useState } from "react";
import { usePublicClient } from "wagmi";
import type { PublicClient } from "viem";
import { readOffer, type Offer, type Series } from "@/lib/reads";
import Link from "next/link";
import { MAKER } from "@/lib/chain";
import { fromUnits, num } from "@/lib/format";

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
          // One leg, so the "cost of one" column is a real quote rather than a
          // unit price we computed ourselves and hoped matched.
          offer: s.claimScale
            ? await readOffer(client as PublicClient, s.addr, MAKER, s.claimScale)
            : null,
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
            <th>One leg costs</th>
            <th />
          </tr>
        </thead>
        <tbody>
          {rows.map(({ s, offer }) => {
            const open = s.health?.phase === 0;
            const live = open && offer && offer.takeable && offer.escrowed > 0n;
            const qd = offer?.quoteCheck.decimals ?? 6;
            const qsym = offer?.quoteCheck.symbol || "sQUOTE";
            const legs = offer && s.claimScale ? offer.escrowed / s.claimScale : null;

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
                    <strong>{num(legs ?? 0n)}</strong>
                  ) : (
                    <span className="dim">{open ? "none resting" : "settled"}</span>
                  )}
                </td>
                <td className="opt">
                  {live ? `${fromUnits(offer!.askPerLeg, qd)} ${qsym}` : <span className="dim">—</span>}
                </td>
                <td>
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
