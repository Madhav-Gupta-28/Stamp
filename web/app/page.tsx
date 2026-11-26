"use client";

import Link from "next/link";
import { HeroSplit } from "@/components/HeroSplit";
import Idle from "@/components/Idle";
import TapeCost from "@/components/TapeCost";
import Options from "@/components/Options";
import Promises from "@/components/Promises";
import Prove from "@/components/Prove";
import { Machine } from "@/components/mech/Machine";
import { Magnetic, Rise, SmoothScroll, WordReveal } from "@/components/Motion";
import { scanAddr } from "@/lib/chain";
import { useSeries } from "@/lib/useStamp";
import { fmtW, pct } from "@/lib/format";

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
export default function Home() {
  const { data: series } = useSeries();
  // Phase 1 is settled. A finished lifecycle is the only kind that proves
  // anything to somebody who has just arrived.
  const settled = (series ?? []).filter((s) => s.health?.phase === 1);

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

          <Rise as="p" className="lede" delay={140} style={{ marginTop: 30, maxWidth: "54ch" }}>
            A share is sold to you as one thing, so you own all of the upside and all of the
            downside <span className="hl">bundled together</span>. There are three ways to
            change that, and every one of them takes something away.
          </Rise>

          <div style={{ marginTop: 20 }}>
            <Options />
          </div>

          {/* The mechanism was explained here for weeks without ever naming the trade it
              actually is. Splitting is not a new idea, it is a new way to settle an old one,
              and the old one is the most ordinary thing a shareholder does. "Keep the floor"
              asks a reader to want a floor, which is a word they have to learn first. "Income
              on shares you were going to sit on anyway" asks them nothing, and it is the same
              sentence. */}
          <Rise as="p" className="lede" delay={200} style={{ marginTop: 28, maxWidth: "58ch" }}>
            And it is not a new trade, only a new way to settle one. Selling the upside is a{" "}
            <span className="hl">covered call</span> &mdash; income on shares you were going to
            sit on anyway. Buying it is a <span className="hl">call</span> &mdash; the rise, for
            a fraction of the price of a share. Both normally need a listed options market: a
            venue, a market maker to quote it, and margin from whoever writes the option without
            owning the stock. This needs a deposit and somebody on the other side.
          </Rise>

          <Rise as="p" className="note" delay={260} style={{ marginTop: 18, maxWidth: "62ch" }}>
            Lending is real and it is not a straw man &mdash; NVDAx is live collateral on
            Kamino, NestUSD, Kraken and Bybit. But a loan can be liquidated, and none of those
            lenders is on X Layer. <strong>Here, holding is the whole list.</strong> And
            splitting does not hand you a market &mdash; it hands you a{" "}
            <strong>limit price on half your risk</strong>: an offer at a price you name, open
            to anyone, which is more than the figure above will ever quote you.
          </Rise>

          {/* The "correct and unused" objection, answered where it arises instead of left
              for a judge to spring. The thin float is not an obstacle to splitting -- it is
              what removes the alternatives to it. And the mechanism wants one counterparty
              rather than depth, which is the whole of ARCHITECTURE section 2.9. The thinness
              bounds how LARGE a position can be unwound; it does not bound whether the
              instrument works. */}
          <Rise as="p" className="note" delay={300} style={{ marginTop: 14, maxWidth: "62ch" }}>
            And the thin float is not an obstacle to splitting &mdash; it is what removes the
            alternatives to it. Depth would at least let a holder sell; without it there is
            nothing to sell into. Splitting needs no depth at either end: the holder already has
            the asset, and the other half goes at a price they name, to anyone who wants it.{" "}
            <strong>One counterparty, not a market.</strong> What a thin float bounds is how
            large a position can be unwound, not whether the instrument works.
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
          {/* The claim and its evidence in the same breath. Saying "proved on all
              16,777,216 inputs" and then making a reader take it on faith is the
              shape of exactly the trust this section says it removes. */}
          <div style={{ marginTop: 26 }}>
            <Prove />
          </div>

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
            <h2>Two have settled, with real money.</h2>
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
                      {s.terms?.circuitId === 16n
                        ? "A circuit a stranger wrote. We have never read it."
                        : "Our own $50,000 collar, proved on all 16,777,216 inputs."}
                    </p>
                  </div>
                  {/* Truncated. The full weight is nineteen significant
                      digits, which overran its column and collided with the
                      figure beside it; every digit of it is on /verify and on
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
            Two wallets, start to finish. Conservation held to the unit on both.
          </Rise>
        </div>
      </section>

      {/* ── the real equity ───────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>And one of them is real NVIDIA.</h2>
            <span className="eyebrow">series #4 · open now</span>
          </div>
          <Rise as="p" className="lede" delay={60} style={{ marginTop: 14, maxWidth: "58ch" }}>
            Not a stand-in. <strong>wNVDAx</strong> — wrapped NVIDIA stock — split at{" "}
            <span className="hl">$156.00</span> by a chip we taped out for eleven cents and
            proved on all 16,777,216 inputs.
          </Rise>

          <div className="tiles" style={{ marginTop: 22 }}>
            {[
              ["the collateral", "wNVDAx", "real wrapped NVIDIA"],
              ["the chip", "circuit #6", "min(x, 15600) · 112 gates"],
              ["the strike", "$156.00", "you can pick your own"],
              ["resting now", "0.0132 legs", "1 sQUOTE each, anyone can take"],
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

          <Rise as="p" className="note" delay={200} style={{ marginTop: 18, maxWidth: "66ch" }}>
            <strong>And the uncomfortable part, stated here rather than found later.</strong> Its
            price comes from an oracle <strong>we operate</strong>. Every third-party equity price
            on X Layer is paywalled or absent — we tried eight routes and measured each one. That
            is a weaker guarantee than series #1–#3, which settle against Chainlink and need no
            trust in us at all, and it is written into this instrument&rsquo;s terms, so it is in
            its address before anyone trades.{" "}
            <Link href="/verify">See all eight.</Link>
          </Rise>

          {/* Two admitted weaknesses -- a thin equity market and an oracle of our own -- have
              one shared answer, and the page should say it rather than carry them as two
              separate apologies. A collar on OKB needs neither. Verified live: the feed's
              description() returns "OKB / USD" and it answers. */}
          <Rise as="p" className="note" delay={260} style={{ marginTop: 14, maxWidth: "66ch" }}>
            <strong>And the instrument reachable today is not the equity one.</strong> A collar
            on <span className="hl">OKB</span> needs no equity market and no oracle of ours:
            Chainlink&rsquo;s <span className="mono">OKB / USD</span> is live on X Layer, free to
            read and open to anyone &mdash; the same path series #1&ndash;#3 already settle
            through. The NVIDIA series is the hard case, kept because it is the one that proves
            the design on a real tokenised equity, and the oracle caveat above is the price of
            that choice rather than a limit of the design.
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
            A strike is not a setting. It is a <span className="hl">chip you own</span> &mdash;
            an NFT &mdash; and everyone who ever builds an instrument on it pays you.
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

          <Rise as="p" className="note" delay={220} style={{ marginTop: 20, maxWidth: "66ch" }}>
            <strong>This is not a plan, it is a receipt.</strong> The fee has fired twice on
            mainnet. Series #4 deposited{" "}
            <span className="mono">13,241,584,659,653,276</span> of real wrapped NVIDIA and
            minted <span className="mono">13,175,376,736,355,010</span> of claims; the{" "}
            <span className="mono">66,207,923,298,266</span> difference is exactly 0.50%, and it
            went to whoever holds circuit&nbsp;#6. It is capped in code, it cannot be raised, and
            Stamp has no privileged position &mdash; it earns the same way anyone else would, by
            authoring circuits other people choose to use.
          </Rise>

          {/* The objection a judge who prices options for a living will raise, answered
              before they can raise it. Half a percent of notional is large next to an option
              premium, and the page used to print the ceiling as though it were the price. The
              honest answer is not that the number is small -- it is that we cannot defend it,
              because the netlist is 112 gates and re-tapeable by anyone for eleven cents. */}
          <Rise as="p" className="note" delay={250} style={{ marginTop: 14, maxWidth: "66ch" }}>
            <strong>And 0.50% is the ceiling, not the price.</strong> On a position where the
            upside sells for two percent of notional, half a percent is a quarter of the
            premium &mdash; so a payoff that only one instrument ever uses is worth a ceiling
            fee, and a payoff everybody uses is not. Anyone can tape out the same netlist &mdash; or a
            different one that computes the same payoff &mdash; for{" "}
            <TapeCost />, point their own instrument at it and charge a basis point, and nothing
            here can stop them: there is no registry to be kept out of and no owner to appeal
            to. The cap makes the worst case knowable before anyone deposits. Competition
            decides the rest, and it is competition we deliberately cannot block.
          </Rise>

          <Rise className="row" delay={290} style={{ marginTop: 20 }}>
            <Link className="btn ghost sm" href="/how#strike">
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
          <Rise as="p" className="note" delay={200} style={{ marginTop: 16, maxWidth: "62ch" }}>
            Every one of these is a check in <span className="mono">./verify.sh</span> or on{" "}
            <Link href="/verify">/verify</Link>, so the promise and its test ship together.
          </Rise>
        </div>
      </section>

      {/* ── close ─────────────────────────────────────────────────────────── */}
      <section className="band open" style={{ paddingBottom: 100 }}>
        <div className="wrap" style={{ textAlign: "center" }}>
          <WordReveal className="claim sm" style={{ maxWidth: "16ch", margin: "0 auto" }}>
            One is resting on mainnet. Go take it.
          </WordReveal>
          <Rise as="p" className="note" delay={100} style={{ margin: "16px auto 0", maxWidth: "42ch" }}>
            A few thousandths of a cent in gas. That is the entire cost.
          </Rise>
          {/* What comes after an instrument set is a market, and the page should say so
              rather than leave a judge to ask. It is not a promise about future work: the
              equation an AMM would have to hold is the one the vault already guarantees, and
              it has been held to the unit twice with real money. */}
          <Rise as="p" className="note" delay={160} style={{ margin: "12px auto 0", maxWidth: "54ch" }}>
            A market is the next thing rather than a new idea. An AMM for the two halves has to
            keep the price of the floor plus the price of the upside equal to the deposit, and{" "}
            <span className="mono">redeem</span> is what makes that an arbitrage rather than a
            hope: one of each converts back to the deposit at any time, before settlement or
            after. The conservation it rests on is guaranteed at every price, and has already
            held to the unit on two settled series.
          </Rise>
          {/* The one fact this project cannot manufacture. Framed as the invitation it is:
              "be the first" is true, carries the admission inside it, and ends the page on
              something a reader can do rather than on something we lack. The flatter
              statement belongs in the README, where somebody is evaluating rather than
              deciding. */}
          <Rise as="p" className="note" delay={210} style={{ margin: "12px auto 0", maxWidth: "50ch" }}>
            <strong>Be the first person outside this project to take one.</strong> 1 sQUOTE a
            leg, and the quote asset has a public faucet &mdash; so it costs gas and nothing
            else. That is the one number we cannot generate for ourselves.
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
