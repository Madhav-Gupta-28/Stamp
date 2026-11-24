"use client";

import Link from "next/link";
import { KNOWN_SERIES, STAMP_CPU } from "@/lib/chain";
import { fmtW, fromUnits, num, pct, phaseName } from "@/lib/format";
import type { Series } from "@/lib/reads";
import { Addr, Dim } from "./bits";

/** One instrument, summarised. The detail lives at /app/[series]. */
export default function SeriesCard({ s }: { s: Series }) {
  const known = KNOWN_SERIES.find((k) => k.addr.toLowerCase() === s.addr.toLowerCase());
  const t = s.terms;
  const h = s.health;
  const open = h?.phase === 0;
  const ours = t ? t.processor.toLowerCase() === STAMP_CPU.toLowerCase() : false;

  return (
    <div className="panel">
      <div className="shead" style={{ borderBottom: "none", paddingBottom: 0 }}>
        <h2 style={{ fontSize: 19 }}>
          Series #{s.index}
          {known ? <span className="dim"> — {known.title}</span> : null}
        </h2>
        <span className={`chip ${open ? "live" : ""}`}>
          <span className="dot" />
          {h ? phaseName(h.phase) : "unread"}
        </span>
      </div>

      {known && (
        <p className="note" style={{ marginTop: 12 }}>
          {known.blurb}
        </p>
      )}

      <div className="readout" style={{ marginTop: 14 }}>
        <div>
          <div className="k">circuit</div>
          <div className="v sm">
            {t ? `#${num(t.circuitId)}` : <Dim />}{" "}
            <span className="dim">{ours ? "ours" : "a stranger’s"}</span>
          </div>
        </div>
        <div>
          <div className="k">gates</div>
          <div className="v sm">{s.circuit ? num(s.circuit.nGates) : <Dim />}</div>
        </div>
        <div>
          <div className="k">{open ? "author fee" : "settled at w"}</div>
          <div className="v sm">
            {open
              ? t
                ? t.authorFeeBps === 0
                  ? "none"
                  : `${t.authorFeeBps} bp`
                : "—"
              : h
                ? fmtW(h.w).slice(0, 10)
                : "—"}
          </div>
        </div>
        <div>
          <div className="k">{open ? "held in vault" : "floor share"}</div>
          <div className="v sm">
            {open
              ? h && t
                ? `${fromUnits(h.collateralHeld, t.decimals)} ${t.collateralSymbol}`
                : "—"
              : h
                ? pct(h.w)
                : "—"}
          </div>
        </div>
      </div>

      <div className="row" style={{ marginTop: 14, alignItems: "center" }}>
        <Link className="btn ghost sm" href={`/orders/${s.addr}`}>
          Everything about it
        </Link>
        <span className="note" style={{ margin: 0 }}>
          <Addr a={s.addr} />
        </span>
      </div>
    </div>
  );
}
