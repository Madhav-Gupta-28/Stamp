"use client";

/*
  What a shareholder can actually do, and what each choice costs them.

  The product was explained here for weeks as a mechanism -- "split a deposit into a floor
  and the upside" -- which tells somebody what it DOES and never once why they would want
  it. This table is the missing half. Every row is a real alternative a holder has today,
  priced by what it takes away from them.

  The lending row is not a straw man. NVDAx is live collateral on Kamino, NestUSD (65%
  LTV), Kraken's vaults and Bybit, and every one of those carries a liquidation. None of
  them is on X Layer, which is why the row says so.

  The last row is the only one with nothing in the "what it costs you" column, and that is
  the argument: Floor + Upside = the deposit at every price, so the vault is solvent by
  construction. There is no debt, so there is nothing a price move can liquidate.
*/

const ROWS: ReadonlyArray<{
  what: string;
  keeps: string;
  costs: string;
  bad?: boolean;
}> = [
  {
    what: "Hold it",
    keeps: "all of the upside",
    costs: "all of the downside, with no protection at any price",
    bad: true,
  },
  {
    what: "Sell it",
    keeps: "cash, today",
    costs: "the position — you are out, and you cannot be half out",
    bad: true,
  },
  {
    what: "Borrow against it",
    keeps: "the shares, plus cash",
    costs: "a debt that can be liquidated — and on X Layer, no lender takes it at all",
    bad: true,
  },
  {
    what: "Split it",
    keeps: "whichever half you want, and cash for the other",
    costs: "the half you sold, and nothing beyond it — there is no debt to liquidate",
  },
];

export default function Options() {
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
    <div className="opts">
      <div className="opts-head" aria-hidden>
        <span>What you can do with a share</span>
        <span>What you keep</span>
        <span>What it costs you</span>
      </div>
      {ROWS.map((r) => (
        <div key={r.what} className={`opts-row${r.bad ? "" : " win"}`}>
          <span className="opts-what">
            {r.bad ? null : <em aria-hidden>new</em>}
            {r.what}
          </span>
          <span className="opts-keep">{r.keeps}</span>
          <span className={r.bad ? "opts-cost bad" : "opts-cost good"}>{r.costs}</span>
        </div>
      ))}
    </div>
  );
}
