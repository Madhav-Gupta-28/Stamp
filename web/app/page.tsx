"use client";

import Link from "next/link";
import { HeroSplit } from "@/components/HeroSplit";
import Idle from "@/components/Idle";
import TapeCost from "@/components/TapeCost";
import Options from "@/components/Options";
import Promises from "@/components/Promises";
import { Machine } from "@/components/mech/Machine";
import { Magnetic, Rise, SmoothScroll, WordReveal } from "@/components/Motion";
import { KNOWN_SERIES, scanAddr } from "@/lib/chain";
import { useSeries } from "@/lib/useStamp";
import { fromUnits, fmtW, pct } from "@/lib/format";

/**
 * The landing page.
 *
 * Written against one test: a stranger, ten seconds, no patience and no idea
 * what a structured product is. In that time they have to learn what the thing
 * does, watch it do it, and find the one button.
 *
 * So the headline is a promise rather than a description. "Split a deposit into
 * a floor and the upside" names a mechanism to somebody who has not yet been
 * given a reason to want one; "Keep the floor. Sell the upside." is the same
 * fact as an offer, and an offer is a thing a reader can decide about.
 *
 * It is now one step further back than that. "Keep the floor. Sell the upside."
 * is an offer, but it is an offer in two nouns the reader has not met -- it
 * assumes somebody already wants a floor. The headline is the three verbs
 * instead, because a share really does have exactly two uses and the whole
 * product is the third; the band below prices all three and the lede names the
 * halves. The old line did not die, it moved into the lede where its nouns
 * arrive with the picture that explains them.
 *
 * The simulator used to sit here under its own heading. It is gone — the hero
 * already demonstrates the split with nothing to fill in, and a form on a
 * landing page asks a stranger to do work before they know why. It is the whole
 * subject of /app, one click away.
 */
/**
 * "Three are resting", not "3 are resting", and never "None" while the chain is
 * still answering.
 *
 * Counts on this page are read from the factory, so they are correct but they
 * start at zero for one render. A heading that flashes "None have settled" is
 * worse than one that waits, so the caller passes `undefined` until the read
 * lands and gets a count-free sentence in the meantime.
 */
const WORDS = ["None", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine"];
const said = (n: number, one: string, many: string) =>
  `${WORDS[n] ?? n} ${n === 1 ? one : many}`;

export default function Home() {
  const { data: series } = useSeries();
  // Phase 1 is settled. A finished lifecycle is the only kind that proves
  // anything to somebody who has just arrived.
  const settled = (series ?? []).filter((s) => s.health?.phase === 1);
  // Counted, never written. Series #5 observes on 1 December -- inside the
  // judging window -- so every sentence on this page that says how many have
  // settled or how many are open to take had to stop being a word somebody
  // typed. `takeable` is the lens's own flag for "a stranger could take this
  // right now", so the close counts exactly what it offers.
  const open = (series ?? []).filter((s) => s.offer?.takeable);
  // The tile used to read "0.0132 legs", typed by hand from a terminal. It is the
  // escrowed balance of series #4's offer, so it is read instead.
  const nvda = (series ?? []).find((s) => s.index === 4);
  const nvdaResting =
    nvda?.offer && nvda.terms
      ? `${fromUnits(nvda.offer.escrowed, nvda.terms.decimals, 4)} legs`
      : null;

  return (
    <>
      <SmoothScroll />

      {/* ── the offer, demonstrated ───────────────────────────────────────── */}
      <section className="band open" style={{ paddingTop: 80, paddingBottom: 60 }}>
        <div className="wrap hero-two">
          <div>
            <p className="eyebrow" style={{ fontSize: 10 }}>
              X Layer mainnet
            </p>
            {/* Each sentence is passed as one element, not as text. WordReveal splits
                strings on whitespace, so "Hold it. Sell it. Or split it." as a string
                can wrap mid-sentence ("Hold it. Sell / it. Or split it.") depending on
                the measure. An element counts as a single word, so the only legal break
                is between the verbs. */}
            <WordReveal as="h1" className="claim" style={{ maxWidth: "15ch", marginTop: 14 }}>
              <span>Hold it.</span> <span>Sell it.</span>{" "}
              <span className="hl">Or split it.</span>
            </WordReveal>
            <Rise as="p" className="lede" delay={100} style={{ marginTop: 20, fontSize: 19, maxWidth: "40ch" }}>
              One <span className="hl">stock</span> becomes two tokens. Keep the floor, sell the
              upside &mdash; and nothing can be liquidated, because nothing is borrowed. A{" "}
              <span className="hl">chip</span> sets the line, and nobody can move it.
            </Rise>
            <Rise className="row" delay={180} style={{ marginTop: 30 }}>
              <Magnetic>
                <Link className="btn" href="/app">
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

      {/* ── the problem, before the mechanism ─────────────────────────────────
          This section did not exist for most of the build, and its absence was the
          single biggest hole in the project. The page explained beautifully what
          Stamp DOES and never once said why anybody would want it. A mechanism is
          not a reason. */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>A tokenised share can only sit there.</h2>
            <span className="eyebrow">the problem</span>
          </div>

          {/* Static. See the note in Options.tsx: a <Rise> here leaves the block at
              opacity 0 for anyone who jumps rather than scrolls. */}
          <div style={{ marginTop: 22 }}>
            <Idle />
          </div>

          {/* No lede here. The heading states the problem and the table proves it, so a
              sentence between them was a speed bump that restated both. */}
          <div style={{ marginTop: 24 }}>
            <Options />
          </div>

          {/* This was two muted notes in the same grey as everything else, which buried
              the one line on the page that turns a mechanism into a trade a reader already
              has a name for. It gets the page's only fill. The long forms -- the limit
              price on half your risk, the thin-float inversion, one counterparty rather
              than a market -- are in README.md and BUSINESS.md, where somebody arguing
              with us reads. */}
          <Rise className="callout" delay={200}>
            Selling the upside is a <strong>covered call</strong>; buying it is a{" "}
            <strong>call</strong>. Both normally need an options market &mdash; this needs a
            deposit.
            <span className="co-sub">
              And a loan can be liquidated. One against this exact token opened on X Layer
              in November, at 62.5% &mdash; with nothing supplied to it yet.
            </span>
          </Rise>
        </div>
      </section>

      {/* ── why a stranger's payoff is safe ───────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>Nobody has to review the payoff.</h2>
            <span className="eyebrow">the chip</span>
          </div>
          <Rise delay={60} style={{ marginTop: 22 }}>
            <Machine />
          </Rise>
          <Rise className="row" delay={180} style={{ marginTop: 22 }}>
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
            <h2>
              {series
                ? `${said(settled.length, "has", "have")} settled, with real money.`
                : "Settled on mainnet, with real money."}
            </h2>
            <span className="eyebrow">read from the chain, now</span>
          </div>

          <div style={{ marginTop: 20 }}>
            {settled.map((s, i) => (
              <Rise key={s.addr} delay={i * 110} className="vrow">
                <div className="beside" style={{ gap: 20, alignItems: "center" }}>
                  <div>
                    <a
                      href={scanAddr(s.addr)}
                      target="_blank"
                      rel="noreferrer"
                      style={{ fontSize: 17, fontWeight: 600 }}
                    >
                      Series #{s.index} ↗
                    </a>
                    <p className="note" style={{ margin: "4px 0 0" }}>
                      {KNOWN_SERIES.find(
                        (k) => k.addr.toLowerCase() === s.addr.toLowerCase(),
                      )?.line ?? `Circuit #${s.terms?.circuitId ?? "—"}.`}
                    </p>
                  </div>
                  {/* Truncated. The full weight is nineteen significant
                      digits, which overran its column and collided with the
                      figure beside it; every digit of it is on /proof and on
                      that instrument's own page, where the exactness is the
                      point rather than the noise. */}
                  <div className="tiles" style={{ gap: 10 }}>
                    <div>
                      <span className="k">Settled at w</span>
                      <span className="v sm mono">
                        {s.health ? fmtW(s.health.w).slice(0, 10) : "—"}
                      </span>
                    </div>
                    <div>
                      <span className="k">The floor got</span>
                      <span className="v sm floor">{s.health ? pct(s.health.w) : "—"}</span>
                    </div>
                    <div>
                      <span className="k">The upside got</span>
                      <span className="v sm up">
                        {s.health ? pct(10n ** 18n - s.health.w) : "—"}
                      </span>
                    </div>
                  </div>
                </div>
              </Rise>
            ))}
            {settled.length === 0 && <p className="note">Reading X Layer…</p>}
          </div>

          <Rise as="p" className="note" delay={200} style={{ marginTop: 18 }}>
            Start to finish, by separate wallets. Conservation held to the unit on every
            one.
          </Rise>
        </div>
      </section>

      {/* ── the real equity ───────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>One of them holds real NVIDIA.</h2>
            <span className="eyebrow">series #4 · open, not settled</span>
          </div>
          <Rise as="p" className="lede" delay={60} style={{ marginTop: 14, maxWidth: "42ch" }}>
            Real <strong>wNVDAx</strong>, split at <span className="hl">$156.00</span> by a chip
            that cost eleven cents.
          </Rise>

          <div className="tiles" style={{ marginTop: 22 }}>
            {[
              ["the collateral", "wNVDAx", "real wrapped NVIDIA"],
              ["the chip", "circuit #6", "min(x, 15600) · 112 gates"],
              ["the strike", "$156.00", "you can pick your own"],
              [
                "resting now",
                nvdaResting ?? "—",
                "1 sQUOTE each, anyone can take",
              ],
            ].map(([k, v, sub], i) => (
              <Rise
                key={k}
                delay={i * 70}
                style={{
                  background: "var(--card)",
                  border: "1px solid var(--rule)",
                  borderRadius: 8,
                  padding: "14px 16px",
                }}
              >
                <span className="k">{k}</span>
                <div className="v" style={{ fontSize: 21, marginTop: 4 }}>
                  {v}
                </div>
                <div className="note" style={{ fontSize: 12, marginTop: 3 }}>
                  {sub}
                </div>
              </Rise>
            ))}
          </div>

          {/* The caveat and its answer, in that order, in one block.
              Series #5 existed for three days before this line, and nowhere on the
              landing page -- so the only instrument that needs nothing we operate was
              invisible exactly where a judge forms the oracle objection. Naming it
              here is worth more than a section of its own: the weakness is admitted
              and closed in the same breath, which is the only way a caveat reads as
              confidence rather than hedging. All eight routes are on /proof. */}
          <Rise as="p" className="note" delay={200} style={{ marginTop: 18, maxWidth: "58ch" }}>
            Its price comes from an oracle <strong>we run</strong> &mdash; every third-party
            equity feed on X Layer is paywalled or absent.{" "}
            <Link href="/proof#oracle">All eight routes.</Link>{" "}
            <Link href="/orders/0xD1b9a66A8f8377Ad2bbcc4F5c4a5Cb01028199AD">
              <strong>Series #5</strong>
            </Link>{" "}
            answers it: a $70.00 OKB collar settling against <strong>Chainlink</strong>, with
            no feed of ours anywhere in it.
          </Rise>

          <Rise className="row" delay={300} style={{ marginTop: 20 }}>
            <Link className="btn ghost sm" href="/orders/0xEC10A1C759B7Ba6d292E2fa6DaBe08040f8c04ad">
              Everything about series #4
            </Link>
          </Rise>
        </div>
      </section>

      {/* ── who gets paid ─────────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            {/* Computed, not written. "Eleven cents" was true at OKB $81 and is one
                market move from being a figure a judge can disprove by reading the tile
                directly below it. The fallback is the OKB amount, which never goes
                stale, so the heading is never a dash and never wrong. */}
            <h2>
              <TapeCost /> buys a payoff that earns forever.
            </h2>
            <span className="eyebrow">the business, already running</span>
          </div>

          <Rise as="p" className="lede" delay={60} style={{ marginTop: 14, maxWidth: "56ch" }}>
            Tape out a strike <span className="hl">once</span>. Everyone who ever builds an
            instrument on it pays you &mdash; and Stamp can neither stop them nor take a cut.
          </Rise>

          <div className="tiles" style={{ marginTop: 22 }}>
            {[
              ["to tape one out", <TapeCost key="c" />, "0.0013 OKB, once, and it exists forever"],
              ["you hold", "the NFT", "ownerOf(id) — nobody can take or dilute it"],
              ["you earn", "up to 0.50%", "of everything anyone mints against your strike"],
              ["Stamp takes", "nothing", "no protocol fee, no owner, no treasury"],
            ].map(([k, v, sub], i) => (
              <Rise
                key={String(k)}
                delay={i * 70}
                style={{
                  background: "var(--card)",
                  border: "1px solid var(--rule)",
                  borderRadius: 8,
                  padding: "14px 16px",
                }}
              >
                <span className="k">{k}</span>
                <div className="v" style={{ fontSize: 21, marginTop: 4 }}>
                  {v}
                </div>
                <div className="note" style={{ fontSize: 12, marginTop: 3 }}>
                  {sub}
                </div>
              </Rise>
            ))}
          </div>

          {/* The exact integers and the fee-equilibrium argument are in README.md and
              BUSINESS.md section 3. What belongs here is the claim, not its defence. */}
          <Rise as="p" className="note" delay={220} style={{ marginTop: 20, maxWidth: "54ch" }}>
            It has fired <strong>twice on mainnet</strong>, once against real NVIDIA. And 0.50%
            is the ceiling, not the price &mdash; anyone can tape out the same payoff and
            charge less.
          </Rise>

          <Rise className="row" delay={290} style={{ marginTop: 20 }}>
            <Link className="btn ghost sm" href="/how">
              Tape out your own strike
            </Link>
          </Rise>
        </div>
      </section>

      {/* ── what holds without us ─────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>What you can check without trusting us.</h2>
            <span className="eyebrow">properties of code, not policies</span>
          </div>
          <div style={{ marginTop: 22 }}>
            <Promises />
          </div>
          <Rise as="p" className="note" delay={200} style={{ marginTop: 16, maxWidth: "46ch" }}>
            Every one is a check in <span className="mono">./verify.sh</span> or on{" "}
            <Link href="/proof">/proof</Link>.
          </Rise>
        </div>
      </section>

      {/* ── close ─────────────────────────────────────────────────────────── */}
      <section className="band open" style={{ paddingBottom: 100 }}>
        <div className="wrap" style={{ textAlign: "center" }}>
          <WordReveal className="claim sm" style={{ maxWidth: "18ch", margin: "0 auto" }}>
            <span>
              {series ? `${said(open.length, "is", "are")} resting on mainnet.` : "Resting on mainnet."}
            </span>{" "}
            <span className="hl">Go take one.</span>
          </WordReveal>
          {/* One line. The market that comes next, the parity that `redeem` turns into an
              arbitrage, and the flat admission about outside takes are all in README.md.
              A close that argues is not a close. */}
          <Rise as="p" className="note" delay={100} style={{ margin: "16px auto 0", maxWidth: "44ch" }}>
            A few thousandths of a cent in gas &mdash; and nobody outside this project has
            taken one yet.
          </Rise>
          <Rise className="row" delay={270} style={{ marginTop: 28, justifyContent: "center" }}>
            <Magnetic>
              <Link className="btn" href="/orders">
                See the open orders
              </Link>
            </Magnetic>
          </Rise>
        </div>
      </section>
    </>
  );
}
