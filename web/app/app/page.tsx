"use client";

import { useState } from "react";
import Link from "next/link";
import { AnimatePresence, motion } from "motion/react";
import Simulator from "@/components/Simulator";
import Desk from "@/components/Desk";
import { Rise, SmoothScroll, useReducedMotion } from "@/components/Motion";
import { num } from "@/lib/format";
import { useBlockNumber, useSeries } from "@/lib/useStamp";

/**
 * The app.
 *
 * One question at the top — which half are you — and then one panel whose
 * numbers mean what that answer makes them mean. It is not a tab switch. A tab
 * says "there is more content over here"; this says "which of these are you",
 * which is the question somebody arriving actually has, and the answer changes
 * what every figure below it is FOR rather than which figures are shown.
 *
 * Only one of the two halves can be acted on today, and the page says so
 * instead of pretending otherwise. The offer resting on mainnet sells upside
 * legs, because the maker kept the floor; minting the other side means creating
 * an instrument, which the contracts allow and this page does not yet do.
 * Hiding that behind a disabled button would be the kind of flattering
 * interface the rest of the project argues against.
 */
export default function AppPage() {
  const { data: series, error } = useSeries();
  const { data: block } = useBlockNumber();
  const list = series ?? [];
  const reduce = useReducedMotion();
  const [half, setHalf] = useState<"floor" | "upside">("upside");

  return (
    <>
      <SmoothScroll />

      <section className="band tight open" style={{ paddingTop: 72, paddingBottom: 8 }}>
        <div className="wrap">
          <div className="shead" style={{ borderBottom: "none", paddingBottom: 0 }}>
            <h1 className="claim sm">
              Choose your <span className="hl">half.</span>
            </h1>
            <span className={`chip ${error ? "bad" : series ? "live" : ""}`}>
              <span className="dot" />
              {error
                ? "chain unreachable"
                : series
                  ? `live · block ${block ? num(block) : "…"}`
                  : "reading X Layer"}
            </span>
          </div>

          <div className="halves" style={{ marginTop: 22 }}>
            <button
              type="button"
              className="half"
              aria-pressed={half === "floor"}
              onClick={() => setHalf("floor")}
            >
              <b>Keep the floor</b>
              <small>Protected if the price falls. You give up the gains.</small>
            </button>
            <button
              type="button"
              className="half up"
              aria-pressed={half === "upside"}
              onClick={() => setHalf("upside")}
            >
              <b>Buy the upside</b>
              <small>Pays if the price rises. Costs a fraction of a cent.</small>
            </button>
          </div>

          {error && (
            <div className="err" style={{ marginTop: 16 }}>
              Could not read X Layer. Every figure here comes from the chain, so nothing is shown
              rather than a number that might be stale.{" "}
              {error instanceof Error ? error.message : ""}
            </div>
          )}
        </div>
      </section>

      {/* ── what that half is worth ───────────────────────────────────────── */}
      <section className="band" style={{ paddingTop: 26 }}>
        <div className="wrap">
          <Rise>
            <Simulator series={list} half={half} />
          </Rise>
        </div>
      </section>

      {/* ── and what you can do about it ──────────────────────────────────── */}
      <section className="band open" id="desk" style={{ paddingBottom: 96 }}>
        <div className="wrap">
          <AnimatePresence mode="wait" initial={false}>
            <motion.div
              key={half}
              initial={reduce ? false : { opacity: 0, y: 10 }}
              animate={{ opacity: 1, y: 0 }}
              exit={reduce ? undefined : { opacity: 0, y: -6 }}
              transition={{ duration: 0.25, ease: [0.2, 0.7, 0.2, 1] }}
            >
              {half === "upside" ? (
                <>
                  <div className="shead">
                    <h2>Buy one now.</h2>
                    <span className="eyebrow">real money · mainnet</span>
                  </div>
                  <div style={{ marginTop: 20 }}>
                    <Desk series={list} />
                  </div>
                  <p className="note" style={{ marginTop: 14, maxWidth: "58ch" }}>
                    One call, with the exact cost just quoted — never a blank cheque.
                  </p>
                </>
              ) : (
                <>
                  <div className="shead">
                    <h2>The floor is the side the maker kept.</h2>
                    <span className="eyebrow">honestly, not yet</span>
                  </div>
                  <p className="note" style={{ marginTop: 14, maxWidth: "58ch" }}>
                    Holding it means <strong>creating</strong> an instrument rather than taking
                    one. The contracts allow anybody to do that; this page does not do it yet, and
                    a disabled button pretending otherwise would be worse than saying so.
                  </p>
                  <div className="row" style={{ marginTop: 18 }}>
                    <button className="btn" type="button" onClick={() => setHalf("upside")}>
                      Buy the upside instead
                    </button>
                  </div>
                </>
              )}
            </motion.div>
          </AnimatePresence>

          <Rise className="row" delay={120} style={{ marginTop: 28 }}>
            <Link className="btn ghost" href="/orders">
              Every open order
            </Link>
          </Rise>
        </div>
      </section>
    </>
  );
}
