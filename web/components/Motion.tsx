"use client";

import { useEffect, useRef, useState } from "react";
import {
  animate,
  motion,
  useInView,
  useMotionValue,
  useSpring,
  type Variants,
} from "motion/react";

/*
  The motion vocabulary, in one place.

  Two rules hold for everything in this file:

  1. **Reduced motion renders the final state immediately.** Never the initial
     one. A reader who has asked their OS for less movement still gets every
     word, every number and every diagram — they just get it at once. Nothing
     this site needs to say is allowed to live behind an animation.
  2. **Motion carries meaning or it does not ship.** A split bar that grows
     shows an allocation happening. A headline that fades in shows nothing, so
     it gets one short reveal on arrival and is then still. The test is whether
     a reader who saw only the end state would have missed something.
*/

/** The OS-level preference, watched live so toggling it mid-session is honoured. */
export function useReducedMotion() {
  const [reduce, setReduce] = useState(false);
  useEffect(() => {
    const m = window.matchMedia("(prefers-reduced-motion: reduce)");
    const on = () => setReduce(m.matches);
    on();
    m.addEventListener("change", on);
    return () => m.removeEventListener("change", on);
  }, []);
  return reduce;
}

/**
 * Momentum scrolling, so the scroll-driven diagrams move like film rather than
 * in steps. Also makes in-page anchors glide, which matters because the whole
 * mechanism story is one long pinned section you can be dropped into.
 */
export function SmoothScroll() {
  const reduce = useReducedMotion();
  useEffect(() => {
    if (reduce) return;

    /*
      Lenis is imported here rather than at the top of this file, and that is a
      measurement rather than a preference: bundled with the rest of the motion
      code it sat in a 151 KB chunk on the critical path of every page, to
      smooth a scroll that has not happened yet. Nothing above the fold needs
      it, and a reader who never scrolls never needs it at all.

      Dynamic, it becomes its own chunk fetched after mount, so first paint and
      first interaction do not wait for it. The page scrolls natively until it
      lands -- which is correct behaviour, not a degraded one.
    */
    let lenis: { raf: (t: number) => void; destroy: () => void;
                 scrollTo: (el: HTMLElement, o: Record<string, number>) => void } | null = null;
    let raf = 0;
    let cancelled = false;

    const onClick = (e: MouseEvent) => {
      const a = (e.target as HTMLElement).closest("a[href^='#']") as HTMLAnchorElement | null;
      if (!a) return;
      const el = document.querySelector(a.getAttribute("href")!);
      if (!el) return;
      // Before Lenis arrives the browser's own anchor handling is the right
      // answer, so this does not preventDefault until there is something better.
      if (!lenis) return;
      e.preventDefault();
      lenis.scrollTo(el as HTMLElement, { offset: -72, duration: 1.3 });
    };
    document.addEventListener("click", onClick);

    import("lenis").then(({ default: Lenis }) => {
      if (cancelled) return;
      lenis = new Lenis({ lerp: 0.11, wheelMultiplier: 0.9 });
      const tick = (t: number) => {
        lenis?.raf(t);
        raf = requestAnimationFrame(tick);
      };
      raf = requestAnimationFrame(tick);
    });

    return () => {
      cancelled = true;
      cancelAnimationFrame(raf);
      lenis?.destroy();
      document.removeEventListener("click", onClick);
    };
  }, [reduce]);
  return null;
}

const word: Variants = {
  hidden: { opacity: 0, y: "0.4em", filter: "blur(8px)" },
  show: (i: number) => ({
    opacity: 1,
    y: 0,
    filter: "blur(0px)",
    transition: { delay: i * 0.045, duration: 0.6, ease: [0.2, 0.7, 0.2, 1] },
  }),
};

/**
 * A headline that arrives a word at a time. Children may mix text and elements;
 * text splits on whitespace and each element counts as one word, so an emphasis
 * span stays whole instead of exploding into letters.
 */
export function WordReveal({
  children,
  as = "h2",
  className,
  style,
}: {
  children: React.ReactNode;
  as?: "h1" | "h2" | "h3" | "p";
  className?: string;
  style?: React.CSSProperties;
}) {
  const reduce = useReducedMotion();
  const parts: React.ReactNode[] = [];
  const push = (n: React.ReactNode) => {
    if (typeof n === "string") n.split(/(\s+)/).forEach((w) => w && parts.push(w));
    else parts.push(n);
  };
  (Array.isArray(children) ? children : [children]).forEach(push);
  const Tag = motion[as];
  let i = 0;
  return (
    <Tag
      className={className}
      style={style}
      initial={reduce ? "show" : "hidden"}
      whileInView="show"
      viewport={{ once: true, margin: "0px 0px -12% 0px" }}
    >
      {parts.map((p, k) =>
        typeof p === "string" && /^\s+$/.test(p) ? (
          p
        ) : (
          <motion.span
            key={k}
            custom={i++}
            variants={word}
            style={{ display: "inline-block", whiteSpace: "pre" }}
          >
            {p}
          </motion.span>
        ),
      )}
    </Tag>
  );
}

/** Rises and fades in once, when it first scrolls into view. */
export function Rise({
  children,
  delay = 0,
  className,
  style,
  as = "div",
  id,
}: {
  children: React.ReactNode;
  delay?: number;
  className?: string;
  style?: React.CSSProperties;
  as?: "div" | "section" | "article" | "li" | "p";
  id?: string;
}) {
  /*
    Scroll-triggered entrance. Do not "fix" this without reading the next paragraph.

    This was rewritten three times chasing a bug that did not exist. Sections of the
    landing page measured at opacity 0 in an automated browser, including the hero, and
    each rewrite -- an IntersectionObserver replacement, an rAF poll, then a pure CSS
    keyframe -- made the measurement worse rather than better.

    The cause was the harness: the tab was running with `document.hidden === true`, which
    pauses rAF and CSS animations but NOT IntersectionObserver. So `whileInView` below was
    the one approach that still fired there, and every replacement for it was strictly
    less observable in exactly that environment. Nothing was ever wrong for a real reader.

    The lesson is the one already in section 16's list: two measurements agreeing is not
    corroboration when they share a failure mode. Three mechanisms failing together was
    evidence about the harness, not about three bugs. Before changing this again, check
    `document.hidden` first.
  */
  const reduce = useReducedMotion();
  const Tag = motion[as];
  return (
    <Tag
      id={id}
      className={className}
      style={style}
      initial={reduce ? false : { opacity: 0, y: 28 }}
      whileInView={{ opacity: 1, y: 0 }}
      viewport={{ once: true, margin: "0px 0px -10% 0px" }}
      transition={{ duration: 0.7, delay: delay / 1000, ease: [0.2, 0.7, 0.2, 1] }}
    >
      {children}
    </Tag>
  );
}

/** A control that leans toward the pointer and springs back. Pointer only. */
export function Magnetic({
  children,
  strength = 0.22,
  className,
}: {
  children: React.ReactNode;
  strength?: number;
  className?: string;
}) {
  const ref = useRef<HTMLSpanElement>(null);
  const reduce = useReducedMotion();
  const x = useMotionValue(0);
  const y = useMotionValue(0);
  const sx = useSpring(x, { stiffness: 220, damping: 18, mass: 0.4 });
  const sy = useSpring(y, { stiffness: 220, damping: 18, mass: 0.4 });
  return (
    <motion.span
      ref={ref}
      className={className}
      style={{ display: "inline-flex", x: sx, y: sy }}
      onPointerMove={(e) => {
        if (reduce || !ref.current || e.pointerType !== "mouse") return;
        const r = ref.current.getBoundingClientRect();
        x.set((e.clientX - (r.left + r.width / 2)) * strength);
        y.set((e.clientY - (r.top + r.height / 2)) * strength);
      }}
      onPointerLeave={() => {
        x.set(0);
        y.set(0);
      }}
    >
      {children}
    </motion.span>
  );
}

/**
 * A figure that counts up to its value the first time it is seen.
 *
 * `format` receives the *interpolated* number, so a count of 76,763,022 ticks
 * through grouped thousands rather than through a bare integer. The final frame
 * is set from `value` exactly, never from the animation, so the number a reader
 * ends up looking at is the number we were given and not a rounding of it.
 */
export function Count({
  value,
  format = (n) => Math.round(n).toLocaleString("en-US"),
  duration = 1.1,
  className,
}: {
  value: number;
  format?: (n: number) => string;
  duration?: number;
  className?: string;
}) {
  const ref = useRef<HTMLSpanElement>(null);
  const seen = useInView(ref, { once: true, margin: "0px 0px -8% 0px" });
  const reduce = useReducedMotion();

  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    if (reduce || !seen || !Number.isFinite(value)) {
      el.textContent = Number.isFinite(value) ? format(value) : "—";
      return;
    }
    const controls = animate(0, value, {
      duration,
      ease: [0.2, 0.7, 0.2, 1],
      onUpdate: (v) => {
        el.textContent = format(v);
      },
      onComplete: () => {
        el.textContent = format(value);
      },
    });
    return () => controls.stop();
  }, [seen, value, reduce, duration, format]);

  // Rendered with the final text so server output and no-JS both read correctly.
  return (
    <span ref={ref} className={className}>
      {Number.isFinite(value) ? format(value) : "—"}
    </span>
  );
}
