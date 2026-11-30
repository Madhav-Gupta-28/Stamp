"use client";

import { useEffect, useMemo, useState } from "react";
import { usePublicClient } from "wagmi";
import type { PublicClient } from "viem";
import { lensAbi } from "@/lib/abi";
import { KNOWN_SERIES, LENS } from "@/lib/chain";
import { ONE, faultName, fmtW, fromUnits, mulDiv, toUnits } from "@/lib/format";
import type { Series } from "@/lib/reads";

/**
 * Price it yourself.
 *
 * The most important thing on the site, because it is the only one that turns
 * the claim into something the reader does rather than reads. They name a
 * settlement price; the page sends it to `StampLens.payoffCurve(series, p, p, 1)`,
 * which runs the netlist on TapeOut's interpreter and returns the weight. **That
 * is the same call the vault makes when it settles** — not a model of it, and not
 * arithmetic of ours.
 *
 * No wallet, nothing moves, nothing to install.
 *
 * The arithmetic shown underneath is the vault's own, in exact units, including
 * the single unit of dust. That unit is the whole rounding argument made
 * concrete: the two legs are burned by different people at different times, so
 * each payout floors independently and neither can be the other's remainder.
 */
export default function Simulator({
  series,
  /**
   * Which claim the reader said they were. It changes nothing the chain is
   * asked and nothing that is shown — only which of the two figures is the big
   * one, because "16.67%" means something different to somebody buying the
   * upside than it does to somebody keeping the floor.
   */
  half = "upside",
  /** The instrument named by `?series=` on /app, if it is one we can simulate. */
  prefer,
  /**
   * Told to the page when the reader changes the dropdown, so the desk below
   * quotes the instrument the curve above it describes. Without it the two
   * panels disagreed by construction: this opened on the FIRST open series and
   * the desk on the LAST, so /app explained series #3 and sold series #5.
   */
  onPick,
}: {
  series: Series[];
  half?: "floor" | "upside";
  prefer?: string;
  onPick?: (addr: string) => void;
}) {
  const client = usePublicClient();
  const usable = useMemo(() => series.filter((s) => s.sources.length > 0 && s.terms), [series]);

  /*
    Open on an instrument that is still trading, falling back to the first.

    Not series #1. Its payoff is Cerebr's circuit 16, which is deliberately
    jagged -- a logic circuit, not a financial payoff -- so opening on it means
    the first thing a visitor ever sees is a curve that looks broken. It is one
    of the most interesting things here and it is a terrible first impression.
    The comparison on /app is where it earns its place.
  */
  const asked = prefer
    ? usable.findIndex((u) => u.addr.toLowerCase() === prefer.toLowerCase())
    : -1;
  // The NEWEST open one, which is what the desk quotes, so the two agree.
  const newestOpen = usable.map((u) => u.health?.phase === 0).lastIndexOf(true);
  const preferred = asked >= 0 ? asked : Math.max(0, newestOpen);
  const [picked, setPicked] = useState<number | null>(null);
  const pick = picked ?? preferred;
  const setPick = setPicked;
  const s = usable[pick];

  /* Decimal places come from the source's own exponent. Rule 7 keeps expo in
     [-18, 0], so `-expo` is the number of places the integer carries. */
  const dp = s ? -s.sources[0].expo : 2;
  const cap = s ? s.sources[0].cap : 0n;

  const [rawField, setRaw] = useState("60000");
  const [out, setOut] = useState<{ w: bigint; fault: number; clamped: boolean } | null>(null);
  const [msg, setMsg] = useState<React.ReactNode>(
    "Name a settlement price and the circuit will answer.",
  );
  const [busy, setBusy] = useState(false);

  /*
    When the instrument changes, open at a price that tells the reader something.

    This used to be `min(60000, cap/2)`, which is a number about the 24-bit input
    range and not about the instrument. On series #4 -- a collar on NVIDIA, struck
    at $156 -- it opened at $60,000 a share and reported "the floor keeps 0.26%".
    Arithmetically perfect and the worst possible first impression: it reads as a
    broken page, and it is the page a reader lands on from series #4's own
    "Buy the upside" button.

    A quarter above the strike instead, so every collar opens on a real split --
    80% floor, 20% upside -- which is the shape of the product rather than a
    corner of its domain. The strike is a term, so this cannot go stale. Unknown
    instruments keep the old rule, because nothing better can be said about one.
  */
  useEffect(() => {
    if (!s) return;
    const strike = KNOWN_SERIES.find(
      (k) => k.addr.toLowerCase() === s.addr.toLowerCase(),
    )?.strike;
    const top = Number(cap) / Math.pow(10, dp);
    const open = strike ? Math.min(top, strike * 1.25) : Math.min(60000, Math.max(1, top / 2));
    const at = String(Number(open.toFixed(dp)));
    setRaw(at);
    setOut(null);
    if (client) void run(at);
  }, [s?.addr, client]); // eslint-disable-line react-hooks/exhaustive-deps

  const sliderMax = s ? Math.max(1, Math.floor(Number(cap) / Math.pow(10, dp))) : 100;

  /**
   * Ask the circuit about `priceStr`, defaulting to whatever is in the field.
   *
   * The parameter is not a convenience. The effect below both *sets* the opening
   * price and asks about it, and a `run()` that read `raw` from its closure read
   * the value from the render before the one that set it -- so the field said 195
   * and the answer underneath it was for 60,000. A readout that answers a
   * different question than the box above it is worse than a bad default.
   */
  async function run(priceStr?: string) {
    if (!s || !client) return;
    const raw = priceStr ?? rawField;
    const x0 = toUnits(raw, dp);
    if (x0 === null) {
      setOut(null);
      setMsg(
        <>
          <span className="bad">That is not a price.</span> Digits, and at most one decimal point.
        </>,
      );
      return;
    }
    if (x0 === 0n) {
      setOut(null);
      setMsg(
        <>
          <span className="bad">Zero is not a settlement price</span> — the declared denominator
          would be zero, and the circuit would fault rather than settle.
        </>,
      );
      return;
    }
    let x = x0;
    let clamped = false;
    if (x > cap) {
      x = cap;
      clamped = true;
    }

    setBusy(true);
    setMsg("Asking the interpreter…");
    try {
      const r = await (client as PublicClient).readContract({
        address: LENS,
        abi: lensAbi,
        functionName: "payoffCurve",
        args: [s.addr, x, x, 1n],
      });
      const [, ws, faults] = r as unknown as [readonly bigint[], readonly bigint[], readonly number[]];
      if (!ws.length) {
        setOut(null);
        setMsg(<span className="bad">The lens returned no point.</span>);
        return;
      }
      setOut({ w: ws[0], fault: Number(faults[0] ?? 0), clamped });
      setMsg(describe(s, x, ws[0], Number(faults[0] ?? 0), clamped, dp));
    } catch {
      setOut(null);
      setMsg(
        <>
          <span className="bad">The chain did not answer.</span> Nothing is shown, rather than a
          number that might be wrong.
        </>,
      );
    } finally {
      setBusy(false);
    }
  }

  if (!usable.length) {
    return (
      <div className="panel">
        <p className="note" style={{ margin: 0 }}>
          No instrument on the factory declares a price source to simulate against.
        </p>
      </div>
    );
  }

  const faulted = out && out.fault !== 0;
  const floorPct = out && !faulted ? Number((out.w * 1000000n) / ONE) / 10000 : null;
  const upPct = out && !faulted ? Number(((ONE - out.w) * 1000000n) / ONE) / 10000 : null;

  return (
    <div className="panel">
      <div className="row">
        <div className="field">
          <label htmlFor="simSeries">Which instrument</label>
          <select
            id="simSeries"
            value={pick}
            onChange={(e) => {
              const i = Number(e.target.value);
              setPick(i);
              if (usable[i]) onPick?.(usable[i].addr);
            }}
          >
            {usable.map((u, i) => (
              <option key={u.addr} value={i}>
                Series #{u.index} — {u.health?.phase === 0 ? "open" : "settled"} — circuit #
                {String(u.terms?.circuitId ?? "?")}
              </option>
            ))}
          </select>
        </div>
        <div className="field">
          <label htmlFor="simPrice">Price at settlement (USD)</label>
          <input
            id="simPrice"
            type="text"
            inputMode="decimal"
            autoComplete="off"
            value={rawField}
            onChange={(e) => setRaw(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === "Enter") {
                e.preventDefault();
                void run();
              }
            }}
          />
        </div>
        <button className="btn" onClick={() => void run()} disabled={busy}>
          {busy ? "Splitting…" : "Split it"}
        </button>
      </div>

      <div style={{ marginTop: 14 }}>
        <input
          type="range"
          min={1}
          max={sliderMax}
          step={Math.max(1, Math.floor(sliderMax / 400))}
          value={Math.min(sliderMax, Number(rawField) || 1)}
          onChange={(e) => setRaw(e.target.value)}
          onMouseUp={() => void run()}
          onTouchEnd={() => void run()}
          onKeyUp={() => void run()}
          aria-label="Settlement price"
        />
      </div>

      {out && (
        <>
          <div className="readout" style={{ marginTop: 16 }}>
            <div>
              <div className="k">weight w</div>
              <div className="v">{faulted ? "—" : fmtW(out.w).slice(0, 10)}</div>
            </div>
            <div>
              <div className="k">{half === "floor" ? "your half keeps" : "the floor keeps"}</div>
              <div className={`v floor ${half === "floor" ? "yours" : "theirs"}`}>
                {floorPct === null ? "—" : floorPct.toFixed(2) + "%"}
              </div>
            </div>
            <div>
              <div className="k">{half === "upside" ? "your half keeps" : "the upside keeps"}</div>
              <div className={`v up ${half === "upside" ? "yours" : "theirs"}`}>
                {upPct === null ? "—" : upPct.toFixed(2) + "%"}
              </div>
            </div>
            <div>
              <div className="k">circuit fault</div>
              <div className={"v sm " + (faulted ? "bad" : "good")}>{faultName(out.fault)}</div>
            </div>
          </div>

          {!faulted && floorPct !== null && (
            <div style={{ marginTop: 14 }}>
              <div className="bar">
                <i className="f" style={{ width: `${floorPct.toFixed(3)}%` }} />
                <i className="u" style={{ width: `${(100 - floorPct).toFixed(3)}%` }} />
              </div>
              <div className="barkey">
                <span>floor claim</span>
                <span>upside claim</span>
              </div>
            </div>
          )}
        </>
      )}

      <div className="log">{msg}</div>

    </div>
  );
}

/**
 * The worked split, in the vault's own arithmetic.
 *
 * Two extra digits before rounding for display, so the pair reads 83.33 / 16.67
 * rather than 83.33 / 16.66. Both legs really do floor independently — that is
 * what the dust line says, in exact units. A percentage rounded to the nearest
 * hundredth is a label, and a label that does not sum to 100 reads as an
 * arithmetic slip rather than as the design.
 */
function describe(
  s: Series,
  x: bigint,
  w: bigint,
  fault: number,
  clamped: boolean,
  dp: number,
): React.ReactNode {
  if (fault) {
    return (
      <>
        The circuit <span className="bad">faulted</span> at that price: {faultName(fault)}. The
        vault refuses to settle on a fault, so no weight is shown.
      </>
    );
  }
  const decimals = s.terms?.decimals ?? 6;
  const sym = s.terms?.collateralSymbol ?? "token";
  const unit = 10n ** BigInt(decimals);
  const notional = 100n * unit;
  const fl = mulDiv(notional, w, ONE);
  const up = mulDiv(notional, ONE - w, ONE);
  const dust = notional - fl - up;

  return (
    <>
      <b>{fromUnits(x, dp)}</b> → w = <b>{fmtW(w)}</b>
      {clamped && (
        <span className="bad"> (clamped to the declared cap of {fromUnits(s.sources[0].cap, dp)})</span>
      )}
      <br />
      100 {sym} would split into <b>{fromUnits(fl, decimals)}</b> to the floor claim and{" "}
      <b>{fromUnits(up, decimals)}</b> to the upside claim
      {/* The dust was three lines explaining why one unit stays behind. It is
          a real and slightly surprising fact, so it is still stated — but the
          argument for it belongs in §8.3, which is linked, rather than in a
          readout somebody is scanning while they drag a slider. */}
      {dust > 0n ? (
        <>
          , leaving <b>{dust.toString()}</b> unit{dust === 1n ? "" : "s"} behind — each leg floors
          independently.
        </>
      ) : (
        ", exactly."
      )}
    </>
  );
}
