"use client";

import { useState } from "react";
import Link from "next/link";
import { AnimatePresence, motion } from "motion/react";
import Simulator from "@/components/Simulator";
import Desk from "@/components/Desk";
import CurveChart from "@/components/Curve";
import Offers from "@/components/Offers";
import { Pills, Rise, SmoothScroll, useReducedMotion } from "@/components/Motion";
import { num } from "@/lib/format";
import { useBlockNumber, useCurve, useSeries } from "@/lib/useStamp";

/**
 * The app.
 *
 * Four things, in the order somebody actually wants them: a title that says
 * what the page is for, the one card where both things you can do live, the
 * orders anybody can take, and the one picture that proves the numbers are not
 * ours.
 *
 * It used to be seven sections, and the two things a visitor can DO were the
 * second and third of them, described separately and laid out identically, so
 * neither looked like the point. The intros each of those carried are gone:
 * the card says what it does by doing it, and a paragraph explaining a form
 * that is already on screen is a paragraph nobody reads.
 *
 * The instrument cards that used to sit here are gone too — the order book
 * below already carries the series number, the circuit, its gate count and
 * whether it is open, which is everything those cards said and a price as
 * well.
 */
export default function AppPage() {
  const { data: series, isLoading, error } = useSeries();
  const { data: block } = useBlockNumber();
  const list = series ?? [];
  const reduce = useReducedMotion();

  const [mode, setMode] = useState<"price" | "take">("price");
  const [a, setA] = useState(0);
  const [b, setB] = useState(1);
  const curveA = useCurve(list[a]);
  const curveB = useCurve(list[b]);

  return (
    <>
      <SmoothScroll />

      {/* ── what this page is for ─────────────────────────────────────────── */}
      <section className="band tight open" style={{ paddingTop: 72, paddingBottom: 8 }}>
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
          <p className="lede" style={{ marginTop: 12, maxWidth: "52ch" }}>
            Name a price. The chip tells you how the money splits — then take a real one if you
            want it.
          </p>
          {error && (
            <div className="err" style={{ marginTop: 14 }}>
              Could not read X Layer. Every figure on this page comes from the chain, so nothing is
              shown rather than a number that might be stale.{" "}
              {error instanceof Error ? error.message : ""}
            </div>
          )}
        </div>
      </section>

      {/* ── the one card ──────────────────────────────────────────────────── */}
      <section className="band" id="desk" style={{ paddingTop: 28 }}>
        <div className="wrap">
          <div className="appbar">
            <Pills
              id="mode"
              label="What you want to do"
              value={mode}
              onChange={setMode}
              options={[
                { value: "price", label: "Price it" },
                { value: "take", label: "Take one" },
              ]}
            />
            <span className="eyebrow">
              {mode === "price" ? "no wallet · nothing moves" : "real money · mainnet"}
            </span>
          </div>

          <div style={{ marginTop: 16 }}>
            <AnimatePresence mode="wait" initial={false}>
              <motion.div
                key={mode}
                initial={reduce ? false : { opacity: 0, y: 10 }}
                animate={{ opacity: 1, y: 0 }}
                exit={reduce ? undefined : { opacity: 0, y: -6 }}
                transition={{ duration: 0.25, ease: [0.2, 0.7, 0.2, 1] }}
              >
                {mode === "price" ? <Simulator series={list} /> : <Desk series={list} />}
              </motion.div>
            </AnimatePresence>
          </div>

          <p className="note" style={{ marginTop: 14, maxWidth: "70ch" }}>
            {mode === "price" ? (
              <>
                That answer comes from <strong>TapeOut&rsquo;s own interpreter</strong> — the same
                call the vault makes when it settles, not a model of it. The command underneath is
                that call from a terminal; if the two disagree, this page is wrong.
              </>
            ) : (
              <>
                <strong>Take</strong> signs one call with the exact cost just quoted, never a blank
                cheque — if the maker moved the ask it reverts rather than overpaying. The quote
                asset is openly mintable and the faucet is its own public{" "}
                <span className="mono">mint</span>, so this costs you gas and nothing else.
              </>
            )}
          </p>
        </div>
      </section>

      {/* ── everything anybody can take ───────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>Open orders</h2>
            <span className="eyebrow">read live from the lens</span>
          </div>
          <Rise delay={60} style={{ marginTop: 18 }}>
            <Offers series={list} />
            {isLoading && !series && <p className="note">Reading the factory…</p>}
          </Rise>
          <Rise as="p" className="note" delay={100} style={{ marginTop: 16 }}>
            Found by asking the factory how many instruments exist, not from a list we keep — a
            fourth one created by anybody at all would appear here without a deploy. The resting
            leg count is the only figure on this site we do not control.
          </Rise>
        </div>
      </section>

      {/* ── the proof the numbers are not ours ────────────────────────────── */}
      <section className="band open" style={{ paddingBottom: 92 }}>
        <div className="wrap">
          <div className="shead">
            <h2>Both curves came from the chip, not from us.</h2>
            <span className="eyebrow">two curves, one lens</span>
          </div>
          <Rise as="p" className="note" delay={60} style={{ marginTop: 14, maxWidth: "64ch" }}>
            Ours is a clean floor. A stranger&rsquo;s is jagged, because it is a logic circuit and
            not a financial payoff — and a drawing that smoothed it into something plausible would
            be lying.
          </Rise>

          <Rise className="beside" delay={100} style={{ marginTop: 20, alignItems: "start" }}>
            {[
              [a, setA, curveA, "cA", "Left"] as const,
              [b, setB, curveB, "cB", "Right"] as const,
            ].map(([i, set, curve, id, label]) => (
              <div key={id}>
                <div className="field" style={{ marginBottom: 12 }}>
                  <label htmlFor={id}>{label}</label>
                  <select id={id} value={i} onChange={(e) => set(Number(e.target.value))}>
                    {list.map((s, k) => (
                      <option key={s.addr} value={k}>
                        Series #{s.index} — circuit #{String(s.terms?.circuitId ?? "?")} ·{" "}
                        {s.circuit ? `${s.circuit.nGates} gates` : "?"}
                      </option>
                    ))}
                  </select>
                </div>
                <CurveChart
                  curve={curve.data}
                  label={`Payoff curve for series #${list[i]?.index ?? ""}`}
                  compact
                />
              </div>
            ))}
          </Rise>

          <Rise className="row" delay={140} style={{ marginTop: 24 }}>
            <Link className="btn ghost" href="/verify">
              Check every figure on this page
            </Link>
          </Rise>
        </div>
      </section>
    </>
  );
}
