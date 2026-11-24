"use client";

import Link from "next/link";
import Stats from "@/components/Stats";
import Simulator from "@/components/Simulator";
import SeriesCard from "@/components/SeriesCard";
import { HeroSplit } from "@/components/HeroSplit";
import { Machine } from "@/components/mech/Machine";
import { Magnetic, Rise, SmoothScroll, WordReveal } from "@/components/Motion";
import { REPO } from "@/lib/chain";
import { useSeries } from "@/lib/useStamp";

/**
 * The landing page.
 *
 * It is written against one test: a stranger with no context, ten seconds, and
 * no patience. In that time they have to learn what the thing does, see it do
 * it, and find the one button. Everything that failed that test is gone —
 * including four paragraphs that described the instrument before letting
 * anybody touch it, and a band of caveats that belongs on /verify, where a
 * reader has already decided they care.
 *
 * So the headline says what it DOES rather than what it is built from. "The
 * payoff is a chip" is the most interesting sentence in this project and it is
 * the wrong first sentence: it describes our implementation to somebody who
 * does not yet know what we implemented. The chip is the second sentence.
 *
 * There is one call to action above the fold, not three. Three buttons is a
 * menu, and a menu is a decision — which is exactly what a reader who does not
 * yet know what this is cannot make.
 */
export default function Home() {
  const { data: series } = useSeries();
  // Phase 1 is settled; phase 0 is open. A settled one is a finished lifecycle,
  // which is the only kind that proves anything to somebody arriving now.
  const settled = (series ?? []).filter((s) => s.health?.phase === 1);

  return (
    <>
      <SmoothScroll />

      {/* ── what it does, demonstrated ─────────────────────────────────────── */}
      <section className="band open" style={{ paddingTop: 76, paddingBottom: 52 }}>
        <div className="wrap hero-two">
          <div>
            <p className="eyebrow">X Layer mainnet · chain 196</p>
            <WordReveal as="h1" className="claim" style={{ maxWidth: "14ch", marginTop: 14 }}>
              Split a deposit into a floor and the upside.
            </WordReveal>
            <Rise as="p" className="lede" delay={100} style={{ marginTop: 20, fontSize: 19 }}>
              Two tokens. One keeps you safe if the price falls, the other keeps the gains if it
              rises. A <strong>chip</strong> decides the split — so neither side can change the
              terms, and nobody has to be trusted to do it fairly.
            </Rise>
            <Rise className="row" delay={180} style={{ marginTop: 30 }}>
              <Magnetic>
                <Link className="btn" href="#try">
                  Try it — no wallet
                </Link>
              </Magnetic>
            </Rise>
          </div>

          <Rise className="hero-fig" delay={240}>
            <HeroSplit />
          </Rise>
        </div>
      </section>

      {/* ── live numbers ──────────────────────────────────────────────────── */}
      <section className="band tight">
        <div className="wrap">
          <Stats />
        </div>
      </section>

      {/* ── do it ─────────────────────────────────────────────────────────── */}
      <section className="band" id="try">
        <div className="wrap">
          <div className="shead">
            <h2>Move the price. The chip answers.</h2>
            <span className="eyebrow">no wallet · nothing moves</span>
          </div>
          <Rise delay={60} style={{ marginTop: 20 }}>
            <Simulator series={series ?? []} />
          </Rise>
        </div>
      </section>

      {/* ── why it is safe ────────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>Nobody has to review the payoff.</h2>
            <span className="eyebrow">the machine</span>
          </div>
          <Rise delay={60} style={{ marginTop: 20 }}>
            <Machine />
          </Rise>
          <Rise className="row" delay={120} style={{ marginTop: 22 }}>
            <Link className="btn ghost sm" href="/how">
              The other two pictures
            </Link>
          </Rise>
        </div>
      </section>

      {/* ── it already happened ───────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>It has settled twice, with real money.</h2>
            <span className="eyebrow">read from the chain, now</span>
          </div>
          <Rise as="p" className="note" delay={60} style={{ marginTop: 14, maxWidth: "58ch" }}>
            One of them against a circuit a stranger wrote, which we have never read. Conservation
            held to the unit on both.
          </Rise>
          <div className="grid" style={{ marginTop: 20 }}>
            {settled.map((s, i) => (
              <Rise key={s.addr} delay={i * 90}>
                <SeriesCard s={s} />
              </Rise>
            ))}
            {settled.length === 0 && <p className="note">Reading X Layer…</p>}
          </div>
        </div>
      </section>

      {/* ── close ─────────────────────────────────────────────────────────── */}
      <section className="band open" style={{ paddingBottom: 96 }}>
        <div className="wrap" style={{ textAlign: "center" }}>
          <WordReveal className="claim sm" style={{ maxWidth: "18ch", margin: "0 auto" }}>
            There is one resting on mainnet right now.
          </WordReveal>
          <Rise
            as="p"
            className="note"
            delay={100}
            style={{ margin: "16px auto 0", maxWidth: "50ch" }}
          >
            Anyone can take it. It costs a few thousandths of a cent in gas and nothing else.
          </Rise>
          <Rise className="row" delay={160} style={{ marginTop: 28, justifyContent: "center" }}>
            <Magnetic>
              <Link className="btn" href="/app">
                Take one
              </Link>
            </Magnetic>
            <a className="btn ghost" href={REPO} target="_blank" rel="noreferrer">
              Read the source
            </a>
          </Rise>
        </div>
      </section>
    </>
  );
}
