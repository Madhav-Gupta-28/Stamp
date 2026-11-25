"use client";

import Link from "next/link";

/*
  What holds even if we disappear.

  Every line here is a property of deployed code rather than a policy, which is the only
  kind of promise worth printing: a policy is a thing a team can change its mind about on a
  Tuesday. Each one is also checked by ./verify.sh or by the live checks on /verify, so the
  claim and its test ship together.

  The last card is the uncomfortable one and it stays in. A page that lists six guarantees
  and quietly omits the one exception is doing marketing; listing the exception beside them
  is the only thing that makes the other five believable.
*/

const P: ReadonlyArray<{ h: string; b: React.ReactNode; bad?: boolean }> = [
  {
    h: "Nothing here has an owner",
    b: (
      <>
        Not the factory, not a series, not the interpreter — TapeOut&rsquo;s circuit beacon has
        had its ownership renounced. There is no admin key, no upgrade path and no pause, so
        there is no decision left for anyone to make about your position.
      </>
    ),
  },
  {
    h: "The terms are in the address",
    b: (
      <>
        A series is deployed with CREATE2 from a digest of its own terms. Change any of them
        and it is a different address, so &ldquo;the terms did not change&rdquo; is arithmetic
        rather than a claim.
      </>
    ),
  },
  {
    h: "The payoff was proved before it was paid for",
    b: (
      <>
        All 16,777,216 inputs, and you can re-run the sweep against the on-chain netlist in
        your own browser in about a tenth of a second.
      </>
    ),
  },
  {
    h: "Solvent by construction",
    b: (
      <>
        Floor + Upside = the deposit at every price. There is no borrow and no counterparty, so
        there is nothing a price move can liquidate — and both settled series conserved to the
        unit.
      </>
    ),
  },
  {
    h: "If this site disappears, nothing stops",
    b: (
      <>
        The page holds no keys, runs no backend and stores nothing. Every figure on it is an{" "}
        <span className="mono">eth_call</span> you can make yourself, and taking, minting,
        cancelling and claiming are all callable straight from the chain with{" "}
        <span className="mono">cast</span>.
      </>
    ),
  },
  {
    h: "What we cannot promise",
    bad: true,
    b: (
      <>
        Series #4 settles against a price <strong>we publish</strong>, because every
        third-party equity feed on X Layer is paywalled or absent. The key cannot choose which
        price settles — anyone may replace a settlement with a reading closer to the declared
        instant — but it chooses which prices exist, and that is a weaker guarantee than series
        #1&ndash;#3 have. <Link href="/verify#oracle">All eight routes we tried.</Link>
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
