"use client";

import { useState } from "react";
import Link from "next/link";
import Simulator from "@/components/Simulator";
import Desk from "@/components/Desk";
import Library from "@/components/Library";
import CurveChart from "@/components/Curve";
import SeriesCard from "@/components/SeriesCard";
import { Addr, Cast } from "@/components/bits";
import { FACTORY, LENS, STAMP_CPU } from "@/lib/chain";
import { num } from "@/lib/format";
import { useBlockNumber, useCurve, useSeries } from "@/lib/useStamp";

/**
 * The app.
 *
 * Two things a visitor can do, in the order of how much they have to commit:
 * price an instrument with no wallet at all, then take a real offer with one.
 * Everything else on the page is there to answer "what am I looking at" without
 * making them leave.
 *
 * The curve comparison is the one piece of genuinely new ground here. The
 * repository argues that the lens flatters nothing — series #2's curve is a
 * clean collar and series #1's is jagged, because Cerebr's circuit 16 really is
 * jagged — and the way to show that is to put them side by side rather than to
 * assert it. Each is its own request, for the gas reason in lib/curve.ts.
 */
export default function AppPage() {
  const { data: series, isLoading, error } = useSeries();
  const { data: block } = useBlockNumber();
  const list = series ?? [];

  const [a, setA] = useState(0);
  const [b, setB] = useState(1);
  const curveA = useCurve(list[a]);
  const curveB = useCurve(list[b]);

  return (
    <>
      <section className="band tight open" style={{ paddingTop: 36 }}>
        <div className="wrap">
          <div className="shead" style={{ borderBottom: "none" }}>
            <h1 className="claim sm">Price one, then take one.</h1>
            <span className={`chip ${error ? "bad" : series ? "live" : ""}`}>
              <span className="dot" />
              {error
                ? "chain unreachable"
                : series
                  ? `live · block ${block ? num(block) : "…"}`
                  : "reading X Layer"}
            </span>
          </div>
          <p className="note" style={{ marginTop: 12 }}>
            A vault splits a deposit into a <strong>floor</strong> claim and an{" "}
            <strong>upside</strong> claim. Which way the money goes is decided by a netlist NFT
            evaluated by TapeOut&rsquo;s own interpreter — and the vault&rsquo;s arithmetic
            guarantees the split is all the circuit can choose, however strange it is.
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

      {/* ── the simulator ─────────────────────────────────────────────────────── */}
      <section className="band" id="try">
        <div className="wrap">
          <div className="shead">
            <h2>Price it yourself</h2>
            <span className="eyebrow">no wallet · nothing moves</span>
          </div>
          <p className="note" style={{ marginTop: 14 }}>
            Name a settlement price. The page sends it to{" "}
            <strong>TapeOut&rsquo;s own interpreter on X Layer</strong>, which runs the taped-out
            netlist and returns the split. This is the same call the vault makes when it settles —
            not a model of it, and not our arithmetic. The command underneath is the same call from
            a terminal; if it disagrees with this page, the page is wrong.
          </p>
          <div style={{ marginTop: 18 }}>
            <Simulator series={list} />
          </div>
        </div>
      </section>

      {/* ── the desk ──────────────────────────────────────────────────────────── */}
      <section className="band" id="desk">
        <div className="wrap">
          <div className="shead">
            <h2>Take the live offer</h2>
            <span className="eyebrow">real money · mainnet</span>
          </div>
          <p className="note" style={{ marginTop: 14 }}>
            There is a real offer resting on X Layer mainnet and anyone may take it. The quote
            asset is an <strong>openly mintable stand-in</strong> — the faucet below is the
            token&rsquo;s own public <span className="mono">mint</span>, not a privilege we hold —
            so this costs you a few thousandths of a cent in gas and nothing else. You end up
            holding a real upside claim on a real vault, settled by a circuit.
          </p>
          <div style={{ marginTop: 18 }}>
            <Desk series={list} />
          </div>
          <p className="note" style={{ marginTop: 14 }}>
            <strong>What the Take button signs.</strong> One call to{" "}
            <span className="mono">take(maker, amount, maxCost)</span>, where{" "}
            <span className="mono">maxCost</span> is the exact cost just quoted for exactly that
            amount — never a blank cheque. If the maker has moved the ask between the quote and
            your signature it reverts instead of overpaying, and if the quote cannot be re-read at
            all, nothing is signed.
          </p>
        </div>
      </section>

      {/* ── the curves, side by side ──────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>The lens flatters nothing</h2>
            <span className="eyebrow">two curves, one lens</span>
          </div>
          <p className="note" style={{ marginTop: 14 }}>
            Every point on both curves is TapeOut&rsquo;s interpreter answering. Put our own
            112-gate collar beside Cerebr&rsquo;s circuit 16 and the difference is the circuits,
            not the drawing: one is a clean floor then exactly{" "}
            <span className="mono">50,000 / price</span>, the other is jagged, because circuit 16
            is a logic circuit and not a financial payoff. A lens that smoothed the second into
            something plausible would be lying.
          </p>

          <div className="beside" style={{ marginTop: 20, alignItems: "start" }}>
            <div>
              <div className="field" style={{ marginBottom: 12 }}>
                <label htmlFor="cA">Left</label>
                <select id="cA" value={a} onChange={(e) => setA(Number(e.target.value))}>
                  {list.map((s, i) => (
                    <option key={s.addr} value={i}>
                      Series #{s.index} — circuit #{String(s.terms?.circuitId ?? "?")} ·{" "}
                      {s.circuit ? `${s.circuit.nGates} gates` : "?"}
                    </option>
                  ))}
                </select>
              </div>
              <CurveChart
                curve={curveA.data}
                label={`Payoff curve for series #${list[a]?.index ?? ""}`}
                compact
              />
            </div>
            <div>
              <div className="field" style={{ marginBottom: 12 }}>
                <label htmlFor="cB">Right</label>
                <select id="cB" value={b} onChange={(e) => setB(Number(e.target.value))}>
                  {list.map((s, i) => (
                    <option key={s.addr} value={i}>
                      Series #{s.index} — circuit #{String(s.terms?.circuitId ?? "?")} ·{" "}
                      {s.circuit ? `${s.circuit.nGates} gates` : "?"}
                    </option>
                  ))}
                </select>
              </div>
              <CurveChart
                curve={curveB.data}
                label={`Payoff curve for series #${list[b]?.index ?? ""}`}
                compact
              />
            </div>
          </div>
        </div>
      </section>

      {/* ── the instruments ───────────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>Instruments</h2>
            <span className="eyebrow">enumerated from the factory</span>
          </div>
          <p className="note" style={{ marginTop: 14 }}>
            Found by asking <Addr a={FACTORY} /> how many exist and then reading each one through{" "}
            <Addr a={LENS} />. Nothing here is a list we maintain — a fourth instrument created by
            anybody at all would appear on this page without a deploy.
          </p>
          <div className="grid" style={{ marginTop: 18 }}>
            {list.map((s) => (
              <SeriesCard key={s.addr} s={s} />
            ))}
            {isLoading && !series && (
              <p className="note">Reading the factory…</p>
            )}
          </div>
        </div>
      </section>

      {/* ── the component library ─────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>Component library</h2>
            <span className="eyebrow">circuits 3–5 · our processor</span>
          </div>
          <p className="note" style={{ marginTop: 14 }}>
            A composed circuit is built from references to circuits already on chain. It burns{" "}
            <strong>no transistors</strong>, so the gates are paid for once by whoever taped the
            components out — and the chain still reports the <strong>fully resolved</strong> gate
            count, so composition cannot be used to understate how large a payoff function really
            is. Both numbers are read live from <Addr a={STAMP_CPU} />.
          </p>
          <div style={{ marginTop: 18 }}>
            <Library />
          </div>
          <pre style={{ marginTop: 16 }}>
{`tapeout(composed, 48, 24)   ->  circuit #5
transistors burned                0      a reference burns nothing
BEM spent                         0      no mint was required
circuitInfo(5).gateCount        385      resolved through both references, not 0`}
          </pre>
        </div>
      </section>

      {/* ── check it yourself ─────────────────────────────────────────────────── */}
      <section className="band open">
        <div className="wrap">
          <div className="shead">
            <h2>Check it yourself</h2>
            <span className="eyebrow">no wallet required</span>
          </div>
          <p className="note" style={{ marginTop: 14 }}>
            This page has no privileged access and no backend. Every figure above comes from calls
            like these, and <span className="mono">./verify.sh</span> in the repository re-runs all
            of them plus the rest of the specification&rsquo;s claims.
          </p>
          <Cast
            cmd={
              `cast call ${FACTORY} 'seriesCount()(uint256)' --rpc-url https://xlayerrpc.okx.com\n` +
              `cast call ${LENS} 'health(address)' <series> --rpc-url https://xlayerrpc.okx.com\n` +
              `cast call ${LENS} 'terms(address)'  <series> --rpc-url https://xlayerrpc.okx.com\n` +
              `cast call ${LENS} 'circuit(address)' <series> --rpc-url https://xlayerrpc.okx.com`
            }
          />
          <div className="row" style={{ marginTop: 20 }}>
            <Link className="btn ghost" href="/verify">
              The whole verification page
            </Link>
          </div>
        </div>
      </section>
    </>
  );
}
