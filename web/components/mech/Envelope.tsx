"use client";

import { Rows } from "./Rows";

/*
  Picture two: what the money is allowed to do, whatever the chip says.

  Three answers from the chip — one sensible, one absurd, one meaningless —
  and the same bounded outcome each time. The filled row is the absurd one,
  because that is the case a reader is actually worried about: it is the one
  where a payoff author could try to take more than there is.
*/

export function EnvelopeMech() {
  return (
    <Rows
      leftHead="The chip says"
      rightHead="The vault pays"
      rows={[
        {
          left: <span className="mono">84%</span>,
          ask: "a sane answer",
          right: <>84 to the floor, 16 to the upside.</>,
        },
        {
          left: <span className="mono">900,000%</span>,
          ask: "an absurd answer",
          right: <>Still 100 to the floor. There is no more than all of it.</>,
          tone: "key",
        },
        {
          left: <span className="mono">garbage</span>,
          ask: "no answer at all",
          right: <>Still a split. Never a withdrawal.</>,
        },
      ]}
      cap={
        <>
          The vault clamps it <strong>outside</strong> the chip —{" "}
          <span className="mono">w = min(num, den) × 1e18 / den</span> — so dividing the deposit in
          two is the only thing any payoff can ever do. The author&rsquo;s fee is capped at{" "}
          <strong>0.50%</strong> in the same arithmetic.
        </>
      }
    />
  );
}
