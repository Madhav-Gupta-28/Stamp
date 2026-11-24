"use client";

import { useEffect, useRef } from "react";
import { useReducedMotion } from "@/components/Motion";

/*
  The hero figure: the product, demonstrated rather than described.

  A price sweeps across the $50,000 collar and the split underneath it moves.
  That is the entire mechanic — the floor claim keeps min(S, K), the upside claim
  keeps whatever is above — and a reader who watches it for four seconds has
  understood the instrument without reading a word.

  Drawn as one `w = min(S,K)/S` curve, which is the same function the vault
  applies to whatever the circuit returns. It is not a decorative wave: every
  point on it is a real weight this instrument would settle at.

  Animated by writing attributes directly from a rAF loop rather than by driving
  React state. A sixty-times-a-second setState in the hero would re-render the
  page's whole tree, and the only things that actually change are four numbers
  and three geometry attributes.
*/

const K = 50_000; // the strike, in dollars
const LO = 20_000;
const HI = 120_000;

// plot box
const X0 = 54;
const X1 = 498;
const Y0 = 34; // w = 1
const Y1 = 196; // w = 0

const px = (s: number) => X0 + ((s - LO) / (HI - LO)) * (X1 - X0);
const py = (w: number) => Y1 - w * (Y1 - Y0);
const weight = (s: number) => (s <= K ? 1 : K / s);

/** The curve, as a path. Flat to the strike, then K/S. */
function curvePath() {
  const pts: string[] = [`M ${px(LO)} ${py(1)}`, `L ${px(K)} ${py(1)}`];
  for (let s = K; s <= HI; s += 1000) pts.push(`L ${px(s).toFixed(1)} ${py(weight(s)).toFixed(1)}`);
  return pts.join(" ");
}

const money = (n: number) =>
  "$" + Math.round(n).toLocaleString("en-US");

export function HeroSplit() {
  const reduce = useReducedMotion();
  const root = useRef<SVGSVGElement>(null);

  useEffect(() => {
    const svg = root.current;
    if (!svg) return;

    const $ = <T extends Element>(sel: string) => svg.querySelector(sel) as T;
    const dot = $<SVGCircleElement>(".hs-dot");
    const vline = $<SVGLineElement>(".hs-vline");
    const barF = $<SVGRectElement>(".hs-bar-f");
    const barU = $<SVGRectElement>(".hs-bar-u");
    const tPrice = $<SVGTextElement>(".hs-t-price");
    const tFloor = $<SVGTextElement>(".hs-t-floor");
    const tUp = $<SVGTextElement>(".hs-t-up");
    const tW = $<SVGTextElement>(".hs-t-w");

    const BX = 54;
    const BW = X1 - X0;

    const paint = (s: number) => {
      const w = weight(s);
      const x = px(s);
      const y = py(w);
      dot.setAttribute("cx", String(x));
      dot.setAttribute("cy", String(y));
      vline.setAttribute("x1", String(x));
      vline.setAttribute("x2", String(x));
      vline.setAttribute("y1", String(y));
      const fw = Math.max(0, Math.min(BW, w * BW));
      barF.setAttribute("width", String(fw));
      barU.setAttribute("x", String(BX + fw));
      barU.setAttribute("width", String(BW - fw));
      tPrice.textContent = money(s);
      tFloor.textContent = (w * 100).toFixed(1) + "%";
      tUp.textContent = ((1 - w) * 100).toFixed(1) + "%";
      tW.textContent = "w = " + w.toFixed(6);
    };

    // A representative point above the strike, so the still frame shows a real split
    // rather than the degenerate 100%/0% case a sweep happens to start at.
    if (reduce) {
      paint(72_000);
      return;
    }

    let raf = 0;
    let running = true;
    const io = new IntersectionObserver(([e]) => {
      running = e.isIntersecting;
    });
    io.observe(svg);

    const start = performance.now();
    const loop = (t: number) => {
      if (running) {
        // 9s there and back, eased at the turns so it breathes instead of ping-ponging.
        const phase = (((t - start) / 9000) % 1) * Math.PI * 2;
        const u = (1 - Math.cos(phase)) / 2; // 0 → 1 → 0, smooth at both ends
        paint(28_000 + u * (116_000 - 28_000));
      }
      raf = requestAnimationFrame(loop);
    };
    raf = requestAnimationFrame(loop);
    return () => {
      cancelAnimationFrame(raf);
      io.disconnect();
    };
  }, [reduce]);

  return (
    <svg
      ref={root}
      className="hs"
      viewBox="0 0 540 290"
      preserveAspectRatio="xMidYMid meet"
      role="img"
      aria-label="A payoff curve for a $50,000 Bitcoin collar. Below the strike the floor claim keeps everything; above it the floor keeps the strike divided by the price and the upside claim keeps the rest."
    >
      {/* grid */}
      {[0, 0.25, 0.5, 0.75, 1].map((g) => (
        <g key={g}>
          <line x1={X0} y1={py(g)} x2={X1} y2={py(g)} className="hs-grid" />
          <text x={X0 - 10} y={py(g) + 4} textAnchor="end" className="hs-ax">
            {g * 100}%
          </text>
        </g>
      ))}

      {/* the strike */}
      <line x1={px(K)} y1={Y0 - 8} x2={px(K)} y2={Y1} className="hs-strike" />
      <text x={px(K)} y={Y0 - 14} textAnchor="middle" className="hs-ax hs-ax-strike">
        strike $50,000
      </text>

      {/* the curve */}
      <path d={curvePath()} className="hs-curve" />

      {/* the sweeping reading */}
      <line className="hs-vline" x1={px(72000)} x2={px(72000)} y1={py(weight(72000))} y2={Y1} />
      <circle className="hs-dot" cx={px(72000)} cy={py(weight(72000))} r={6} />

      {/* axis */}
      <line x1={X0} y1={Y1} x2={X1} y2={Y1} className="hs-axis" />
      <text x={X0} y={Y1 + 18} className="hs-ax" textAnchor="start">
        $20k
      </text>
      <text x={X1} y={Y1 + 18} className="hs-ax" textAnchor="end">
        $120k
      </text>
      <text x={(X0 + X1) / 2} y={Y1 + 18} className="hs-ax" textAnchor="middle">
        bitcoin at settlement
      </text>

      {/* the readout */}
      <text x={X0} y={Y1 + 48} className="hs-read" textAnchor="start">
        <tspan className="hs-t-price">$72,000</tspan>
      </text>
      <text x={X1} y={Y1 + 48} className="hs-read hs-read-dim" textAnchor="end">
        <tspan className="hs-t-w">w = 0.694444</tspan>
      </text>

      {/* the split */}
      <rect x={X0} y={Y1 + 60} width={X1 - X0} height={26} rx={5} className="hs-bar-bg" />
      <rect className="hs-bar-f" x={X0} y={Y1 + 60} width={(X1 - X0) * 0.694} height={26} rx={5} />
      <rect
        className="hs-bar-u"
        x={X0 + (X1 - X0) * 0.694}
        y={Y1 + 60}
        width={(X1 - X0) * 0.306}
        height={26}
        rx={5}
      />
      <text x={X0 + 10} y={Y1 + 78} className="hs-bar-t" textAnchor="start">
        <tspan className="hs-t-floor">69.4%</tspan>
      </text>
      <text x={X1 - 10} y={Y1 + 78} className="hs-bar-t" textAnchor="end">
        <tspan className="hs-t-up">30.6%</tspan>
      </text>
      <text x={X0} y={Y1 + 102} className="hs-ax hs-ax-floor" textAnchor="start">
        floor claim
      </text>
      <text x={X1} y={Y1 + 102} className="hs-ax hs-ax-upside" textAnchor="end">
        upside claim
      </text>
    </svg>
  );
}
