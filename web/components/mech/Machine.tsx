"use client";

import { Rows } from "./Rows";

/*
  Picture one: why a stranger's payoff is safe to settle against unread.

  The argument is a comparison, so it is drawn as one. A contract can ask the
  chain anything it likes. A netlist has no word for any of it — not because
  we disabled something, but because the encoding has no opcode that could
  express the question. That is the row that is filled.
*/

export function Machine() {
  return (
    <Rows
      leftHead="You ask it"
      rightHead="And it answers"
      rows={[
        {
          left: <>a normal contract</>,
          ask: "what time is it?",
          right: <>Fine. Here is the clock.</>,
        },
        {
          left: <>a normal contract</>,
          ask: "who is calling?",
          right: <>Fine. Here is the caller.</>,
        },
        {
          left: (
            <>
              {"a "}
              <strong>chip</strong>
            </>
          ),
          ask: "either question",
          right: <>It has no word for time, or for you, or for storage.</>,
          tone: "key",
        },
      ]}
      cap={
        <>
          112 gates. 784 bytes. There is no opcode in a netlist that could{" "}
          <em>express</em> the question — so a payoff a stranger wrote is one{" "}
          <strong>nobody has to review</strong>.
        </>
      }
    />
  );
}
