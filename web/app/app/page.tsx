"use client";

import Link from "next/link";
import Simulator from "@/components/Simulator";
import Desk from "@/components/Desk";
import { Rise, SmoothScroll } from "@/components/Motion";
import { num } from "@/lib/format";
import { useBlockNumber, useSeries } from "@/lib/useStamp";

/**
 * One interface.
 *
 * This page had a mode switch: "Price it" and "Take one" as two states of one
 * card. It looked tidy and it was wrong. Those are not two modes, they are two
 * consecutive moments — you price something and then, if you like the number,
 * you take it — and a switch between them hides the second from anybody who has
 * not thought to press it. They are stacked now, in the order a person does
 * them, and nothing is behind a tab.
 *
 * Everything else that lived here has gone where it belongs: the order book to
 * /orders, where each instrument has its own page, and the two payoff curves to
 * /how, where "a payoff is a chip" is the claim they are evidence for.
 */
export default function AppPage() {
  const { data: series, error } = useSeries();
  const { data: block } = useBlockNumber();
  const list = series ?? [];

  return (
    <>
      <SmoothScroll />

      <section className="band tight open" style={{ paddingTop: 72, paddingBottom: 10 }}>
        <div className="wrap">
          <div className="shead" style={{ borderBottom: "none", paddingBottom: 0 }}>
            <h1 className="claim sm">Price it.</h1>
            <span className={`chip ${error ? "bad" : series ? "live" : ""}`}>
              <span className="dot" />
              {error
                ? "chain unreachable"
                : series
                  ? `live · block ${block ? num(block) : "…"}`
                  : "reading X Layer"}
            </span>
          </div>
          <p className="lede" style={{ marginTop: 12, maxWidth: "44ch" }}>
            Move the price. Watch the split move with it.
          </p>
          {error && (
            <div className="err" style={{ marginTop: 14 }}>
              Could not read X Layer. Every figure here comes from the chain, so nothing is shown
              rather than a number that might be stale.{" "}
              {error instanceof Error ? error.message : ""}
            </div>
          )}
        </div>
      </section>

      {/* ── price it ──────────────────────────────────────────────────────── */}
      <section className="band" id="try" style={{ paddingTop: 26 }}>
        <div className="wrap">
          <Rise>
            <Simulator series={list} />
          </Rise>
          <Rise as="p" className="note" delay={80} style={{ marginTop: 14, maxWidth: "62ch" }}>
            That answer is <strong>TapeOut&rsquo;s own interpreter</strong> — the same call the
            vault makes when it settles, not a model of it. No wallet, nothing moves.
          </Rise>
        </div>
      </section>

      {/* ── then take one ─────────────────────────────────────────────────── */}
      <section className="band open" id="desk" style={{ paddingBottom: 96 }}>
        <div className="wrap">
          <div className="shead">
            <h2>Then take a real one.</h2>
            <span className="eyebrow">real money · mainnet</span>
          </div>
          <Rise delay={60} style={{ marginTop: 20 }}>
            <Desk series={list} />
          </Rise>
          <Rise as="p" className="note" delay={100} style={{ marginTop: 14, maxWidth: "62ch" }}>
            <strong>Take</strong> signs one call with the exact cost just quoted — never a blank
            cheque. The quote asset is openly mintable, so this costs you gas and nothing else.
          </Rise>
          <Rise className="row" delay={140} style={{ marginTop: 22 }}>
            <Link className="btn ghost" href="/orders">
              Every open order
            </Link>
          </Rise>
        </div>
      </section>
    </>
  );
}
