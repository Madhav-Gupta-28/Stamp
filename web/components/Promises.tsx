"use client";

import Link from "next/link";

/*
  What holds even if we disappear.

  Every line here is a property of deployed code rather than a policy, which is the only
  kind of promise worth printing: a policy is a thing a team can change its mind about on a
  Tuesday. Each one is also checked by ./verify.sh or by the live checks on /proof, so the
  claim and its test ship together.

  The "if this site disappears" card used to answer with what the page does NOT have -- no keys,
  no backend, no storage. True, and still an argument. Since 30 November it can answer with
  something a reader can open instead: the application is published into circuit #2's ERC-6551
  container, so the claim is checkable rather than asserted. Every action remains callable with
  `cast` regardless, which is what ./verify.sh and the README cover.

  It said "all 53 files" and the chain held 55, because an optimisation pass split a chunk and
  the sentence did not follow. The count is not stated here any more: it changes on every
  republish, and the two places that DO state it -- ./verify.sh and deweb.json -- both read it
  rather than carry it. A figure a page cannot keep true is worse than no figure.

  The last card is the uncomfortable one and it stays in. A page that lists six guarantees
  and quietly omits the one exception is doing marketing; listing the exception beside them
  is the only thing that makes the other five believable.
*/

const P: ReadonlyArray<{ h: string; b: React.ReactNode; bad?: boolean }> = [
  {
    h: "Nothing here has an owner",
    b: (
      <>
        No admin key, no upgrade, no pause &mdash; and the interpreter&rsquo;s beacon is
        renounced.
      </>
    ),
  },
  {
    h: "The terms are in the address",
    b: (
      <>
        Deployed with CREATE2 from a digest of its own terms. &ldquo;Unchanged&rdquo; is
        arithmetic.
      </>
    ),
  },
  {
    h: "The payoff was proved before it was paid for",
    b: (
      <>
        All 16,777,216 inputs, <Link href="/proof">re-runnable against the on-chain
        netlist</Link> in your browser.
      </>
    ),
  },
  {
    h: "Solvent by construction",
    b: (
      <>
        Floor + Upside = the deposit at every price. No borrow, so nothing to liquidate.
      </>
    ),
  },
  {
    h: "If this site disappears, nothing stops",
    b: (
      <>
        Because it has not got a host to lose:{" "}
        <a href="https://2-2-436.tapekit.org/" target="_blank" rel="noreferrer">
          tape://2.2.436.tape
        </a>{" "}
        is every file of it, in a circuit&rsquo;s own container on X Layer.
      </>
    ),
  },
  {
    h: "What we cannot promise",
    bad: true,
    b: (
      <>
        Series #4 settles against a price <strong>we publish</strong>.{" "}
        <Link href="/proof#oracle">All eight routes we tried.</Link>
      </>
    ),
  },
];

export default function Promises() {
  return (
    /*
      Deliberately NOT wrapped in <Rise>.

      This content was gated on `whileInView`, and it never arrived for a reader who
      jumps rather than scrolls -- a deep link, Cmd+End, or a judge dragging the
      scrollbar. The observer fires when an element ENTERS the viewport, so a jump
      straight past it leaves every child at the initial opacity: 0 forever. The table
      was simply invisible on the live site, and the measurement said so (`.opts-row`
      computed opacity 0 at every card after a jumped scroll, 1 after a gradual one).

      An entrance animation is worth nothing against content that may not appear. This
      is the argument for the product and the list of what holds without us; both are
      static, and the page has plenty of motion elsewhere.
    */
    <div className="promises">
      {P.map((p) => (
        <div key={p.h} className={`promise${p.bad ? " warn" : ""}`}>
          <h3>{p.h}</h3>
          <p>{p.b}</p>
        </div>
      ))}
    </div>
  );
}
