"use client";

import type { Curve } from "@/lib/curve";

/**
 * The payoff curve.
 *
 * Every point on it is TapeOut's own interpreter answering, not a model of the
 * circuit and not our arithmetic. That is the only reason the picture is worth
 * drawing, so the legend says it.
 *
 * Hand-drawn SVG rather than a chart library, for two reasons. A fault at a
 * point is a first-class thing here and has to be marked differently from a
 * value -- a charting library would either hide it or need fighting. And the
 * x-axis is a scaled integer whose exponent comes off the chain, so the
 * conversion to dollars has to happen with the source's own `expo` rather than
 * with whatever a library guesses from the magnitudes.
 */
export default function CurveChart({
  curve,
  label,
  compact,
}: {
  curve: Curve | null | undefined;
  label: string;
  compact?: boolean;
}) {
  if (!curve) {
    return (
      <div className="curvebox">
        <p className="note" style={{ margin: 0 }}>
          Reading the curve from the chain…
        </p>
      </div>
    );
  }
  if (curve.error || !curve.xs.length) {
    return (
      <div className="curvebox">
        <p className="note" style={{ margin: 0 }}>
          {curve.error ??
            "The lens returned no points for this instrument, so nothing is drawn."}
        </p>
      </div>
    );
  }

  const w = 880;
  const h = compact ? 220 : 300;
  const m = { t: 14, r: 18, b: 44, l: 62 };

  const dollars = (v: bigint) => Number(v) * Math.pow(10, curve.expo);
  const x0 = dollars(curve.xs[0]);
  const x1 = dollars(curve.xs[curve.xs.length - 1]);
  const px = (v: bigint) => m.l + ((dollars(v) - x0) / (x1 - x0 || 1)) * (w - m.l - m.r);
  const py = (v: bigint) => m.t + (1 - Number(v) / 1e18) * (h - m.t - m.b);

  // Gridlines at 0/25/50/75/100% of the weight: every label is a value the axis reaches.
  const grid: React.ReactNode[] = [];
  const yticks: React.ReactNode[] = [];
  for (let i = 0; i <= 4; i++) {
    const frac = i / 4;
    const y = m.t + (1 - frac) * (h - m.t - m.b);
    grid.push(
      <line key={`g${i}`} x1={m.l} y1={y} x2={w - m.r} y2={y} stroke="var(--rule)" strokeWidth={1} />,
    );
    yticks.push(
      <text key={`y${i}`} x={m.l - 10} y={y + 4} textAnchor="end" fontFamily="var(--mono)"
            fontSize={11} fill="var(--muted)">
        {(frac * 100).toFixed(0)}%
      </text>,
    );
  }

  const nT = Math.min(5, curve.xs.length);
  const xticks = Array.from({ length: nT }, (_, i) => {
    const v = curve.xs[Math.round((i * (curve.xs.length - 1)) / (nT - 1 || 1))];
    return (
      <text key={`x${i}`} x={px(v)} y={h - m.b + 20} textAnchor="middle" fontFamily="var(--mono)"
            fontSize={11} fill="var(--muted)">
        ${Math.round(dollars(v)).toLocaleString("en-US")}
      </text>
    );
  });

  const pts = curve.xs.map((v, i) => `${px(v).toFixed(1)},${py(curve.ws[i]).toFixed(1)}`);
  const area = `M ${m.l},${h - m.b} L ${pts.join(" L ")} L ${w - m.r},${h - m.b} Z`;
  const anyFault = curve.faults.some((f) => f !== 0);

  return (
    <div className="curvebox">
      <svg viewBox={`0 0 ${w} ${h}`} role="img" aria-label={label}>
        {grid}
        <path d={area} fill="var(--accent)" opacity={0.1} />
        <polyline points={pts.join(" ")} fill="none" stroke="var(--accent)" strokeWidth={2} />
        {curve.xs.map((v, i) =>
          curve.faults[i] ? (
            <circle key={i} cx={px(v)} cy={py(curve.ws[i])} r={3.5} fill="var(--crit)" />
          ) : (
            <circle key={i} cx={px(v)} cy={py(curve.ws[i])} r={2.2} fill="var(--accent)" />
          ),
        )}
        <line x1={m.l} y1={h - m.b} x2={w - m.r} y2={h - m.b} stroke="var(--ink)" strokeWidth={1} />
        <line x1={m.l} y1={m.t} x2={m.l} y2={h - m.b} stroke="var(--ink)" strokeWidth={1} />
        {yticks}
        {xticks}
        <text x={m.l} y={h - 6} fontFamily="var(--mono)" fontSize={11} fill="var(--muted)">
          underlying price at settlement
        </text>
        <text x={w - m.r} y={h - 6} textAnchor="end" fontFamily="var(--mono)" fontSize={11}
              fill="var(--muted)">
          share to the floor claim
        </text>
      </svg>
      <div className="legend">
        <span>
          {curve.points} points, each one TapeOut&rsquo;s interpreter answering — not a model
        </span>
        <span>
          {anyFault ? (
            <span className="bad">● a fault at one or more points</span>
          ) : (
            <>● no faults at any point</>
          )}
        </span>
      </div>
      {/* Compact means the chart is sitting beside something else that is
          making the argument, so the caveat rides on the figure as a clause
          instead of as a paragraph under it. The fact still has to be stated:
          a coarser curve is a real difference, and hiding it would be exactly
          the kind of flattering drawing this project says it does not do. */}
      {curve.degraded &&
        (compact ? (
          <p className="note" style={{ marginTop: 6, marginBottom: 0, fontSize: 12 }}>
            {curve.points} points, not 33 — a finer sweep exceeds the node&rsquo;s gas limit.
          </p>
        ) : (
          <p className="note" style={{ marginTop: 8, marginBottom: 0 }}>
            Drawn at {curve.points} points rather than 33. Evaluating this netlist is expensive
            enough that a finer sweep exceeds the node&rsquo;s 50,000,000 gas limit for a single
            call — so the curve is coarser, and it is still the circuit&rsquo;s own answer at every
            point shown.
          </p>
        ))}
    </div>
  );
}
