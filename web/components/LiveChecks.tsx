"use client";

import { useState } from "react";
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
  const [open, setOpen] = useState<string | null>(null);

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

      <div style={{ marginTop: 18 }}>
        {rows.map((r) => {
          const state = data ? r.state : "pending";
          return (
            <div className="vrow" key={r.id}>
              <div className="vhead">
                <span className={`vstate ${state}`}>
                  {state === "pass" ? "pass" : state === "fail" ? "fail" : state === "unknown" ? "no answer" : "…"}
                </span>
                <div style={{ flex: 1 }}>
                  <div style={{ fontWeight: 500 }}>{r.claim}</div>
                  <div className="note" style={{ marginTop: 4 }}>
                    <span className="dim">expects</span> <span className="mono">{r.expect}</span>
                    {r.got && (
                      <>
                        {" · "}
                        <span className="dim">got</span> <span className="mono">{r.got}</span>
                      </>
                    )}
                  </div>
                  {r.why && (
                    <p className="note" style={{ marginTop: 8, marginBottom: 0 }}>
                      {r.why}
                    </p>
                  )}
                  <button
                    className="btn ghost sm"
                    style={{ marginTop: 10 }}
                    onClick={() => setOpen(open === r.id ? null : r.id)}
                  >
                    {open === r.id ? "Hide the call" : "Don’t trust this page — run it yourself"}
                  </button>
                  {open === r.id && <Cast cmd={r.cast} />}
                </div>
              </div>
            </div>
          );
        })}
      </div>
    </>
  );
}
