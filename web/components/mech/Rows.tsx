"use client";

import { useSteps } from "./Stage";

/*
  A figure that is an argument, not an illustration.

  Two columns: a thing on the left, what actually happens to it on the right,
  and the question that connects them riding on a dashed run between. Rows
  arrive one at a time and stay. Exactly ONE row is filled, and that row is the
  whole point of the figure — the eye lands on it first and the rest of the
  rows exist to make it mean something.

  Written in HTML rather than SVG. An SVG diagram is a fixed drawing: its text
  does not wrap, it has to be scaled or scrolled on a phone, and it cannot be
  selected, searched or read by a translation tool. None of these figures need
  to be drawings — they are tables with an opinion.
*/

export type RowSpec = {
  /** The subject. Short — two or three words. */
  left: React.ReactNode;
  /** What is being asked of it, in small capitals on the connector. */
  ask: string;
  /** The answer. One sentence at most. */
  right: React.ReactNode;
  /** `key` fills it navy (the claim), `warm` amber (a consequence), `dead` greys it out. */
  tone?: "plain" | "key" | "warm" | "dead";
};

export function Rows({
  leftHead,
  rightHead,
  rows,
  cap,
}: {
  leftHead: string;
  rightHead: string;
  rows: readonly RowSpec[];
  cap?: React.ReactNode;
}) {
  // 900ms, not 620. A row arriving is a claim being made, and three claims
  // in under two seconds is a slideshow rather than an argument.
  const [ref, n] = useSteps<HTMLElement>(rows.length, 900);

  return (
    <figure className="plate rows" ref={ref} style={{ margin: 0 }}>
      <div className="rows-head">
        <span>{leftHead}</span>
        <span>{rightHead}</span>
      </div>

      {rows.map((r, i) => (
        <div className={"rows-row" + (n > i ? " in" : "")} key={i}>
          {/* Wrapped in one span on purpose. `.rows-box` is a flex container
              so the text can sit vertically centred, and flex layout trims the
              whitespace around each item — which turned `a <strong>chip</strong>`
              into "achip". One child means one flex item, and the text inside
              it flows normally again. */}
          <div className="rows-box">
            <span>{r.left}</span>
          </div>
          <div className="rows-link" aria-hidden>
            <span className="rows-ask">{r.ask}</span>
            <i />
          </div>
          <div className={`rows-box rows-ans ${r.tone ?? "plain"}`}>
            <span>{r.right}</span>
          </div>
        </div>
      ))}

      {cap && <figcaption className="cap">{cap}</figcaption>}
    </figure>
  );
}
