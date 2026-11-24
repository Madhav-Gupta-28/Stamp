"use client";

import { Arrow, Box, G, Plate, Strike, T, useSteps } from "./Stage";

/*
  Picture one: what computes the payoff, and why nobody can swap it out.

  A three-by-two grid. The top row is the machine — a netlist, the thing that
  runs it, the number that comes out. The bottom row is the reason each of
  those can be trusted by somebody who has read none of them: the netlist has
  no opcode for the world, the interpreter has no owner, so the answer is the
  same for everybody forever.

  Read column by column it is "circuit → run → number". Read row by row it is
  "the machine, and why it cannot be got at". Both readings are true, which is
  the whole claim in one picture.
*/

const COL = [155, 450, 745]; // box centres
const X = [30, 325, 620];
const W = 250;

export function Machine() {
  const [ref, n] = useSteps<HTMLDivElement>(6, 480);
  const on = (i: number) => n > i;

  return (
    <div ref={ref}>
      <Plate
        viewBox="0 0 900 290"
        label="A payoff is a 784-byte netlist held as an NFT. It has no opcode that could read the clock, the caller or storage. TapeOut's interpreter runs it, and that interpreter's owner is the zero address, so the number it returns is the same for everyone forever."
        cap={
          <>
            Every figure here is read from X Layer. The owner is the one you can check fastest —{" "}
            <strong>
              <span className="mono">cast call 0xf70d1ed4…0991C &quot;owner()(address)&quot;</span>
            </strong>
            .
          </>
        }
      >
        {/* ── the netlist ───────────────────────────────────────────── */}
        <G on={on(0)}>
          <Box x={X[0]} y={30} w={W} h={104}>
            <T x={COL[0]} y={56} cls="mt-tiny mt-dim">THE NETLIST · AN NFT</T>
            <T x={COL[0]} y={92} cls="mt-big">784 bytes</T>
            <T x={COL[0]} y={116} cls="mt-tiny">112 gates · 24 in · 24 out</T>
          </Box>
        </G>

        <G on={on(1)}>
          <line x1={COL[0]} y1={134} x2={COL[0]} y2={158} className="m-stem" />
          <Box x={X[0]} y={158} w={W} h={104} tone="dead">
            <T x={COL[0]} y={182} cls="mt-tiny mt-dim">IT CANNOT ASK FOR</T>
            <T x={COL[0]} y={208} cls="mt-code mt-dead">TIMESTAMP</T>
            <Strike x={114} y={203} w={82} />
            <T x={COL[0]} y={230} cls="mt-code mt-dead">CALLER</T>
            <Strike x={128} y={225} w={54} />
            <T x={COL[0]} y={252} cls="mt-code mt-dead">SLOAD</T>
            <Strike x={132} y={247} w={46} />
          </Box>
        </G>

        {/* ── the interpreter ───────────────────────────────────────── */}
        <G on={on(2)}>
          <Arrow d="M 284 82 L 321 82" label="eval" lx={302} ly={70} />
          <Box x={X[1]} y={30} w={W} h={104} tone="subject">
            <T x={COL[1]} y={56} cls="mt-tiny mt-dim">TAPEOUT&rsquo;S INTERPRETER</T>
            <T x={COL[1]} y={92} cls="mt-big">eval()</T>
            <T x={COL[1]} y={116} cls="mt-tiny">runs the gates, nothing else</T>
          </Box>
        </G>

        <G on={on(3)}>
          <line x1={COL[1]} y1={134} x2={COL[1]} y2={158} className="m-stem" />
          <Box x={X[1]} y={158} w={W} h={104} tone="subject">
            <T x={COL[1]} y={182} cls="mt-tiny mt-dim">AND NOBODY CAN SWAP IT</T>
            <T x={COL[1]} y={210} cls="mt-code mt-floor">owner() = 0x000…000</T>
            <T x={COL[1]} y={234} cls="mt-tiny">renounced 22 Oct 2026</T>
            <T x={COL[1]} y={252} cls="mt-tiny mt-dim">there is no upgrade path left</T>
          </Box>
        </G>

        {/* ── the number ────────────────────────────────────────────── */}
        <G on={on(4)}>
          <Arrow d="M 579 82 L 616 82" />
          <Box x={X[2]} y={30} w={W} h={104}>
            <T x={COL[2]} y={56} cls="mt-tiny mt-dim">WHAT COMES BACK</T>
            <T x={COL[2]} y={92} cls="mt-big">one number</T>
            <T x={COL[2]} y={116} cls="mt-tiny">the weight w</T>
          </Box>
        </G>

        <G on={on(5)}>
          <line x1={COL[2]} y1={134} x2={COL[2]} y2={158} className="m-stem" />
          <Box x={X[2]} y={158} w={W} h={104}>
            <T x={COL[2]} y={182} cls="mt-tiny mt-dim">SO THE ANSWER IS</T>
            <T x={COL[2]} y={212} cls="mt-code">the same for everyone</T>
            <T x={COL[2]} y={240} cls="mt-tiny mt-dim">today, and in 2027</T>
          </Box>
        </G>
      </Plate>
    </div>
  );
}
