"use client";

import Link from "next/link";
import LiveChecks from "@/components/LiveChecks";
import Prove from "@/components/Prove";
import { CHECKS } from "@/lib/checks";
import { Cast } from "@/components/bits";
import { Rise, SmoothScroll } from "@/components/Motion";
import { REPO, spec } from "@/lib/chain";
import { BUILT, CORRECTIONS, CORRECTION_COUNT, ORACLE_ROUTES, SPEND } from "@/lib/facts";

/**
 * Proof.
 *
 * It was /verify, which was wrong twice over: "verify" is a verb, so it named an
 * action the reader was supposed to perform rather than the thing the page is, and
 * it collided with `./verify.sh`, which is the actual verifier. The page is a record
 * -- live checks, the oracle disclosure, and the claims of ours that turned out to be
 * false. That is proof, including the proof that went the other way. /verify still
 * redirects, because links were already published against it.
 *
 * Asked from first principles — what belongs on this page at all? — the answer
 * turned out to cut most of it.
 *
 * This page had eleven sections and then four folds holding the addresses, the
 * silicon transactions, the composition proof, both lifecycles, the test
 * layers, the mainnet-only findings and the audit. Every one of those is a
 * transcription of a file that already exists in the repository and renders
 * perfectly well on GitHub: EVIDENCE.md, AUDIT.md, ARCHITECTURE.md. A website
 * re-typing a file is not evidence, it is a second place for the same claim to
 * drift out of date — and we have already published a correction about exactly
 * that happening (§16.35).
 *
 * What a website can do that a file cannot is run the checks against mainnet in
 * the reader's own browser, right now, in front of them. That is the page.
 *
 * The corrections stay, folded, for a different reason. They are not evidence
 * about the protocol; they are evidence about us, and a reader who cannot check
 * twenty claims is really deciding whether we would say so when one turned out
 * to be false. It is cheap for us to publish and expensive to fake, so it earns
 * its place next to the thing that proves itself.
 */
export default function Verify() {
  return (
    <>
      <SmoothScroll />

      <section className="band open" style={{ paddingTop: 76, paddingBottom: 44 }}>
        <div className="wrap">
          <h1 className="claim sm">Try to disprove it.</h1>
          <p className="lede" style={{ marginTop: 14, maxWidth: "44ch" }}>
            Nothing here asks to be believed.
          </p>
          <div style={{ marginTop: 20 }}>
            <Cast
              cmd={
                `git clone ${REPO} && cd Stamp\n` +
                `./verify.sh      # 94 checks against live X Layer\n` +
                `forge test       # 370 tests`
              }
            />
          </div>
          <p className="note" style={{ marginTop: 12 }}>
            It exits non-zero on any divergence — and falsified one of our own claims within the
            hour of being written (
            <a
              href={spec("1620-a-nonexistent-chainlink-round-returns-160-bytes-of-zero-wrong-in-detail")}
              target="_blank"
              rel="noreferrer"
            >
              §16.20
            </a>
            ).
          </p>
        </div>
      </section>

      {/* ── the only thing a web page can do that a file cannot ───────────── */}
      <section className="band tight">
        <div className="wrap">
          <div className="shead">
            {/* Derived, never written as a word. It said "Thirteen" after the count
                had become seventeen, which is the same failure as a stale price in
                prose -- a number a reader can disprove by counting. */}
            <h2>{CHECKS.length} of them are running in your browser right now.</h2>
            <span className="eyebrow">live eth_calls · no backend</span>
          </div>
          <Rise as="p" className="note" style={{ marginTop: 12, maxWidth: "60ch" }}>
            Each states what it expects <em>before</em> it runs. Open any row for the reasoning and
            the <span className="mono">cast</span> command that made it.
          </Rise>
          <Rise delay={60} style={{ marginTop: 18 }}>
            <LiveChecks />
          </Rise>
        </div>
      </section>

      {/* ── the sweep, which belongs here rather than on the landing page ──
          It opened the landing page's chip band for weeks, where it was a second
          heavy module under a figure that had already made the point. This page is
          the one that offers to be disproved, and an exhaustive sweep a reader runs
          themselves is the strongest offer on it. */}
      <section className="band tight">
        <div className="wrap">
          <div className="shead">
            <h2>And one more, over every input a circuit can be given.</h2>
            <span className="eyebrow">2²⁴ · in your browser · about a tenth of a second</span>
          </div>
          <Rise delay={60} style={{ marginTop: 18 }}>
            <Prove />
          </Rise>
        </div>
      </section>

      {/* ── why series #4 prices itself ───────────────────────────────────── */}
      <section className="band tight" id="oracle">
        <div className="wrap">
          <div className="shead">
            <h2>Series #4 declares an oracle we run, and here is why.</h2>
            <span className="eyebrow">eight routes · all measured 2026-11-25</span>
          </div>
          <Rise as="p" className="note" style={{ marginTop: 12, maxWidth: "66ch" }}>
            Series #1&ndash;#3 settle against Chainlink and need no trust in us. An equity
            instrument cannot do that on this chain &mdash; and that is a measurement rather than
            an excuse. Every route was tried, and every one is closed.
          </Rise>
          <Rise className="wide" delay={60} style={{ marginTop: 18 }}>
            <table className="libtable">
              <thead>
                <tr>
                  <th style={{ textAlign: "left" }}>Route</th>
                  <th style={{ textAlign: "left" }}>What exists</th>
                  <th style={{ textAlign: "left" }}>Why it is closed</th>
                </tr>
              </thead>
              <tbody>
                {ORACLE_ROUTES.map(([route, exists, why]) => (
                  <tr key={route}>
                    <td style={{ textAlign: "left" }}>
                      <strong>{route}</strong>
                    </td>
                    <td style={{ textAlign: "left" }} className="dim">
                      {exists}
                    </td>
                    <td style={{ textAlign: "left" }} className="bad">
                      {why}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </Rise>
          <Rise as="p" className="note" delay={100} style={{ marginTop: 16, maxWidth: "66ch" }}>
            So <span className="mono">StampPriceAttestor</span> names itself for what it is, on
            chain, where it cannot be edited out of a screenshot &mdash;{" "}
            <strong>
              &ldquo;NVDA / USD (Stamp first-party attestation, NOT a decentralised
              oracle)&rdquo;
            </strong>
            . No owner, no pause, an immutable publisher, append-only rounds, and a move beyond
            300 bps reverts. What the key <em>can</em> do is choose which prices exist. What it{" "}
            <em>cannot</em> do is choose which one settles &mdash; anyone may replace a
            settlement with a reading closer to the declared instant. That bound is the only one,
            and a wrong price still settles if nobody posts a better-placed round.
          </Rise>
        </div>
      </section>

      {/* ── evidence about us, rather than about the protocol ─────────────── */}
      <section className="band tight">
        <div className="wrap">
          <div className="shead">
            <h2>{CORRECTION_COUNT} things we said that turned out to be wrong.</h2>
            <span className="eyebrow">and how each one was caught</span>
          </div>
          <Rise as="p" className="note" style={{ marginTop: 10, maxWidth: "60ch" }}>
            Including one about this project&rsquo;s own first commit date, in the line a judge is
            most likely to check.
          </Rise>

          <details className="fold" style={{ marginTop: 16 }}>
            <summary>
              <span>Read eight of them, and how each was caught</span>
              <span className="hint">{CORRECTION_COUNT} in total</span>
            </summary>
            <div className="inner">
              {CORRECTIONS.map((c, i) => (
                <div
                  className="vrow"
                  key={c.claim}
                  style={i === 0 ? { borderTop: "none" } : undefined}
                >
                  <div className="vhead">
                    <span className="vstate retracted">wrong</span>
                    <div style={{ flex: 1 }}>
                      <div style={{ fontWeight: 500 }}>&ldquo;{c.claim}&rdquo;</div>
                      <div className="note" style={{ marginTop: 5 }}>
                        <strong>{c.verdict}</strong>
                      </div>
                      <p className="note" style={{ marginTop: 7, marginBottom: 0 }}>
                        {c.how}
                      </p>
                      <a
                        className="note"
                        href={spec(c.anchor)}
                        target="_blank"
                        rel="noreferrer"
                        style={{ display: "inline-block", marginTop: 7 }}
                      >
                        the write-up →
                      </a>
                    </div>
                  </div>
                </div>
              ))}
            </div>
          </details>
        </div>
      </section>

      {/* ── where the rest of it lives ────────────────────────────────────── */}
      <section className="band open" style={{ paddingBottom: 92 }}>
        <div className="wrap">
          <div className="shead">
            <h2>The rest is in the repository.</h2>
            <span className="eyebrow">not re-typed here</span>
          </div>
          <Rise as="p" className="note" style={{ marginTop: 12, maxWidth: "62ch" }}>
            Every address, every silicon transaction, both complete lifecycles, the test layers and
            the audit live in files that render on GitHub. A second copy on this page would be one
            more place for the same claim to go stale — which has happened to us once already, and
            is written up as{" "}
            <a
              href={spec("1635-first-commit-2026-11-14-wrong-and-it-was-in-the-line-judges-were-most-likely-to-check")}
              target="_blank"
              rel="noreferrer"
            >
              §16.35
            </a>
            .
          </Rise>

          <Rise className="chips" delay={80} style={{ justifyContent: "flex-start" }}>
            <a href={`${REPO}/blob/main/EVIDENCE.md`} target="_blank" rel="noreferrer">
              <span className="n">every transaction</span> EVIDENCE.md ↗
            </a>
            <a href={`${REPO}/blob/main/AUDIT.md`} target="_blank" rel="noreferrer">
              <span className="n">vulnerabilities</span> AUDIT.md ↗
            </a>
            <a href={spec()} target="_blank" rel="noreferrer">
              <span className="n">the design</span> ARCHITECTURE.md ↗
            </a>
            <a href={`${REPO}/blob/main/BUSINESS.md`} target="_blank" rel="noreferrer">
              <span className="n">who pays what</span> BUSINESS.md ↗
            </a>
            <a href={`${REPO}/blob/main/README.md`} target="_blank" rel="noreferrer">
              <span className="n">what is not done</span> README.md ↗
            </a>
          </Rise>

          <Rise as="p" className="note" delay={120} style={{ marginTop: 26, maxWidth: "62ch" }}>
            The whole thing cost <strong>{SPEND.total}</strong> — about {SPEND.usd}, and{" "}
            {SPEND.bem}, out of a {SPEND.float} float. Built {BUILT.from} → {BUILT.to}, reconciled
            against the two wallets&rsquo; live balances to the wei.
          </Rise>

          <Rise className="row" delay={160} style={{ marginTop: 26 }}>
            <Link className="btn" href="/orders">
              Go and take one
            </Link>
          </Rise>
        </div>
      </section>
    </>
  );
}
