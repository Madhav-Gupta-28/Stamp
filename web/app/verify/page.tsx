"use client";

import Link from "next/link";
import LiveChecks from "@/components/LiveChecks";
import Library from "@/components/Library";
import { Addr, Cast, Tx } from "@/components/bits";
import { Rise, SmoothScroll } from "@/components/Motion";
import {
  CEREBR, CIRCUIT_BEACON, DEPLOYER, FACTORY, LENS, LIBRARIES, MAKER, REPO,
  STAMP_CPU, STAMP_TRANSISTORS, TAKER, scanBlock, spec,
} from "@/lib/chain";
import { num } from "@/lib/format";
import {
  BUILT, CORRECTIONS, CORRECTION_COUNT, LIFECYCLES, LIMITS, MAINNET_SESSIONS,
  NOT_DONE, ONLY_MAINNET, SILICON, SPEND, TEST_LAYERS, VULNS,
} from "@/lib/facts";

/**
 * Verify.
 *
 * The page exists to be used against us, and it used to fail at that for a
 * silly reason: it was eleven bands of dense tables, so the fastest way to
 * disprove the project was buried under an archive nobody had asked for yet.
 *
 * Four claims now, each stated in a sentence, each with its evidence folded
 * underneath it. Nothing was deleted — every address, transaction, test layer,
 * vulnerability and correction that was here is still here, one click down.
 * A fold is the right shape for evidence: the claim is what a reader needs to
 * decide whether to care, and the table is what they need once they do.
 *
 * The order is deliberate. What re-checks itself in front of you comes first,
 * because it is the only thing on the page that cannot have been written in
 * advance. Everything this project got wrong comes last and is the longest
 * section, because a reader facing twenty claims cannot check them all — what
 * they are really deciding is whether we would say so when one turned out to be
 * false, and publishing the list is the only way to answer that.
 */
export default function Verify() {
  return (
    <>
      <SmoothScroll />

      {/* ── the fastest way to disprove it ────────────────────────────────── */}
      <section className="band open" style={{ paddingTop: 76, paddingBottom: 48 }}>
        <div className="wrap">
          <h1 className="claim" style={{ maxWidth: "16ch" }}>
            Try to disprove it.
          </h1>
          <p className="lede" style={{ marginTop: 20, maxWidth: "54ch" }}>
            Every number here was read from X Layer mainnet. Nothing below asks to be believed —
            run this and it will tell you if we are wrong.
          </p>
          <Cast
            cmd={
              `git clone ${REPO} && cd Stamp\n` +
              `./verify.sh            # 84 checks against live X Layer\n` +
              `./verify.sh --offline  # the local proofs alone, no RPC\n` +
              `./verify.sh --full     # adds the 437-processor census and TAP-02 conformance\n` +
              `forge test             # 357 tests\n` +
              `node tools/site_check.mjs   # drives this page's own script against the chain`
            }
          />
          <p className="note" style={{ marginTop: 14 }}>
            It exits non-zero on any divergence. Writing it falsified one of our own claims within
            the hour —{" "}
            <a
              href={spec("1620-a-nonexistent-chainlink-round-returns-160-bytes-of-zero-wrong-in-detail")}
              target="_blank"
              rel="noreferrer"
            >
              §16.20
            </a>
            .
          </p>

          <nav className="jump" aria-label="On this page">
            <a href="#now">13 checks running now</a>
            <a href="#chain">What is on chain</a>
            <a href="#tested">What we tested</a>
            <a href="#wrong">What we got wrong</a>
          </nav>
        </div>
      </section>

      {/* ── 1. what re-checks itself ──────────────────────────────────────── */}
      <section className="band" id="now">
        <div className="wrap">
          <div className="shead">
            <h2>Thirteen checks are running in your browser right now.</h2>
            <span className="eyebrow">live eth_calls · no backend</span>
          </div>
          <Rise as="p" className="note" style={{ marginTop: 14, maxWidth: "70ch" }}>
            Each states what it expects <em>before</em> it runs, so this page cannot decide what
            counts as a pass after seeing the answer. One that cannot reach a node says{" "}
            <strong>no answer</strong> rather than showing a tick. Every row hands you the{" "}
            <span className="mono">cast</span> command that made it.
          </Rise>
          <Rise delay={60} style={{ marginTop: 20 }}>
            <LiveChecks />
          </Rise>
        </div>
      </section>

      {/* ── 2. what exists ───────────────────────────────────────────────── */}
      <section className="band" id="chain">
        <div className="wrap">
          <div className="shead">
            <h2>All of it is on mainnet, and none of it is ours to change.</h2>
            <span className="eyebrow">chain 196</span>
          </div>
          <Rise as="p" className="note" style={{ marginTop: 14, maxWidth: "70ch" }}>
            Built {BUILT.from} → {BUILT.to}, with mainnet sessions on{" "}
            {MAINNET_SESSIONS.map((m, i) => (
              <span key={m.date}>
                {i > 0 ? " and " : ""}
                <strong>{m.date}</strong> ({m.txs} transactions)
              </span>
            ))}
            . Both dates are the chain&rsquo;s, read back from the blocks rather than from notes —
            an earlier version of this line was wrong by five days (
            <a
              href={spec("1635-first-commit-2026-11-14-wrong-and-it-was-in-the-line-judges-were-most-likely-to-check")}
              target="_blank"
              rel="noreferrer"
            >
              §16.35
            </a>
            ).
          </Rise>

          <Fold summary="Every address: the protocol, the silicon, the two wallets" hint="14 contracts">
            <div className="grid">
              <div className="panel">
                <h3 style={{ fontSize: 15 }}>The protocol</h3>
                <div className="wide" style={{ marginTop: 10 }}>
                  <table className="spec">
                    <tbody>
                      <tr><th>StampFactory</th><td><Addr a={FACTORY} /></td></tr>
                      <tr><th>SeriesDeployer</th><td><Addr a={DEPLOYER} /></td></tr>
                      <tr><th>StampLens</th><td><Addr a={LENS} /></td></tr>
                      {Object.entries(LIBRARIES).map(([k, v]) => (
                        <tr key={k}><th>library {k}</th><td><Addr a={v} /></td></tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              </div>
              <div className="panel">
                <h3 style={{ fontSize: 15 }}>The silicon</h3>
                <div className="wide" style={{ marginTop: 10 }}>
                  <table className="spec">
                    <tbody>
                      <tr><th>Stamp processor · CPU #436</th><td><Addr a={STAMP_CPU} /></td></tr>
                      <tr><th>Stamp transistors · mintPrice 0</th><td><Addr a={STAMP_TRANSISTORS} /></td></tr>
                      <tr><th>Cerebr&rsquo;s processor · circuit 16</th><td><Addr a={CEREBR} /></td></tr>
                      <tr><th>The renounced circuit beacon</th><td><Addr a={CIRCUIT_BEACON} /></td></tr>
                    </tbody>
                  </table>
                </div>
              </div>
              <div className="panel">
                <h3 style={{ fontSize: 15 }}>The two wallets</h3>
                <div className="wide" style={{ marginTop: 10 }}>
                  <table className="spec">
                    <tbody>
                      <tr><th>Maker</th><td><Addr a={MAKER} /></td></tr>
                      <tr><th>Taker</th><td><Addr a={TAKER} /></td></tr>
                    </tbody>
                  </table>
                </div>
                <p className="note" style={{ marginTop: 10 }}>
                  Both lifecycles ran between two distinct wallets, which is the part a
                  single-wallet demonstration cannot establish.
                </p>
              </div>
            </div>
          </Fold>

          <Fold summary="Our own silicon, transaction by transaction" hint="6 circuits · 609 transistors">
            <div className="wide">
              <table className="libtable">
                <thead>
                  <tr>
                    <th style={{ textAlign: "left" }}>What</th>
                    <th style={{ textAlign: "left" }}>Detail</th>
                    <th>Transaction</th>
                  </tr>
                </thead>
                <tbody>
                  {SILICON.map((r) => (
                    <tr key={r.tx}>
                      <td style={{ textAlign: "left" }}>{r.what}</td>
                      <td style={{ textAlign: "left" }} className="dim">{r.detail}</td>
                      <td><Tx h={r.tx} /></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <p className="note" style={{ marginTop: 14 }}>
              Circuit <strong>#2</strong> — the BTC collar,{" "}
              <span className="mono">min(x, 5,000,000)</span>, a $50,000.00 floor — is what series
              #2 and #3 settle against.
            </p>
          </Fold>

          <Fold
            summary="Composition cannot be used to make a big payoff look small"
            hint="circuits 3–5 · read live"
          >
            <p className="note" style={{ maxWidth: "74ch" }}>
              A composed circuit is built from references to circuits already on chain, so it burns{" "}
              <strong>no transistors</strong>. The half that belongs on a verification page is the
              other one: the chain still reports the <strong>fully resolved</strong> gate count.
              Both numbers are read live from <Addr a={STAMP_CPU} />.
            </p>
            <div style={{ marginTop: 16 }}>
              <Library />
            </div>
            <pre style={{ marginTop: 16 }}>
{`tapeout(composed, 48, 24)   ->  circuit #5
transistors burned                0      a reference burns nothing
BEM spent                         0      no mint was required
circuitInfo(5).gateCount        385      resolved through both references, not 0`}
            </pre>
          </Fold>

          <Fold summary="Two complete lifecycles, block by block" hint="deposit → trade → settle → burn">
            {LIFECYCLES.map((l) => (
              <div key={l.n} style={{ marginTop: 10, marginBottom: 26 }}>
                <h3 style={{ fontSize: 16 }}>
                  Series #{l.n} — <Addr a={l.series} />
                </h3>
                <p className="note" style={{ marginTop: 8 }}>{l.payoff}</p>
                <div className="wide" style={{ marginTop: 12 }}>
                  <table className="libtable">
                    <thead>
                      <tr>
                        <th>Block</th>
                        <th style={{ textAlign: "left" }}>Event</th>
                        <th>Transaction</th>
                      </tr>
                    </thead>
                    <tbody>
                      {l.events.map((e) => (
                        <tr key={`${e.block}-${e.event}`}>
                          <td style={{ textAlign: "left" }}>
                            <a href={scanBlock(e.block)} target="_blank" rel="noreferrer">
                              {num(e.block)}
                            </a>
                          </td>
                          <td style={{ textAlign: "left" }}>{e.event}</td>
                          <td>{e.tx ? <Tx h={e.tx} /> : <span className="dim">{e.note}</span>}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
                <pre style={{ marginTop: 14 }}>{l.settlement.join("\n")}</pre>
                <p className="note" style={{ marginTop: 10 }}>
                  <strong>Shows:</strong> {l.shows}
                </p>
              </div>
            ))}
            <p className="note">
              Series #2&rsquo;s <span className="mono">w</span> was{" "}
              <strong>identical to the fork rehearsal&rsquo;s, to the last digit</strong>, before
              any money moved — and the deployed lens reports that series&rsquo; netlist as
              byte-identical to the fixture in the repository. The bytes you can read in the repo
              are the bytes that settled.
            </p>
          </Fold>
        </div>
      </section>

      {/* ── 3. what was tested, and what it found ─────────────────────────── */}
      <section className="band" id="tested">
        <div className="wrap">
          <div className="shead">
            <h2>We audited it against its own specification, and it bit back.</h2>
            <span className="eyebrow">357 tests · 84 checks</span>
          </div>
          <Rise as="p" className="note" style={{ marginTop: 14, maxWidth: "70ch" }}>
            Every vulnerability below is pinned by a test that fails without the fix — including
            the two that were <strong>accepted rather than fixed</strong>, which are pinned so
            nobody closes them from the wrong end.
          </Rise>

          <Fold summary="What each layer of testing actually establishes" hint="6 layers">
            <div className="wide">
              <table className="libtable">
                <thead>
                  <tr>
                    <th style={{ textAlign: "left" }}>Layer</th>
                    <th style={{ textAlign: "left" }}>What it establishes</th>
                    <th style={{ textAlign: "left" }}>Size</th>
                  </tr>
                </thead>
                <tbody>
                  {TEST_LAYERS.map((l) => (
                    <tr key={l.layer}>
                      <td style={{ textAlign: "left" }}><strong>{l.layer}</strong></td>
                      <td style={{ textAlign: "left" }}>{l.establishes}</td>
                      <td style={{ textAlign: "left" }} className="dim">{l.size}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </Fold>

          <Fold summary="The findings only mainnet could have produced" hint={`${ONLY_MAINNET.length} of them`}>
            <p className="note">
              The best answer to &ldquo;why not just a testnet?&rdquo; is a list of things a fork
              could not have told us.
            </p>
            <div className="grid" style={{ marginTop: 16 }}>
              {ONLY_MAINNET.map((m) => (
                <div className="panel" key={m.finding}>
                  <h3 style={{ fontSize: 15 }}>{m.finding}</h3>
                  <p className="note" style={{ marginTop: 8 }}>{m.why}</p>
                  {m.anchor && (
                    <a className="note" href={spec(m.anchor)} target="_blank" rel="noreferrer">
                      the write-up →
                    </a>
                  )}
                </div>
              ))}
            </div>
          </Fold>

          <Fold summary="Vulnerabilities found, and what happened to each" hint={`${VULNS.length} · two audit passes`}>
            <div className="wide">
              <table className="libtable">
                <thead>
                  <tr>
                    <th style={{ textAlign: "left" }}>Severity</th>
                    <th style={{ textAlign: "left" }}>What</th>
                    <th style={{ textAlign: "left" }}>Outcome</th>
                    <th style={{ textAlign: "left" }}>Pinned by</th>
                  </tr>
                </thead>
                <tbody>
                  {VULNS.map((v) => (
                    <tr key={v.what}>
                      <td style={{ textAlign: "left" }}>
                        <span className={v.severity === "Medium" ? "bad" : "dim"}>{v.severity}</span>
                      </td>
                      <td style={{ textAlign: "left" }}>
                        <strong>{v.what}</strong>
                        <div className="note" style={{ marginTop: 4 }}>{v.detail}</div>
                      </td>
                      <td style={{ textAlign: "left" }}>{v.fix}</td>
                      <td style={{ textAlign: "left" }} className="mono dim">{v.pin}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <div className="row" style={{ marginTop: 18 }}>
              <a className="btn ghost sm" href={`${REPO}/blob/main/AUDIT.md`} target="_blank" rel="noreferrer">
                The full audit report
              </a>
            </div>
          </Fold>
        </div>
      </section>

      {/* ── 4. what is wrong with it ──────────────────────────────────────── */}
      <section className="band" id="wrong">
        <div className="wrap">
          <div className="shead">
            <h2>{CORRECTION_COUNT} things we said that turned out to be wrong.</h2>
            <span className="eyebrow">and how each one was caught</span>
          </div>
          <Rise as="p" className="note" style={{ marginTop: 14, maxWidth: "70ch" }}>
            Including one about this project&rsquo;s own first commit date, in the line a judge is
            most likely to check. A reader facing twenty claims cannot check them all — so what
            they are really deciding is whether we would say so when one turned out to be false.
            Eight are below; the rest are in{" "}
            <a
              href={spec("16-corrections--claims-that-were-wrong-and-how-they-were-caught")}
              target="_blank"
              rel="noreferrer"
            >
              ARCHITECTURE.md §16
            </a>
            .
          </Rise>

          <div style={{ marginTop: 20 }}>
            {CORRECTIONS.map((c) => (
              <div className="vrow" key={c.claim}>
                <div className="vhead">
                  <span className="vstate retracted">wrong</span>
                  <div style={{ flex: 1 }}>
                    <div style={{ fontWeight: 500 }}>&ldquo;{c.claim}&rdquo;</div>
                    <div className="note" style={{ marginTop: 5 }}>
                      <strong>{c.verdict}</strong>
                    </div>
                    <p className="note" style={{ marginTop: 7, marginBottom: 0 }}>{c.how}</p>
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

          <Fold summary="And the limits we have not solved" hint={`${LIMITS.length} · stated rather than hidden`}>
            {LIMITS.map((l, i) => (
              <div className="vrow" key={l.limit} style={i === 0 ? { borderTop: "none" } : undefined}>
                <div className="vhead">
                  <span className="vstate ordinal">{i + 1}</span>
                  <div style={{ flex: 1 }}>
                    <div style={{ fontWeight: 500 }}>{l.limit}</div>
                    <p className="note" style={{ marginTop: 6, marginBottom: 0 }}>{l.detail}</p>
                    <p className="note" style={{ marginTop: 6, marginBottom: 0 }}>
                      <span className="dim">status</span> — {l.status}
                    </p>
                  </div>
                </div>
              </div>
            ))}
          </Fold>
        </div>
      </section>

      {/* ── what it cost, and what is left ────────────────────────────────── */}
      <section className="band open" style={{ paddingBottom: 96 }}>
        <div className="wrap">
          <div className="shead">
            <h2>
              The whole thing cost {SPEND.total} — about {SPEND.usd}.
            </h2>
            <span className="eyebrow">reconciled to the wei</span>
          </div>
          <Rise as="p" className="note" style={{ marginTop: 14, maxWidth: "70ch" }}>
            And {SPEND.bem}, out of a {SPEND.float} float. Read from the two wallets&rsquo; live
            balances, so it cannot drift from them without <span className="mono">verify.sh</span>{" "}
            noticing — an earlier version was stale by 0.000164 OKB because the standing offer
            spent real gas after the reconciliation was taken, which is why the subtraction is
            shown rather than the answer.
          </Rise>

          <Fold summary="Every line of it, and the reconciliation" hint={SPEND.total}>
            <div className="wide">
              <table className="libtable">
                <tbody>
                  {SPEND.lines.map(([what, cost]) => (
                    <tr key={what}>
                      <td style={{ textAlign: "left" }}>{what}</td>
                      <td>{cost}</td>
                    </tr>
                  ))}
                  <tr className="hero">
                    <td style={{ textAlign: "left" }}>Total</td>
                    <td>{SPEND.total} ≈ {SPEND.usd}, and {SPEND.bem}</td>
                  </tr>
                </tbody>
              </table>
            </div>
            <pre style={{ marginTop: 16 }}>{SPEND.reconciliation.join("\n")}</pre>
          </Fold>

          <Fold summary={`What is not done, as of ${BUILT.to}`} hint={`${NOT_DONE.length} open`}>
            <ul className="note" style={{ margin: 0, lineHeight: 1.9 }}>
              {NOT_DONE.map((n) => (
                <li key={n}>{n}</li>
              ))}
            </ul>
          </Fold>

          <div className="row" style={{ marginTop: 32 }}>
            <Link className="btn" href="/app">
              Go and take one
            </Link>
            <a className="btn ghost" href={spec()} target="_blank" rel="noreferrer">
              The specification
            </a>
            <a className="btn ghost" href={`${REPO}/blob/main/EVIDENCE.md`} target="_blank" rel="noreferrer">
              EVIDENCE.md
            </a>
          </div>
        </div>
      </section>
    </>
  );
}

/**
 * A claim with its evidence folded under it.
 *
 * Deliberately a real `<details>` rather than state and a conditional. It works
 * before hydration, it is keyboard-operable and announced correctly with no
 * ARIA from us, the browser's own find-in-page opens it, and it prints open.
 * Every one of those is something a hand-rolled disclosure gets wrong.
 */
function Fold({
  summary,
  hint,
  children,
}: {
  summary: string;
  hint?: string;
  children: React.ReactNode;
}) {
  return (
    <details className="fold">
      <summary>
        <span>{summary}</span>
        {hint && <span className="hint">{hint}</span>}
      </summary>
      <div className="inner">{children}</div>
    </details>
  );
}
