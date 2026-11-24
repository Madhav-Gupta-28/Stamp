"use client";


import { useQueryClient } from "@tanstack/react-query";
import { useChecks } from "@/lib/useStamp";
import type { CheckResult } from "@/lib/checks";
import { CHECKS } from "@/lib/checks";
import { Cast } from "./bits";

/**
 * The claims, re-checked in the reader's own browser while they read them.
 *
 * `./verify.sh` runs 84 of these in a terminal and is the real audit. But it
 * needs a clone, a toolchain and a few minutes, and the person we most need to
 * convince has none of those at the moment they are deciding whether to keep
 * reading. So thirteen of them run here, as live `eth_call`s from the visitor's
 * own machine with no server of ours in the path.
 *
 * Three states, never two. A check that cannot reach the chain is `unknown` and
 * is styled as a warning, because an endpoint being unreachable is not evidence
 * about the protocol — and a page that scored its own errors as passes would be
 * worth precisely nothing.
 */
export default function LiveChecks() {
  const { data, isFetching, refetch } = useChecks();
  const qc = useQueryClient();

  // Before the first answers arrive, show the checks that are *about* to run
  // with their expectations, so the page states what it will accept as a pass
  // before it has seen anything.
  const rows: CheckResult[] =
    data ??
    CHECKS.map((c) => ({
      id: c.id, claim: c.claim, expect: c.expect, cast: c.cast, why: c.why,
      got: "", state: "unknown" as const,
    }));

  const pass = data ? data.filter((r) => r.state === "pass").length : 0;
  const fail = data ? data.filter((r) => r.state === "fail").length : 0;
  const unknown = data ? data.filter((r) => r.state === "unknown").length : 0;

  return (
    <>
      <div className="row" style={{ justifyContent: "space-between", alignItems: "center" }}>
        <div>
          {data ? (
            <span className="eyebrow">
              {pass} of {data.length} passing
              {fail ? ` · ${fail} failing` : ""}
              {unknown ? ` · ${unknown} unreachable` : ""}
            </span>
          ) : (
            <span className="eyebrow">running {CHECKS.length} checks against mainnet…</span>
          )}
        </div>
        <button
          className="btn ghost sm"
          disabled={isFetching}
          onClick={() => {
            qc.removeQueries({ queryKey: ["checks"] });
            void refetch();
          }}
        >
          {isFetching ? "Checking…" : "Run them again"}
        </button>
      </div>

      {/* One line per check, with the reasoning and the command folded under
          it. Thirteen checks that each took five lines made the page that
          carries them five screens long, which is its own kind of dishonesty:
          nobody scrolls that far, so the evidence may as well not be there.
          The state, the claim and the figure the chain returned are what a
          reader scans; everything else is what they open when one surprises
          them. */}
      <div style={{ marginTop: 18 }}>
        {rows.map((r) => {
          const state = data ? r.state : "pending";
          return (
            <details className="vrow check" key={r.id}>
              <summary>
                <span className={`vstate ${state}`}>
                  {state === "pass" ? "pass" : state === "fail" ? "fail" : state === "unknown" ? "no answer" : "…"}
                </span>
                <span className="cl">{r.claim}</span>
                {r.got && <span className="got mono">{r.got}</span>}
              </summary>
              <div className="why">
                <p className="note" style={{ marginTop: 0 }}>
                  <span className="dim">expects</span> <span className="mono">{r.expect}</span>
                </p>
                {r.why && <p className="note">{r.why}</p>}
                <Cast cmd={r.cast} />
              </div>
            </details>
          );
        })}
      </div>
    </>
  );
}
