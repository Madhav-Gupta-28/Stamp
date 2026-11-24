"use client";

import { Arrow, Box, G, Plate, T, useSteps } from "./Stage";

/*
  Picture three: how it settles, given that nobody is in charge of it.

  The top row is the trade — two people who disagree about a price, not a pool
  and not a liquidity assumption. The reason is measured rather than aesthetic:
  there is 0.311 NVDAx across every Uniswap v4 pool on X Layer, so a vault that
  hands you two tokens and assumes you can sell one is assuming something false
  here.

  Everything below the row is what you must do INSTEAD of having a keeper: make
  the observation instant a term rather than a thing somebody watches for, let
  anyone name the reading, let anyone replace it with a closer one, and answer
  in advance the case where nobody ever shows up.
*/

export function Settlement() {
  const [ref, n] = useSteps<HTMLDivElement>(5, 540);
  const on = (i: number) => n > i;

  return (
    <div ref={ref}>
      <Plate
        viewBox="0 0 900 330"
        label="A maker deposits collateral and keeps the floor claim; a taker pays the ask and keeps the upside. When it settles is a term of the instrument. Anyone may name a feed round inside a declared two-sided window, anyone may replace it with a closer reading, and if nobody ever settles a weight agreed in advance applies."
        cap={
          <>
            A barrier looks like something you must watch. Over four named instants it is a function
            of four readings — on this real path <span className="mono">t2</span> at{" "}
            <strong>$63,210</strong> knocked it out, in one transaction, with no keeper anywhere.
          </>
        }
      >
        {/* ── the trade ─────────────────────────────────────────────── */}
        <G on={on(0)}>
          <Box x={30} y={30} w={240} h={100}>
            <T x={150} y={56} cls="mt-tiny mt-dim">THE MAKER</T>
            <T x={150} y={86} cls="mt-code">deposits collateral</T>
            <T x={150} y={110} cls="mt-code mt-floor">keeps the floor</T>
          </Box>
          <Arrow d="M 274 80 L 326 80" label="open" lx={300} ly={68} />
          <Box x={330} y={30} w={240} h={100} tone="subject">
            <T x={450} y={56} cls="mt-tiny mt-dim">THE VAULT</T>
            <T x={450} y={88} cls="mt-mono-lg">two claims</T>
            <T x={450} y={112} cls="mt-tiny">no pool · no AMM · no keeper</T>
          </Box>
          <Arrow d="M 574 80 L 626 80" label="take" lx={600} ly={68} />
          <Box x={630} y={30} w={240} h={100}>
            <T x={750} y={56} cls="mt-tiny mt-dim">THE TAKER</T>
            <T x={750} y={86} cls="mt-code">pays the ask</T>
            <T x={750} y={110} cls="mt-code mt-upside">keeps the upside</T>
          </Box>
        </G>

        {/* ── when, as a term ───────────────────────────────────────── */}
        <G on={on(1)}>
          <line x1={450} y1={130} x2={450} y2={162} className="m-instant" />
          <rect x={350} y={166} width={200} height={54} rx={6} className="m-window" />
          <T x={450} y={190} cls="mt-code">observeAt</T>
          <T x={450} y={210} cls="mt-tiny">± a declared window</T>
        </G>

        {/* ── anyone names a reading ────────────────────────────────── */}
        <G on={on(2)}>
          <line x1={60} y1={262} x2={600} y2={262} className="m-axis" />
          <T x={60} y={244} cls="mt-tiny mt-dim" anchor="start">anyone may settle · nobody has to</T>
          <circle cx={390} cy={262} r={7} className="m-pt" />
          <T x={390} y={288} cls="mt-tiny">a round somebody names</T>
        </G>

        {/* ── anyone may beat it ────────────────────────────────────── */}
        <G on={on(3)}>
          <path d="M 398 250 Q 452 228 506 250" className="ma" markerEnd="url(#arw-plain)" />
          <circle cx={512} cy={262} r={7} className="m-pt m-pt-win" />
          <T x={512} y={310} cls="mt-tiny mt-floor">a closer reading replaces it</T>
        </G>

        {/* ── and if nobody ever comes ──────────────────────────────── */}
        <G on={on(4)}>
          <Arrow d="M 606 262 L 634 262" />
          <Box x={638} y={234} w={232} h={56} tone="upside">
            <T x={754} y={258} cls="mt-code mt-upside">fallback weight</T>
            {/* Short enough to fit 232px at 12.5px mono. The longer wording ran
                past the box edge, which reads as a bug in the one figure arguing
                that nothing here is left to chance. */}
            <T x={754} y={278} cls="mt-tiny">after a declared delay</T>
          </Box>
        </G>
      </Plate>
    </div>
  );
}
