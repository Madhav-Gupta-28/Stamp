"use client";

import { useEffect, useRef } from "react";
import { useReducedMotion } from "@/components/Motion";

/*
  The hero figure: the product, demonstrated rather than described.

  A price moves, and the two claims underneath it move with it. That is the
  entire mechanic — the floor keeps min(S, K), the upside keeps whatever is
  above — and somebody who watches it for three seconds has understood the
  instrument without reading a word.

  It used to be a payoff curve with a dot sweeping along it. A curve is the
  right picture for somebody who already knows what a collar is and the wrong
  one for everybody else: it asks a stranger to read an axis before it tells
  them anything. Two labelled boxes and a bar say the same thing with no
  prerequisite.

  `w = min(S, K) / S` is the real function. Every number on screen is one the
  live instrument would actually settle at.
*/

const K = 50_000; // the strike, in dollars
const weight = (s: number) => (s <= K ? 1 : K / s);
const money = (n: number) => "$" + Math.round(n).toLocaleString("en-US");

export function HeroSplit() {
  const reduce = useReducedMotion();
  const root = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const el = root.current;
    if (!el) return;
    const $ = (s: string) => el.querySelector(s) as HTMLElement;
    const px = $(".split-px");
    const fPct = $(".hs-f");
    const uPct = $(".hs-u");
    const barF = $(".split-bar .f");
    const barU = $(".split-bar .u");

    const paint = (s: number) => {
      const w = weight(s);
      px.textContent = money(s);
      fPct.textContent = (w * 100).toFixed(1) + "%";
      uPct.textContent = ((1 - w) * 100).toFixed(1) + "%";
      barF.style.width = w * 100 + "%";
      barU.style.width = (1 - w) * 100 + "%";
    };

    // A representative point above the strike, so the still frame shows a real
    // split rather than the degenerate 100/0 case a sweep happens to start at.
    if (reduce) {
      paint(72_000);
      return;
    }

    let raf = 0;
    let running = true;
    const io = new IntersectionObserver(([e]) => {
      running = e.isIntersecting;
    });
    io.observe(el);

    const start = performance.now();
    const loop = (t: number) => {
      if (running) {
        // 18s there and back. It was 10, which is a legible sweep for somebody
        // who already knows what the two numbers mean and a blur for anybody
        // else — the figure has to be readable at a glance, not merely alive.
        //
        // The low end sits just under the strike rather than well under it.
        // Below $50,000 the floor keeps everything, so the figure parks on
        // 100.0 / 0.0 with a solid navy bar — which is a true answer and a
        // useless demonstration, because the one thing this hero exists to
        // show is the line MOVING.
        const phase = (((t - start) / 18_000) % 1) * Math.PI * 2;
        const u = (1 - Math.cos(phase)) / 2;
        paint(47_000 + u * (114_000 - 47_000));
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
    <div className="split" ref={root}>
      {/* The headline above says "stock" because that is the word that makes a
          stranger understand in one read. This figure is one real instrument,
          so it names itself rather than letting the mismatch sit there: the
          generic claim, and an instance of it that settled on mainnet. */}
      <div className="split-top">
        <div>
          <span className="split-lab">If it ends at</span>
          <div className="split-sub">$50,000 bitcoin collar · live</div>
        </div>
        <span className="split-px">$72,000</span>
      </div>

      <div className="split-two">
        <div className="split-card">
          <span className="k">The floor keeps</span>
          <b className="hs-f">69.4%</b>
        </div>
        <div className="split-card up">
          <span className="k">The upside keeps</span>
          <b className="hs-u">30.6%</b>
        </div>
      </div>

      <div className="split-bar" role="img" aria-label="The floor claim and the upside claim divide the deposit between them, and where the line falls depends on the settlement price.">
        <i className="f" style={{ width: "69.4%" }} />
        <i className="u" style={{ width: "30.6%" }} />
      </div>

      <p className="split-foot">
        A chip decides where the line falls. Nobody can move it.
      </p>
    </div>
  );
}
