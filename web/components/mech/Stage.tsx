"use client";

import { useEffect, useRef, useState } from "react";
import { useInView } from "motion/react";
import { useReducedMotion } from "@/components/Motion";

/*
  A diagram that draws itself, once, and then stays drawn.

  The version before this one was a carousel: six steps that cross-faded, each
  replacing the last, with a rail of buttons beside a caption that swapped. It
  was wrong in a way that only shows up with a real reader in front of it. A
  judge looks at a figure for two seconds. A carousel gives them one sixth of
  the argument and an invitation to click — so the picture they take away is a
  fragment, and the fragment is whichever step the timer happened to be on.

  Everything here is CUMULATIVE instead. Steps arrive about every half second,
  nothing ever leaves, and after roughly two and a half seconds the whole
  mechanism is on screen as one still picture that explains itself with no
  motion at all. Early is a glimpse of the real thing; late is the real thing.

  Which also answers "more animation, or none": at rest it is a static diagram,
  and the movement exists only to show a reader the order to read it in.
*/

/**
 * Reveal `count` steps in order once the figure scrolls into view.
 *
 * Returns the ref to attach and how many steps are showing. Reduced motion
 * jumps straight to all of them — the end state is the complete figure, so
 * there is nothing a reader who wants no movement has to miss.
 */
export function useSteps<T extends HTMLElement>(count: number, every = 520) {
  const ref = useRef<T>(null);
  const seen = useInView(ref, { once: true, margin: "0px 0px -12% 0px" });
  const reduce = useReducedMotion();
  const [n, setN] = useState(0);

  useEffect(() => {
    if (reduce) {
      setN(count);
      return;
    }
    if (!seen) return;
    let i = 0;
    const id = setInterval(() => {
      i += 1;
      setN(i);
      if (i >= count) clearInterval(id);
    }, every);
    return () => clearInterval(id);
  }, [seen, count, every, reduce]);

  return [ref, n] as const;
}

/**
 * A group that fades in when its step arrives.
 *
 * A plain CSS transition on an SVG group, not a per-element spring. Three
 * reasons: it is one property on one node, it cannot get out of step with its
 * siblings, and `prefers-reduced-motion` already turns it off in the stylesheet
 * rather than through a hook in every scene.
 */
export function G({
  on,
  children,
  delay = 0,
}: {
  on: boolean;
  children: React.ReactNode;
  delay?: number;
}) {
  return (
    <g
      opacity={on ? 1 : 0}
      style={{ transition: `opacity .45s ease ${delay}ms` }}
      aria-hidden={!on}
    >
      {children}
    </g>
  );
}

/** A labelled box. `tone` picks the role: plain, the subject, or a dead end. */
export function Box({
  x,
  y,
  w,
  h,
  tone = "plain",
  children,
}: {
  x: number;
  y: number;
  w: number;
  h: number;
  tone?: "plain" | "subject" | "dead" | "floor" | "upside";
  children?: React.ReactNode;
}) {
  return (
    <g>
      <rect x={x} y={y} width={w} height={h} rx={9} className={`mb mb-${tone}`} />
      {children}
    </g>
  );
}

/** Text. Centred unless told otherwise. */
export function T({
  x,
  y,
  children,
  cls = "",
  anchor = "middle",
}: {
  x: number;
  y: number;
  children: React.ReactNode;
  cls?: string;
  anchor?: "middle" | "start" | "end";
}) {
  return (
    <text x={x} y={y} textAnchor={anchor} className={`mt ${cls}`}>
      {children}
    </text>
  );
}

/** A connector with a head, and optionally a word riding above it. */
export function Arrow({
  d,
  label,
  lx,
  ly,
  tone = "plain",
}: {
  d: string;
  label?: string;
  lx?: number;
  ly?: number;
  tone?: "plain" | "dead";
}) {
  return (
    <g>
      <path d={d} className={`ma ma-${tone}`} markerEnd={`url(#arw-${tone})`} />
      {label && lx != null && ly != null && (
        <text x={lx} y={ly} textAnchor="middle" className="mt mt-tiny">
          {label}
        </text>
      )}
    </g>
  );
}

/** The marker defs every scene needs. Rendered once per scene. */
export function Defs() {
  return (
    <defs>
      {(["plain", "dead"] as const).map((tone) => (
        <marker
          key={tone}
          id={`arw-${tone}`}
          viewBox="0 0 10 10"
          refX="9"
          refY="5"
          markerWidth="7"
          markerHeight="7"
          orient="auto-start-reverse"
        >
          <path d="M0,1 L9,5 L0,9 z" className={`ma-head ma-head-${tone}`} />
        </marker>
      ))}
    </defs>
  );
}

/** A rule through something that cannot happen. */
export function Strike({ x, y, w }: { x: number; y: number; w: number }) {
  return <line x1={x} y1={y} x2={x + w} y2={y} className="m-strike" />;
}

/**
 * The frame: the picture, then one sentence under it.
 *
 * The caption is markup rather than a thing the SVG draws, so it is readable to
 * a screen reader, selectable, and still there on a printout — where an SVG
 * mid-transition says nothing at all. `label` is the whole figure in a sentence
 * for anyone who will never see it.
 */
export function Plate({
  label,
  viewBox,
  children,
  cap,
}: {
  label: string;
  viewBox: string;
  children: React.ReactNode;
  cap?: React.ReactNode;
}) {
  return (
    <figure className="plate" style={{ margin: 0 }}>
      <svg viewBox={viewBox} preserveAspectRatio="xMidYMid meet" role="img" aria-label={label}>
        <Defs />
        {children}
      </svg>
      {cap && <figcaption className="cap">{cap}</figcaption>}
    </figure>
  );
}
