"use client";

import { Box, G, Plate, T, useSteps } from "./Stage";

/*
  Picture two: what the money is allowed to do, whatever the circuit says.

  Four things a circuit might hand back — one sensible, three not — funnel into
  one line of arithmetic the vault performs OUTSIDE the circuit. Everything
  below that line is bounded no matter what went in, which is the reason a
  stranger's silicon is safe to settle against without reading it.

  The bar at the bottom is not an illustration. It is series #2, settled on
  mainnet on 14 November 2026 at a BTC/USD round of $59,425.28, and the split
  is the one the chain actually paid.
*/

const IN = [
  { x: 30, label: "a sane number" },
  { x: 250, label: "a huge number" },
  { x: 470, label: "zero" },
  { x: 690, label: "garbage" },
];
const BW = 190;

/** Series #2's settled weight, to the last digit the chain produced. */
const FLOOR_PCT = 84.14;
const BAR_X = 30;
const BAR_W = 840;
const FLOOR_W = (BAR_W * FLOOR_PCT) / 100;

export function EnvelopeMech() {
  const [ref, n] = useSteps<HTMLDivElement>(5, 520);
  const on = (i: number) => n > i;

  return (
    <div ref={ref}>
      <Plate
        viewBox="0 0 900 352"
        label="Whatever a circuit returns — a sensible number, an enormous one, zero or garbage — the vault clamps it against a denominator the instrument declared and does the division itself, so the weight is always between zero and one. The bar shows the split series 2 actually settled at: 84.14 per cent to the floor claim, 15.86 per cent to the upside."
        cap={
          <>
            The ceiling on the author fee is <span className="mono">MAX_AUTHOR_FEE_BPS = 50</span> —
            and because it sits in the terms digest it sits in the instrument&rsquo;s address.{" "}
            <strong>A different fee is a different instrument.</strong>
          </>
        }
      >
        {/* ── anything at all ───────────────────────────────────────── */}
        <G on={on(0)}>
          <T x={450} y={22} cls="mt-tiny mt-dim">WHATEVER THE CIRCUIT RETURNS…</T>
          {IN.map((b) => (
            <Box key={b.label} x={b.x} y={34} w={BW} h={54} tone={b.label.includes("sane") ? "plain" : "dead"}>
              <T x={b.x + BW / 2} y={66} cls={"mt-code" + (b.label.includes("sane") ? "" : " mt-dead")}>
                {b.label}
              </T>
            </Box>
          ))}
        </G>

        {/* ── the clamp ─────────────────────────────────────────────── */}
        <G on={on(1)}>
          {IN.map((b) => (
            <line
              key={b.label}
              x1={b.x + BW / 2}
              y1={88}
              x2={b.x + BW / 2}
              y2={110}
              className="m-stem"
            />
          ))}
          <line x1={125} y1={110} x2={785} y2={110} className="m-stem" />
          <path d="M 450 110 L 450 126" className="ma" markerEnd="url(#arw-plain)" />
          <Box x={235} y={132} w={430} h={74} tone="subject">
            <T x={450} y={166} cls="mt-mono-lg">w = min(num, den) × 1e18 / den</T>
            <T x={450} y={190} cls="mt-tiny">the vault&rsquo;s arithmetic — performed outside the circuit</T>
          </Box>
        </G>

        {/* ── bounded ───────────────────────────────────────────────── */}
        <G on={on(2)}>
          <path d="M 450 206 L 450 220" className="ma" markerEnd="url(#arw-plain)" />
          <T x={450} y={242} cls="mt-code mt-floor">0 ≤ w ≤ 1e18, always</T>
        </G>

        {/* ── the split that actually happened ──────────────────────── */}
        {/* The two percentages sit UNDER the bar rather than inside it. At
            84/16 the upside segment is 133px wide and its label is 145, so an
            inside label spilled onto the floor segment and printed amber text
            on navy — unreadable, and worse, it looked like a rendering fault in
            the one figure whose whole job is to be trusted. */}
        <G on={on(3)}>
          <rect x={BAR_X} y={258} width={BAR_W} height={34} rx={6} className="m-bar-bg" />
          <rect x={BAR_X} y={258} width={FLOOR_W} height={34} rx={6} className="m-bar-floor" />
          <rect x={BAR_X + FLOOR_W} y={258} width={BAR_W - FLOOR_W} height={34} rx={6} className="m-bar-upside" />
          <T x={BAR_X} y={316} cls="mt-code mt-floor" anchor="start">floor claim · 84.14%</T>
          <T x={BAR_X + BAR_W} y={316} cls="mt-code mt-upside" anchor="end">upside claim · 15.86%</T>
        </G>

        <G on={on(4)}>
          <T x={450} y={340} cls="mt-tiny mt-dim">
            series #2, settled on mainnet at $59,425.28 — neither claim can be the other&rsquo;s remainder
          </T>
        </G>

      </Plate>
    </div>
  );
}
