"use client";

import { useMemo, useState } from "react";
import { num } from "@/lib/format";
import { TAPEOUT_OKB, useOkbUsd } from "@/components/TapeCost";

/*
  Pick your own strike.

  This exists because the protocol already allowed it and the site did not show it.
  `StampFactory.create` is `external` with no access control at all -- no owner, no asset
  registry, no instrument registry -- so anybody may create a series against any circuit on
  any TapeOut processor. The strike was never ours to choose; we had just never built the
  surface that says so.

  A strike is not a parameter. It is a CONSTANT COMPILED INTO A NETLIST, which is why this
  component talks about taping one out rather than typing one in. Every figure below is the
  real compiler's output on this machine, not an estimate:

      python3 -I tools/compile_instruments.py build --circuit collar --strike 15600 --bits 24
        gates       112
        transistors 112  = 0.00112 OKB
        tape-out    0.0013 OKB

  The gate count is 112 for ANY strike, because a comparator against a compile-time constant
  specialises the same way whatever the constant is. So a new strike does not get more
  expensive as the number grows, and the hundredth one costs what the first did.
*/

/** 24-bit observation window, prices carried in cents. */
const BITS = 24;
const CAP = 2 ** BITS - 1; // 16,777,215 cents = $167,772.15
const GATES = 112; // measured by the compiler, and constant across strikes

/**
 * Strikes already taped out, so the answer says what is free and what is not.
 *
 * The value type carries `| undefined` deliberately. This project does not compile with
 * `noUncheckedIndexedAccess`, so a plain `Record<number, T>` lookup is typed `T` and never
 * `T | undefined` -- which told the compiler that the "not taped out yet" branch below was
 * unreachable, and it narrowed the whole result to `never`. The missing case is the common
 * one here, so it is in the type.
 */
const EXISTING: Record<number, { id: number; what: string } | undefined> = {
  5_000_000: { id: 2, what: "the $50,000 bitcoin collar" },
};

export default function StrikePicker() {
  const [raw, setRaw] = useState("156.00");

  const r = useMemo(() => {
    const dollars = Number(raw);
    if (!raw.trim() || !Number.isFinite(dollars) || dollars <= 0) {
      return { ok: false as const, why: "A strike is a price, so it has to be a positive number." };
    }
    // Cents, because an instrument on an 8-decimal feed declares expo -2: the scaling is a
    // division by 1e6, so $156.00 is what the circuit sees as 15,600.
    const cents = Math.round(dollars * 100);
    if (Math.abs(dollars * 100 - cents) > 1e-9) {
      return { ok: false as const, why: "A cent is the smallest unit this width can express." };
    }
    if (cents > CAP) {
      return {
        ok: false as const,
        why: `${BITS} bits carries prices up to $${num(Math.floor(CAP / 100))}. Above that an instrument declares more bits, which is a different circuit shape rather than a bigger number.`,
      };
    }
    return { ok: true as const, dollars, cents, existing: EXISTING[cents] };
  }, [raw]);

  // This was a hardcoded 81.26, annotated "read from Chainlink OKB/USD on 2026-11-25" --
  // a measurement with an expiry date, written as though it were a constant. It is the
  // feed now, and the dollar figure simply does not render if the feed will not answer.
  const okb = useOkbUsd();
  const usd = okb === null ? null : (TAPEOUT_OKB * okb).toFixed(2);

  return (
    <div className="panel">
      <div className="row" style={{ alignItems: "flex-end" }}>
        <div className="field">
          <label htmlFor="strike">Your strike, in dollars</label>
          <input
            id="strike"
            type="text"
            inputMode="decimal"
            autoComplete="off"
            value={raw}
            onChange={(e) => setRaw(e.target.value)}
          />
        </div>
        <div className="field" style={{ flex: "0 0 auto" }}>
          <span className="k">keep below · sell above</span>
          <span className="v sm" style={{ color: "var(--muted)" }}>
            a collar on any asset
          </span>
        </div>
      </div>

      {!r.ok ? (
        <div className="err" style={{ marginTop: 16 }}>
          {r.why}
        </div>
      ) : (
        <>
          <div className="readout" style={{ marginTop: 16 }}>
            <div>
              <div className="k">the circuit this compiles to</div>
              <div className="v sm mono">min(x, {num(r.cents)})</div>
            </div>
            <div>
              <div className="k">its size</div>
              <div className="v sm mono">{GATES} gates</div>
            </div>
            <div>
              <div className="k">transistors to burn</div>
              <div className="v sm mono">{GATES}</div>
            </div>
            <div>
              <div className="k">what that costs</div>
              <div className="v sm floor">
                {TAPEOUT_OKB} OKB{usd ? ` · $${usd}` : ""}
              </div>
            </div>
          </div>

          <div className="log" style={{ marginTop: 14 }}>
            {r.existing ? (
              <>
                <span className="good">Already taped out.</span> This is circuit #{r.existing.id} —{" "}
                {r.existing.what}. Using it costs you <strong>nothing</strong>, and up to 0.50% of
                anything minted against it goes to whoever taped it out.
              </>
            ) : (
              <>
                <span className="dim">Not taped out yet.</span> Nobody has made a $
                {r.dollars.toLocaleString("en-US", { minimumFractionDigits: 2 })} collar on this
                processor. Making it costs{" "}
                <strong>{usd ? `$${usd}` : `${TAPEOUT_OKB} OKB`}</strong> once and it exists
                forever —
                and <strong>you</strong> would hold its NFT, so every instrument anyone later
                builds on your strike pays you up to 0.50%.
              </>
            )}
          </div>

          <p className="note" style={{ marginTop: 14, maxWidth: "66ch" }}>
            {/* The figure is computed, never written out as a word. An earlier draft said
                "fifteen cents", which was true when OKB was $112 and is not now that the feed
                says $81.26. A price in prose is a price that goes stale quietly. */}
            A strike is a constant <em>compiled into a netlist</em>, not a field in a config. That
            is why it costs <strong>{usd ? `$${usd}` : `${TAPEOUT_OKB} OKB`}</strong> rather than
            nothing — and why it is permanent,
            public, and earns for whoever paid for it.{" "}
            <strong>
              The factory has no owner and no whitelist, so none of this needs our permission.
            </strong>
          </p>
        </>
      )}
    </div>
  );
}
