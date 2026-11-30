"use client";

import { useParams } from "next/navigation";
import Link from "next/link";
import SpecTables from "@/components/SpecTables";
import ScaleCheck from "@/components/ScaleCheck";
import Multiplier from "@/components/Multiplier";
import PayoffTable from "@/components/PayoffTable";
import { Addr, Cast, Tx } from "@/components/bits";
import { Rise, SmoothScroll } from "@/components/Motion";
import { KNOWN_SERIES, LENS, MAKER, NVDA_ATTESTOR, WNVDAX, scanBlock, spec } from "@/lib/chain";
import { fmtW, fromUnits, num, pct, phaseName } from "@/lib/format";
import { LIFECYCLES, STANDING_OFFER } from "@/lib/facts";
import { useCurve, useSeries } from "@/lib/useStamp";

/**
 * One instrument.
 *
 * The page used to open with three dense tables and four paragraphs of
 * caveat before anything a person could read at a glance. It now opens with
 * the six figures somebody deciding about this order actually wants — what
 * computes it, how big it is, where it got to — and then the picture. The
 * tables are still here, complete, folded under the claim they support.
 *
 * The event history cannot be recovered in a browser: X Layer's public nodes
 * cap `eth_getLogs` at 100 blocks and these events are tens of thousands of
 * blocks back. So it comes from lib/facts.ts, transcribed from EVIDENCE.md,
 * and the page says so in one clause rather than a paragraph. Every other
 * figure here was read live.
 */
export default function SeriesView() {
  const params = useParams<{ series: string }>();
  const addr = (params?.series ?? "").toLowerCase();
  const { data: series, isLoading } = useSeries();
  const s = series?.find((x) => x.addr.toLowerCase() === addr);
  const curve = useCurve(s);

  const known = KNOWN_SERIES.find((k) => k.addr.toLowerCase() === addr);
  const life = LIFECYCLES.find((l) => l.series.toLowerCase() === addr);
  const isStanding = STANDING_OFFER.series.toLowerCase() === addr;

  if (!s) {
    return (
      <section className="band open" style={{ paddingTop: 60 }}>
        <div className="wrap">
          <h1 className="claim sm">{isLoading ? "Reading the factory…" : "No such instrument"}</h1>
          {!isLoading && (
            <p className="note" style={{ marginTop: 14 }}>
              The factory does not list{" "}
              <span className="mono">{params?.series ?? "that address"}</span>. Instruments are
              enumerated from the chain, so either the address is wrong or it was not created by
              this factory.
            </p>
          )}
          <div className="row" style={{ marginTop: 20 }}>
            <Link className="btn ghost" href="/orders">
              All orders
            </Link>
          </div>
        </div>
      </section>
    );
  }

  const t = s.terms;
  const h = s.health;
  const c = s.circuit;
  const open = h?.phase === 0;

  return (
    <>
      <SmoothScroll />

      {/* ── what it is, at a glance ───────────────────────────────────────── */}
      <section className="band tight open" style={{ paddingTop: 44, paddingBottom: 12 }}>
        <div className="wrap">
          <div className="shead" style={{ borderBottom: "none", paddingBottom: 0 }}>
            <div>
              <p className="eyebrow">instrument</p>
              <h1 className="claim sm" style={{ marginTop: 8 }}>
                Series #{s.index}
                {known && <span className="dim"> — {known.title}</span>}
              </h1>
            </div>
            <span className={`chip ${open ? "live" : ""}`}>
              <span className="dot" />
              {h ? phaseName(h.phase) : "unread"}
            </span>
          </div>

          <p className="note" style={{ marginTop: 14 }}>
            <Addr a={s.addr} full />
          </p>

          {/* Six figures, not three tables. This is what somebody deciding
              about an order looks for first; the tables answer the questions
              they ask second. */}
          <div className="tiles" style={{ marginTop: 22 }}>
            <Fact k="circuit" v={`#${String(t?.circuitId ?? "?")}`} sub={c ? `${num(c.nGates)} gates` : undefined} />
            <Fact k="netlist" v={c ? `${num(c.netlistBytes)} B` : "—"} sub={c ? `${c.nIn} in · ${c.nOut} out` : undefined} />
            <Fact
              k="collateral"
              v={t?.collateralSymbol ?? "—"}
              sub={
                t && t.collateral.toLowerCase() === WNVDAX.toLowerCase()
                  ? "real wrapped NVIDIA"
                  : "openly mintable"
              }
            />
            {h?.phase === 1 ? (
              <>
                <Fact k="settled at w" v={fmtW(h.w).slice(0, 10)} mono />
                <Fact k="the floor got" v={pct(h.w)} tone="floor" />
                <Fact k="the upside got" v={pct(10n ** 18n - h.w)} tone="up" />
              </>
            ) : (
              <>
                <Fact k="legs minted" v={h && t ? num(h.juniorSupply / (s.claimScale ?? 1n)) : "—"} />
                <Fact k="held in vault" v={h && t ? fromUnits(h.collateralHeld, t.decimals) : "—"} sub={t?.collateralSymbol} />
                <Fact k="can pay what it owes" v={h?.solvent ? "yes" : "—"} tone={h?.solvent ? "good" : undefined} />
              </>
            )}
          </div>

          {/* The series is named in the link. A desk that quotes a different
              instrument than the page the reader clicked "Buy the upside" on is
              the defect `?series=` exists to close -- it used to send every
              reader to whichever series was newest. */}
          <div className="row" style={{ marginTop: 22 }}>
            {open && (
              <Link className="btn" href={`/app?series=${s.addr}#desk`}>
                Buy the upside
              </Link>
            )}
            <Link className="btn ghost" href="/app">
              Price it yourself
            </Link>
            <Link className="btn ghost" href="/orders">
              All orders
            </Link>
          </div>
        </div>
      </section>

      {/* ── has anything happened to the collateral? ──────────────────────── */}
      {h && h.phase === 0 && h.collateralHeld !== h.seniorSupply && (
        <section className="band tight">
          <div className="wrap">
            <div className="err">
              <strong>The vault holds more collateral than it has claims against it.</strong>{" "}
              {t ? fromUnits(h.collateralHeld, t.decimals) : "—"} held against{" "}
              {t ? fromUnits(h.seniorSupply, t.decimals) : "—"} of claims. On a tokenised equity
              the usual cause is a <strong>corporate action</strong> — a split mints new tokens to
              every holder, and this vault is a holder, so its balance moves while the claims
              against it cannot. The strike in the circuit is denominated in the old price. Read
              the terms before trading this.
            </div>
          </div>
        </section>
      )}

      {/* ── the picture ───────────────────────────────────────────────────── */}
      <section className="band" style={{ paddingTop: 30 }}>
        <div className="wrap">
          <div className="shead">
            <h2>What it pays</h2>
            <span className="eyebrow">every row is TapeOut&rsquo;s interpreter answering</span>
          </div>
          <Rise style={{ marginTop: 18 }}>
            <PayoffTable curve={curve.data} />
          </Rise>
        </div>
      </section>

      {/* ── whose oracle is this? ─────────────────────────────────────────── */}
      {/* The contract says it in `description()`. Saying it only there would put the
          disclosure where nobody reads and leave the page silent about the one thing a
          buyer most needs to know. */}
      {s.sources.some((x) => x.feed.toLowerCase() === NVDA_ATTESTOR.toLowerCase()) && (
        <section className="band tight">
          <div className="wrap">
            <div className="err">
              <strong>This instrument&rsquo;s price comes from an oracle we operate.</strong> Not
              Chainlink, and not decentralised &mdash; the contract names itself that way on
              chain. Every third-party equity price on X Layer is paywalled or absent; we tried
              eight routes and measured each one.{" "}
              <Link href="/proof#oracle">See all eight</Link>. It has no owner, no pause and an
              immutable publisher, and the key can choose which prices exist but not which one
              settles &mdash; anyone may replace a settlement with a reading closer to the
              declared instant. Series #1&ndash;#3 need no trust in us; this one does, and it is
              in its terms digest, hence in its address, before you trade.
            </div>
          </div>
        </section>
      )}

      {/* ── what the circuit is actually handed ───────────────────────────── */}
      {s.sources.length > 0 && (
        <section className="band tight">
          <div className="wrap">
            <div className="shead">
              <h2>What the circuit is actually handed</h2>
              <span className="eyebrow">§14 item 16 · the exponent</span>
            </div>
            <Rise style={{ marginTop: 18 }}>
              <ScaleCheck s={s} />
              <Multiplier s={s} />
            </Rise>
          </div>
        </section>
      )}

      {/* ── the detail, folded ────────────────────────────────────────────── */}
      <section className="band tight">
        <div className="wrap">
          <details className="fold">
            <summary>
              <span>Everything the chain says about it</span>
              <span className="hint">terms · payoff · state</span>
            </summary>
            <div className="inner">
              <SpecTables s={s} />
            </div>
          </details>

          {isStanding && (
            <details className="fold">
              <summary>
                <span>The author fee, visible on this series and nowhere else</span>
                <span className="hint">capped at 0.50%</span>
              </summary>
              <div className="inner">
                <pre>{STANDING_OFFER.fee.join("\n")}</pre>
                <p className="note" style={{ marginTop: 14 }}>
                  Unchangeable, and paid to whoever holds the circuit&rsquo;s NFT.{" "}
                  <strong>We hold circuit 2, so on this series the fee returns to us.</strong> The
                  claim is that the path runs unprivileged — on an instrument somebody else taped
                  out, the identical path pays them, with no agreement and no way for us to
                  interfere. Maker <Addr a={MAKER} />, observed at {STANDING_OFFER.observeAt}.
                </p>
              </div>
            </details>
          )}

          {life && (
            <details className="fold">
              <summary>
                <span>What happened, event by event</span>
                <span className="hint">{life.events.length} transactions</span>
              </summary>
              <div className="inner">
                <div className="wide">
                  <table className="libtable">
                    <thead>
                      <tr>
                        <th>Block</th>
                        <th style={{ textAlign: "left" }}>Event</th>
                        <th>Transaction</th>
                      </tr>
                    </thead>
                    <tbody>
                      {life.events.map((e) => (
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
                <pre style={{ marginTop: 16 }}>{life.settlement.join("\n")}</pre>
                <p className="note" style={{ marginTop: 12 }}>
                  Transcribed from EVIDENCE.md, not read in your browser — X Layer&rsquo;s public
                  nodes cap <span className="mono">eth_getLogs</span> at 100 blocks. The one unit
                  left behind is the predicted dust, and there is no sweep because a sweep would be
                  a privileged withdrawal.{" "}
                  <a
                    href={spec("83-rounding-has-exactly-one-safe-direction")}
                    target="_blank"
                    rel="noreferrer"
                  >
                    §8.3
                  </a>
                </p>
              </div>
            </details>
          )}
        </div>
      </section>

      {/* ── read it yourself ──────────────────────────────────────────────── */}
      <section className="band open" style={{ paddingBottom: 88 }}>
        <div className="wrap">
          <div className="shead">
            <h2>Read it yourself</h2>
            <span className="eyebrow">no wallet, no clone</span>
          </div>
          <div style={{ marginTop: 18 }}>
            <Cast
              cmd={
                `S=${s.addr}\n` +
                `R=--rpc-url\\ https://xlayerrpc.okx.com\n\n` +
                `cast call ${LENS} 'terms(address)'   $S $R\n` +
                `cast call ${LENS} 'health(address)'  $S $R\n` +
                `cast call ${LENS} 'circuit(address)' $S $R\n` +
                `cast call ${LENS} 'netlist(address)' $S $R\n` +
                `cast call ${LENS} \\\n` +
                `  'payoffCurve(address,uint256,uint256,uint256)(uint256[],uint256[],uint8[])' \\\n` +
                `  $S 4000000 8000000 33 $R`
              }
            />
          </div>
        </div>
      </section>
    </>
  );
}

/** One figure with its label. An em dash is a value the chain did not answer for. */
function Fact({
  k,
  v,
  sub,
  mono,
  tone,
}: {
  k: string;
  v: string;
  sub?: string;
  mono?: boolean;
  tone?: "floor" | "up" | "good";
}) {
  return (
    <div
      style={{
        background: "var(--card)",
        border: "1px solid var(--rule)",
        borderRadius: 8,
        padding: "14px 16px",
      }}
    >
      <span className="k">{k}</span>
      <div
        className={`v ${tone === "floor" ? "floor" : tone === "up" ? "up" : tone === "good" ? "good" : ""}`}
        style={{ fontSize: mono ? 17 : 21, marginTop: 4 }}
      >
        {v}
      </div>
      {sub && (
        <div className="note" style={{ fontSize: 12, marginTop: 3 }}>
          {sub}
        </div>
      )}
    </div>
  );
}
