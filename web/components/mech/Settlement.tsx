"use client";

import { Rows } from "./Rows";

/*
  Picture three: who closes it, given that this design refuses to have a keeper.

  Read as a column the left side is "a keeper / anyone / nobody", which is the
  whole space of possibilities. Every one of them has an answer, and the filled
  row is the one that does the work: settlement is a thing any passer-by can
  do once, not a job somebody has been trusted with.
*/

export function Settlement() {
  return (
    <Rows
      leftHead="Who closes it"
      rightHead="What actually happens"
      rows={[
        {
          left: (
            <>
              {"a "}
              <span className="strike">keeper</span>
            </>
          ),
          ask: "watches the price",
          right: <>There isn&rsquo;t one. Nothing here watches anything.</>,
          tone: "dead",
        },
        {
          left: <>anyone at all</>,
          ask: "names a reading",
          right: <>Settles it, once — and a closer reading replaces theirs.</>,
          tone: "key",
        },
        {
          left: <>nobody, ever</>,
          ask: "never shows up",
          right: <>A weight agreed in advance applies. It cannot hang.</>,
          tone: "warm",
        },
      ]}
      cap={
        <>
          Even a barrier — &ldquo;has it <em>ever</em> touched B&rdquo; — is a function of four
          named readings, so one transaction settles it. On this real path{" "}
          <span className="mono">t2</span> at <strong>$63,210</strong> knocked it out.
        </>
      }
    />
  );
}
