"use client";

import Link from "next/link";
import LiveChecks from "@/components/LiveChecks";
import { Addr, Cast, Tx } from "@/components/bits";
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
 * The page exists to be used against us. Its order is deliberate: the fastest
 * way to disprove the project comes first, then the things that re-check
 * themselves in front of the reader, then the archive, then — at length — every
 * claim this project has got wrong.
 *
 * That last section is not humility for its own sake. A reader facing twenty
 * claims cannot check them all, so what they are really deciding is whether the
 * people making them would say so when one turned out to be false. Publishing
 * the list is the only way to answer that question, and it is cheap for us and
 * expensive to fake.
 */
export default function Verify() {
  return (
    <>
      <section className="band open" style={{ paddingTop: 72, paddingBottom: 36 }}>
        <div className="wrap">
          <h1 className="claim" style={{ maxWidth: "20ch" }}>
            Try to disprove it.
          </h1>
          <p className="lede" style={{ marginTop: 20 }}>
            Every number in this project was read from X Layer mainnet, and every claim is pinned
            to a transaction, a named test or a check in a script you can run. Nothing below asks
            to be believed.
          </p>
          <Cast
            cmd={
              `git clone ${REPO} && cd stamp\n` +
              `./verify.sh            # 84 checks against live X Layer\n` +
              `./verify.sh --offline  # the local proofs alone, no RPC\n` +
              `./verify.sh --full     # adds the 437-processor census and TAP-02 conformance\n` +
              `forge test             # 357 tests\n` +
              `node tools/site_check.mjs   # drives the front end's own script against the chain`
            }
          />
          <p className="note" style={{ marginTop: 14 }}>
            It exits non-zero on any divergence, so the claims in the specification are assertions
            rather than prose. Writing it falsified one of our own claims within the hour —{" "}
            <a href={spec("1620-a-nonexistent-chainlink-round-returns-160-bytes-of-zero-wrong-in-detail")}
               target="_blank" rel="noreferrer">
              §16.20
            </a>
            .
          </p>
        </div>
      </section>

      {/* ── live checks ───────────────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>Thirteen of them run in your browser, now</h2>
            <span className="eyebrow">live eth_calls · no backend</span>
          </div>
          <p className="note" style={{ marginTop: 14 }}>
            Each one states what it expects <em>before</em> it runs, so this page cannot decide
            what counts as a pass after seeing the answer. A check that cannot reach a node reports{" "}
            <strong>no answer</strong> rather than a tick — three states, never two, because an
            unreachable endpoint is not evidence about the protocol. Every row will hand you the{" "}
            <span className="mono">cast</span> command that made it, and if the two disagree, we
            are wrong.
          </p>
          <div style={{ marginTop: 20 }}>
            <LiveChecks />
          </div>
        </div>
      </section>

      {/* ── the address book ──────────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>What exists on mainnet</h2>
            <span className="eyebrow">chain 196</span>
          </div>
          <p className="note" style={{ marginTop: 14 }}>
            Built {BUILT.from} → {BUILT.to}, with mainnet sessions on{" "}
            {MAINNET_SESSIONS.map((m, i) => (
              <span key={m.date}>
                {i > 0 ? " and " : ""}
                <strong>{m.date}</strong> ({m.txs} transactions)
              </span>
            ))}
            . Both dates are the chain&rsquo;s, read back from the blocks below rather than from
            notes — an earlier version of this claim was wrong by five days and it was the line a
            judge is most likely to check (
            <a href={spec("1635-first-commit-2026-11-14-wrong-and-it-was-in-the-line-judges-were-most-likely-to-check")}
               target="_blank" rel="noreferrer">
              §16.35
            </a>
            ).
          </p>

          <div className="grid" style={{ marginTop: 20 }}>
            <div className="panel">
              <h3 style={{ fontSize: 16 }}>The protocol</h3>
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
              <h3 style={{ fontSize: 16 }}>The silicon</h3>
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
              <h3 style={{ fontSize: 16 }}>The two wallets</h3>
              <div className="wide" style={{ marginTop: 10 }}>
                <table className="spec">
                  <tbody>
                    <tr><th>Maker</th><td><Addr a={MAKER} /></td></tr>
                    <tr><th>Taker</th><td><Addr a={TAKER} /></td></tr>
                  </tbody>
                </table>
              </div>
              <p className="note" style={{ marginTop: 10 }}>
                Both lifecycles ran between two distinct wallets, which is the part a single-wallet
                demonstration cannot establish.
              </p>
            </div>
          </div>
        </div>
      </section>

      {/* ── the silicon transactions ──────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>Our own silicon, transaction by transaction</h2>
            <span className="eyebrow">6 circuits · 609 transistors</span>
          </div>
          <div className="wide" style={{ marginTop: 18 }}>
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
            <span className="mono">min(x, 5,000,000)</span>, a $50,000.00 floor — is on the same
            processor and is what series #2 and #3 settle against.
          </p>
        </div>
      </section>

      {/* ── the lifecycles ────────────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>The two lifecycles</h2>
            <span className="eyebrow">end to end, on mainnet</span>
          </div>
          {LIFECYCLES.map((l) => (
            <div key={l.n} style={{ marginTop: 24 }}>
              <h3 style={{ fontSize: 17 }}>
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
          <p className="note" style={{ marginTop: 20 }}>
            Series #2&rsquo;s <span className="mono">w</span> was{" "}
            <strong>identical to the fork rehearsal&rsquo;s, to the last digit</strong>, before any
            money moved. The deployed lens also reports that series&rsquo; netlist as
            byte-identical to the fixture in the repository, behind the same interpreter whose
            beacon has had its ownership renounced — so the bytes you can read in the repo are the
            bytes that settled, evaluated by something nobody can swap.
          </p>
        </div>
      </section>

      {/* ── what was tested ───────────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>What was tested, and how</h2>
            <span className="eyebrow">357 tests · 84 checks</span>
          </div>
          <div className="wide" style={{ marginTop: 18 }}>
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
                    <td style={{ textAlign: "left" }}>
                      <strong>{l.layer}</strong>
                    </td>
                    <td style={{ textAlign: "left" }}>{l.establishes}</td>
                    <td style={{ textAlign: "left" }} className="dim">{l.size}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>

          <h3 style={{ fontSize: 17, marginTop: 30 }}>The things only mainnet could establish</h3>
          <p className="note" style={{ marginTop: 8 }}>
            The best answer to &ldquo;why not just a testnet?&rdquo; is a list of findings a fork
            could not have produced.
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
        </div>
      </section>

      {/* ── vulnerabilities ───────────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>Vulnerabilities found, and what happened to them</h2>
            <span className="eyebrow">two audit passes</span>
          </div>
          <p className="note" style={{ marginTop: 14 }}>
            Found by auditing this code against its own specification. Each one is pinned by a test
            that fails without the fix — including the two that were{" "}
            <strong>accepted rather than fixed</strong>, which are pinned so that nobody closes
            them from the wrong end.
          </p>
          <div className="wide" style={{ marginTop: 18 }}>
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
            <a className="btn ghost sm" href={`${REPO}/blob/master/AUDIT.md`} target="_blank" rel="noreferrer">
              The full audit report
            </a>
          </div>
        </div>
      </section>

      {/* ── limits ────────────────────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>Known limits</h2>
            <span className="eyebrow">stated rather than hidden</span>
          </div>
          <div style={{ marginTop: 18 }}>
            {LIMITS.map((l, i) => (
              <div className="vrow" key={l.limit}>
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
          </div>
        </div>
      </section>

      {/* ── corrections ───────────────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>{CORRECTION_COUNT} claims this project got wrong</h2>
            <span className="eyebrow">and how each was caught</span>
          </div>
          <p className="note" style={{ marginTop: 14 }}>
            A reader facing twenty claims cannot check them all, so what they are really deciding
            is whether we would say so when one turned out to be false. Here are eight of them; the
            rest, with the reasoning and the measurements, are in{" "}
            <a href={spec("16-corrections--claims-that-were-wrong-and-how-they-were-caught")}
               target="_blank" rel="noreferrer">
              ARCHITECTURE.md §16
            </a>
            .
          </p>
          <div style={{ marginTop: 20 }}>
            {CORRECTIONS.map((c) => (
              <div className="vrow" key={c.claim}>
                <div className="vhead">
                  <span className="vstate retracted">wrong</span>
                  <div style={{ flex: 1 }}>
                    <div style={{ fontWeight: 500 }}>
                      &ldquo;{c.claim}&rdquo;
                    </div>
                    <div className="note" style={{ marginTop: 5 }}>
                      <strong>{c.verdict}</strong>
                    </div>
                    <p className="note" style={{ marginTop: 7, marginBottom: 0 }}>{c.how}</p>
                    <a className="note" href={spec(c.anchor)} target="_blank" rel="noreferrer"
                       style={{ display: "inline-block", marginTop: 7 }}>
                      the write-up →
                    </a>
                  </div>
                </div>
              </div>
            ))}
          </div>
        </div>
      </section>

      {/* ── cost ──────────────────────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>What it cost</h2>
            <span className="eyebrow">reconciled to the wei</span>
          </div>
          <div className="wide" style={{ marginTop: 18 }}>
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
                  <td>
                    {SPEND.total} ≈ {SPEND.usd}, and {SPEND.bem}
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
          <pre style={{ marginTop: 16 }}>{SPEND.reconciliation.join("\n")}</pre>
          <p className="note" style={{ marginTop: 14 }}>
            Read from the two wallets&rsquo; live balances, so it cannot drift from them without{" "}
            <span className="mono">verify.sh</span> noticing. An earlier version of this figure was
            stale by 0.000164 OKB because the standing offer spent real gas after the
            reconciliation was taken — which is why the subtraction is shown rather than the
            answer.
          </p>
        </div>
      </section>

      {/* ── not done ──────────────────────────────────────────────────────────── */}
      <section className="band open">
        <div className="wrap">
          <div className="shead">
            <h2>What is not done</h2>
            <span className="eyebrow">as of {BUILT.to}</span>
          </div>
          <ul className="note" style={{ marginTop: 14, lineHeight: 1.9 }}>
            {NOT_DONE.map((n) => (
              <li key={n}>{n}</li>
            ))}
          </ul>
          <div className="row" style={{ marginTop: 24 }}>
            <Link className="btn" href="/app">
              Go and take one
            </Link>
            <a className="btn ghost" href={spec()} target="_blank" rel="noreferrer">
              The specification
            </a>
            <a className="btn ghost" href={`${REPO}/blob/master/EVIDENCE.md`} target="_blank" rel="noreferrer">
              EVIDENCE.md
            </a>
          </div>
        </div>
      </section>
    </>
  );
}
