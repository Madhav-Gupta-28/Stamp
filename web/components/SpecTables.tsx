"use client";

import { CEREBR, STAMP_CPU } from "@/lib/chain";
import {
  bps, denomName, dur, fmtW, fromUnits, num, phaseName, short, ts,
} from "@/lib/format";
import type { Series } from "@/lib/reads";
import { Addr, Dim, Row, YesNo } from "./bits";

/**
 * Everything the chain will say about one instrument, in three tables.
 *
 * Payoff, Terms, State — which is the order a counterparty needs them in: what
 * computes the split, what the deal is, and where it has got to. Every value is
 * read live and a value that did not read is an em dash, never a zero.
 */
export default function SpecTables({ s }: { s: Series }) {
  const t = s.terms;
  const h = s.health;
  const c = s.circuit;
  const ours = t ? t.processor.toLowerCase() === STAMP_CPU.toLowerCase() : false;
  const cerebr = t ? t.processor.toLowerCase() === CEREBR.toLowerCase() : false;
  const dec = t?.decimals ?? 6;
  const sym = t?.collateralSymbol ?? "";
  const settled = h?.phase === 1;

  return (
    <div className="grid">
      <div className="wide">
        <table className="spec">
          <caption>Payoff</caption>
          <tbody>
            <Row k="Processor">
              {t ? (
                <>
                  <Addr a={t.processor} />{" "}
                  {ours ? (
                    <span className="good">ours</span>
                  ) : cerebr ? (
                    <span className="dim">Cerebr&rsquo;s</span>
                  ) : (
                    <span className="dim">a stranger&rsquo;s</span>
                  )}
                </>
              ) : (
                <Dim />
              )}
            </Row>
            <Row k="Circuit">{t ? `#${num(t.circuitId)}` : <Dim />}</Row>
            <Row k="Shape">
              {c ? `${c.nIn} in · ${c.nOut} out · ${c.nLatch} latches` : <Dim />}
            </Row>
            <Row k="Gates">{c ? num(c.nGates) : <Dim />}</Row>
            <Row k="Netlist">{c ? `${num(c.netlistBytes)} bytes` : <Dim />}</Row>
            <Row k="Netlist hash">{c ? <span className="mono" title={c.netlistHash}>{short(c.netlistHash)}</span> : <Dim />}</Row>
            <Row k="Interpreter">{c ? <Addr a={c.implementation} /> : <Dim />}</Row>
            <Row k="Interpreter frozen">
              <YesNo v={h?.interpreterFrozen} yes="yes · beacon renounced" no="NO" />
            </Row>
            <Row k="Circuit pin intact">
              <YesNo v={h?.pinIntact} yes="yes" no="NO — refuses to settle" />
            </Row>
          </tbody>
        </table>
      </div>

      <div className="wide">
        <table className="spec">
          <caption>Terms</caption>
          <tbody>
            <Row k="Collateral">
              {t ? (
                <>
                  {t.collateralSymbol} <Addr a={t.collateral} />
                </>
              ) : (
                <Dim />
              )}
            </Row>
            <Row k="Floor claim">{t ? <Addr a={t.senior} /> : <Dim />}</Row>
            <Row k="Upside claim">{t ? <Addr a={t.junior} /> : <Dim />}</Row>
            <Row k="Container (ERC-6551)">{t ? <Addr a={t.container} /> : <Dim />}</Row>
            <Row k="Denominator">
              {t ? denomName(t.denomKind, t.denomConst, t.denomSource) : <Dim />}
            </Row>
            <Row k="Observe at">{t ? ts(t.observeAt) : <Dim />}</Row>
            <Row k="Window">{t ? `± ${dur(t.window)}` : <Dim />}</Row>
            <Row k="Fallback opens">{t ? `${dur(t.fallbackDelay)} after` : <Dim />}</Row>
            <Row k="Fallback weight">{t ? fmtW(t.fallbackW) : <Dim />}</Row>
            <Row k="Author fee">
              {t ? (t.authorFeeBps === 0 ? "none" : `${num(t.authorFeeBps)} bp`) : <Dim />}
            </Row>
            <Row k="Terms digest">
              {t ? <span className="mono" title={t.termsDigest}>{short(t.termsDigest)}</span> : <Dim />}
            </Row>
            {s.sources.map((x, i) => (
              <Row key={i} k={`#${i} source`}>
                <Addr a={x.feed} /> · {x.bits} bits · 10<sup>{x.expo}</sup> · clamp {num(x.cap)} ·{" "}
                {x.offset === 0
                  ? "read at the settlement instant"
                  : `${dur(Math.abs(x.offset))} before`}
              </Row>
            ))}
          </tbody>
        </table>
      </div>

      <div className="wide">
        <table className="spec">
          <caption>State</caption>
          <tbody>
            <Row k="Phase">
              {h ? `${phaseName(h.phase)}${h.isFinal ? " · final" : ""}` : <Dim />}
            </Row>
            <Row k="Settled by fallback">
              {settled ? (
                <YesNo v={!h?.settledByFallback} yes="no — a real observation" no="yes" />
              ) : (
                <Dim />
              )}
            </Row>
            <Row k={<>Weight <span className="dim">w</span></>}>
              {settled && h ? fmtW(h.w) : <Dim />}
            </Row>
            <Row k="Floor share">{settled && h ? `${bps(h.w)} bp` : <Dim />}</Row>
            <Row k="Observation drift">
              {settled && s.observedDrift !== null ? dur(s.observedDrift) : <Dim />}
            </Row>
            <Row k="Observed at">{h ? ts(h.observedTs) : <Dim />}</Row>
            <Row k="Challenge until">{h && h.challengeUntil ? ts(h.challengeUntil) : <Dim />}</Row>
            <Row k="Floor claims out">
              {h ? `${fromUnits(h.seniorSupply, dec)}` : <Dim />}
            </Row>
            <Row k="Upside claims out">
              {h ? `${fromUnits(h.juniorSupply, dec)}` : <Dim />}
            </Row>
            <Row k="Held in the vault">
              {h ? `${fromUnits(h.collateralHeld, dec)} ${sym}` : <Dim />}
            </Row>
            <Row k="Can pay what it owes">
              <YesNo v={h?.solvent} yes="yes" no="NO" />
            </Row>
          </tbody>
        </table>
      </div>
    </div>
  );
}
