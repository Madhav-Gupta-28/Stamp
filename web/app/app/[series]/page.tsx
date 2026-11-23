"use client";

import { useParams } from "next/navigation";
import Link from "next/link";
import SpecTables from "@/components/SpecTables";
import CurveChart from "@/components/Curve";
import { Addr, Cast, Tx } from "@/components/bits";
import { KNOWN_SERIES, LENS, MAKER, TAKER, scanBlock, spec } from "@/lib/chain";
import { fromUnits, num, phaseName } from "@/lib/format";
import { LIFECYCLES, STANDING_OFFER } from "@/lib/facts";
import { useCurve, useSeries } from "@/lib/useStamp";

/**
 * One instrument, in full.
 *
 * Everything the chain will say about it, plus the event history — which cannot
 * be recovered in a browser, because X Layer's public nodes cap `eth_getLogs`
 * at 100 blocks and these events are tens of thousands of blocks back. So the
 * history comes from lib/facts.ts, transcribed from EVIDENCE.md, and the page
 * says so rather than implying it was read live. Every other figure here *was*
 * read live.
 */
export default function SeriesPage() {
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
          <h1 className="claim sm">
            {isLoading ? "Reading the factory…" : "No such instrument"}
          </h1>
          {!isLoading && (
            <p className="note" style={{ marginTop: 14 }}>
              The factory does not list{" "}
              <span className="mono">{params?.series ?? "that address"}</span>. Instruments are
              enumerated from the chain, so either the address is wrong or it was not created by
              this factory.
            </p>
          )}
          <div className="row" style={{ marginTop: 20 }}>
            <Link className="btn ghost" href="/app">
              All instruments
            </Link>
          </div>
        </div>
      </section>
    );
  }

  const t = s.terms;
  const h = s.health;
  const open = h?.phase === 0;

  return (
    <>
      <section className="band tight open" style={{ paddingTop: 36 }}>
        <div className="wrap">
          <div className="shead" style={{ borderBottom: "none" }}>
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
          {known && (
            <p className="lede" style={{ marginTop: 16, maxWidth: "66ch" }}>
              {known.blurb}
            </p>
          )}
          <p className="note" style={{ marginTop: 14 }}>
            <Addr a={s.addr} full /> · deployed by CREATE2 from the factory, so its address is a
            function of its terms. An instrument with a different fee, window or exponent is a
            different instrument at a different address.
          </p>
          <div className="row" style={{ marginTop: 18 }}>
            {open && (
              <Link className="btn" href="/app#desk">
                Take some of it
              </Link>
            )}
            <Link className="btn ghost" href="/app#try">
              Price it
            </Link>
            <Link className="btn ghost" href="/app">
              All instruments
            </Link>
          </div>
        </div>
      </section>

      {/* ── the curve ─────────────────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>The payoff</h2>
            <span className="eyebrow">evaluated by TapeOut&rsquo;s interpreter</span>
          </div>
          <div style={{ marginTop: 18 }}>
            <CurveChart curve={curve.data} label={`Payoff curve for series #${s.index}`} />
          </div>
        </div>
      </section>

      {/* ── the spec tables ───────────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>Everything the chain says about it</h2>
            <span className="eyebrow">read live</span>
          </div>
          <div style={{ marginTop: 18 }}>
            <SpecTables s={s} />
          </div>
        </div>
      </section>

      {/* ── the standing offer ────────────────────────────────────────────────── */}
      {isStanding && (
        <section className="band">
          <div className="wrap">
            <div className="shead">
              <h2>The author fee, visible here and nowhere else</h2>
              <span className="eyebrow">series 1 and 2 set it to zero</span>
            </div>
            <pre style={{ marginTop: 16 }}>{STANDING_OFFER.fee.join("\n")}</pre>
            <p className="note" style={{ marginTop: 14 }}>
              Capped at 0.50% in code, unchangeable, and paid to whoever holds the circuit&rsquo;s
              NFT. <strong>Disclosed plainly: we hold circuit 2, so on this series the fee returns
              to us.</strong> The claim is that the path runs unprivileged — on an instrument
              somebody else taped out, the identical path pays them instead, with no agreement, no
              invoice and no ability for us to interfere.
            </p>
            <div className="checks" style={{ marginTop: 18 }}>
              <a href={`https://www.okx.com/web3/explorer/xlayer/tx/${STANDING_OFFER.createTx}`}
                 target="_blank" rel="noreferrer">
                <span className="k">Created</span>
                <span className="v">the series</span>
              </a>
              <a href={`https://www.okx.com/web3/explorer/xlayer/tx/${STANDING_OFFER.openTx}`}
                 target="_blank" rel="noreferrer">
                <span className="k">Opened</span>
                <span className="v">the standing offer</span>
              </a>
              <div>
                <span className="k">Observe at</span>
                <span className="v">{STANDING_OFFER.observeAt}</span>
              </div>
              <div>
                <span className="k">Maker</span>
                <span className="v">
                  <Addr a={MAKER} />
                </span>
              </div>
            </div>
            <p className="note" style={{ marginTop: 14 }}>
              The observation instant is deliberately far out, so trading stays open long past
              judging. Series 1 and 2 are finished lifecycles: they prove the mechanism and prove
              nothing to somebody who arrives today. This one exists only to stay open.
            </p>
          </div>
        </section>
      )}

      {/* ── the lifecycle ─────────────────────────────────────────────────────── */}
      {life && (
        <section className="band">
          <div className="wrap">
            <div className="shead">
              <h2>What happened, event by event</h2>
              <span className="eyebrow">recovered from the series&rsquo; own logs</span>
            </div>
            <p className="note" style={{ marginTop: 14 }}>
              Two separate wallets: the maker <Addr a={MAKER} /> and the taker <Addr a={TAKER} />.
              These rows are transcribed from{" "}
              <a href="https://github.com/Madhav-Gupta-28/stamp/blob/master/EVIDENCE.md"
                 target="_blank" rel="noreferrer">
                EVIDENCE.md
              </a>{" "}
              rather than read in your browser, because X Layer&rsquo;s public nodes cap{" "}
              <span className="mono">eth_getLogs</span> at 100 blocks and these are tens of
              thousands of blocks back. Every hash is clickable.
            </p>
            <div className="wide" style={{ marginTop: 18 }}>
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
                      <td>
                        {e.tx ? <Tx h={e.tx} /> : <span className="dim">{e.note}</span>}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <pre style={{ marginTop: 18 }}>{life.settlement.join("\n")}</pre>
            <p className="note" style={{ marginTop: 14 }}>
              <strong>Shows:</strong> {life.shows} The single unit left behind is the predicted
              dust and there is no sweep for it, because a sweep would be a privileged withdrawal.{" "}
              <a href={spec("83-rounding-has-exactly-one-safe-direction")} target="_blank" rel="noreferrer">
                §8.3
              </a>
            </p>
          </div>
        </section>
      )}

      {/* ── read it yourself ──────────────────────────────────────────────────── */}
      <section className="band open">
        <div className="wrap">
          <div className="shead">
            <h2>Read this instrument yourself</h2>
            <span className="eyebrow">no wallet, no clone</span>
          </div>
          <p className="note" style={{ marginTop: 14 }}>
            The deployed lens makes the whole instrument readable from the chain with{" "}
            <strong>no account at all</strong> — terms, health, the circuit&rsquo;s pinout, the raw
            netlist, and the payoff curve with every point evaluated by TapeOut&rsquo;s own
            interpreter.
          </p>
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
          {t && (
            <p className="note" style={{ marginTop: 16 }}>
              The collateral is{" "}
              <strong>
                {t.collateralSymbol} — an openly mintable stand-in
              </strong>
              , not a real asset, because WBTC has roughly $126 of liquidity on this chain. Held in
              the vault right now:{" "}
              {h ? `${fromUnits(h.collateralHeld, t.decimals)} ${t.collateralSymbol}` : "—"}.
            </p>
          )}
        </div>
      </section>
    </>
  );
}
