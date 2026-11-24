"use client";

import Offers from "@/components/Offers";
import { Rise, SmoothScroll } from "@/components/Motion";
import { FACTORY, scanAddr } from "@/lib/chain";
import { num } from "@/lib/format";
import { useBlockNumber, useSeries } from "@/lib/useStamp";

/**
 * The order book.
 *
 * Everything anybody can take, and nothing else. Each row goes to that
 * instrument's own page, because an order is a thing you decide about and a
 * decision needs more than a row — the terms, the circuit, the events, the
 * address to check it at.
 *
 * The strip of counts at the top is read from the factory rather than kept in a
 * list here, so an instrument created by somebody who has never heard of us
 * would appear on this page without a deploy.
 */
export default function Orders() {
  const { data: series, error } = useSeries();
  const { data: block } = useBlockNumber();
  const list = series ?? [];
  const open = list.filter((s) => s.health?.phase === 0).length;
  const settled = list.filter((s) => s.health?.phase === 1).length;

  return (
    <>
      <SmoothScroll />

      <section className="band open" style={{ paddingTop: 72, paddingBottom: 12 }}>
        <div className="wrap">
          <h1 className="claim sm">The orders.</h1>
          <p className="lede" style={{ marginTop: 14, maxWidth: "48ch" }}>
            Everything resting on X Layer right now. Anyone can take any of it.
          </p>
          <p className="note" style={{ marginTop: 12 }}>
            <span className={`chip ${error ? "bad" : series ? "live" : ""}`}>
              <span className="dot" />
              {error ? "chain unreachable" : `block ${block ? num(block) : "…"}`}
            </span>{" "}
            read from{" "}
            <a href={scanAddr(FACTORY)} target="_blank" rel="noreferrer" className="mono">
              the factory
            </a>
          </p>

          <div className="tiles" style={{ marginTop: 24, maxWidth: 560 }}>
            <Tile n={list.length} k="instruments" />
            <Tile n={open} k="still open" />
            <Tile n={settled} k="settled" />
          </div>
        </div>
      </section>

      <section className="band open" style={{ paddingTop: 30, paddingBottom: 96 }}>
        <div className="wrap">
          <Rise>
            <Offers series={list} />
          </Rise>
        </div>
      </section>
    </>
  );
}

function Tile({ n, k }: { n: number; k: string }) {
  return (
    <div>
      <div className="v" style={{ fontSize: 28 }}>
        {n}
      </div>
      <span className="k" style={{ marginTop: 4 }}>
        {k}
      </span>
    </div>
  );
}
