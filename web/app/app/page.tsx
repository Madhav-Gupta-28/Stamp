"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { AnimatePresence, motion } from "motion/react";
import Simulator from "@/components/Simulator";
import Desk from "@/components/Desk";
import Floor from "@/components/Floor";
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
 * Both halves act now. For most of the build the floor side said "this page
 * does not do it yet", which was honest and was also half the product missing.
 * It turned out to be one call: `open(amount, askPerLeg, quote)` mints both
 * legs, hands the senior to the caller and escrows the junior at the caller's
 * own price -- so keeping the floor and selling the upside is not a sequence
 * this page has to choreograph, it is a function the contract already had.
 */
export default function AppPage() {
  const { data: series, error } = useSeries();
  const { data: block } = useBlockNumber();
  const list = series ?? [];
  const reduce = useReducedMotion();
  const [half, setHalf] = useState<"floor" | "upside">("upside");

  /*
    Which instrument the reader arrived asking about.

    Read from `window.location.search` in an effect rather than with
    `useSearchParams`, because this app is also exported statically and served
    from a Service Worker at tape://2.2.436.tape: the hook needs a Suspense
    boundary under `output: "export"`, and the gateway's own routing is not
    Next's. `location.search` is the one thing both hosts agree about.
  */
  const [prefer, setPrefer] = useState<string | undefined>();
  useEffect(() => {
    const q = new URLSearchParams(window.location.search).get("series");
    if (q && /^0x[0-9a-fA-F]{40}$/.test(q)) setPrefer(q);
  }, []);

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
            <Simulator series={list} half={half} prefer={prefer} onPick={setPrefer} />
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
                    <Desk series={list} prefer={prefer} />
                  </div>
                  <p className="note" style={{ marginTop: 14, maxWidth: "58ch" }}>
                    One call, with the exact cost just quoted — never a blank cheque.
                  </p>
                </>
              ) : (
                <>
                  <div className="shead">
                    <h2>Keep it now.</h2>
                    <span className="eyebrow">real money · mainnet</span>
                  </div>
                  <div style={{ marginTop: 20 }}>
                    <Floor series={list} />
                  </div>
                  <p className="note" style={{ marginTop: 14, maxWidth: "58ch" }}>
                    You become the maker: you hold the protected half, and the half you did not
                    want is on the book at the price you set.
                  </p>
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
