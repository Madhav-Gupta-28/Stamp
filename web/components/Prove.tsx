"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { usePublicClient } from "wagmi";
import type { PublicClient } from "viem";
import { NVDA_CIRCUIT_ID, STAMP_CPU, scanAddr } from "@/lib/chain";
import { num } from "@/lib/format";

/*
  "Proved on all 16,777,216 inputs" was a sentence for the whole build. Now it is a thing
  the reader watches happen.

  What makes it worth watching is WHICH bytes are proved. The netlist is read from the
  processor with `netlist(6)` the moment this mounts, so what the browser sweeps is the
  code the vault will actually execute at settlement -- not a fixture, not a copy in this
  repository, and not a Solidity model of the payoff. If someone swapped the circuit, this
  panel would prove the swapped one and say what broke.

  The work happens in a Worker. On the main thread the tab would lock for the duration and
  the progress bar -- the entire point -- would never paint.
*/

const STRIKE = 15_600; // $156.00 in cents, the constant compiled into circuit #6

/**
 * Just the two reads this needs.
 *
 * `tapeOutAbi` carries a `netlist(address)` belonging to the lens, which is a different
 * function with the same name — passing a circuit id to it would be a type error at best
 * and the wrong bytes at worst.
 */
const cpuAbi = [
  {
    inputs: [{ name: "id", type: "uint256" }],
    name: "netlist",
    outputs: [{ type: "bytes" }],
    stateMutability: "view",
    type: "function",
  },
  {
    inputs: [{ name: "id", type: "uint256" }],
    name: "circuitInfo",
    outputs: [
      { name: "nIn", type: "uint256" },
      { name: "nOut", type: "uint256" },
      { name: "nState", type: "uint256" },
      { name: "gates", type: "uint256" },
    ],
    stateMutability: "view",
    type: "function",
  },
] as const;

type State =
  | { k: "idle" }
  | { k: "reading" }
  | { k: "running"; checked: number; total: number; ms: number }
  | { k: "done"; checked: number; ms: number; gates: number }
  | { k: "bad"; why: string };

export default function Prove() {
  const client = usePublicClient();
  const [s, setS] = useState<State>({ k: "idle" });
  const worker = useRef<Worker | null>(null);

  useEffect(() => () => worker.current?.terminate(), []);

  const run = useCallback(async () => {
    if (!client) return;
    setS({ k: "reading" });
    try {
      const [netlist, info] = await Promise.all([
        client.readContract({
          address: STAMP_CPU,
          abi: cpuAbi,
          functionName: "netlist",
          args: [BigInt(NVDA_CIRCUIT_ID)],
        }),
        client.readContract({
          address: STAMP_CPU,
          abi: cpuAbi,
          functionName: "circuitInfo",
          args: [BigInt(NVDA_CIRCUIT_ID)],
        }),
      ]);

      const hex = netlist.slice(2);
      const bytes = new Uint8Array(hex.length / 2);
      for (let i = 0; i < bytes.length; i++) bytes[i] = parseInt(hex.substr(i * 2, 2), 16);

      const nIn = Number(info[0]);
      const nOut = Number(info[1]);

      worker.current?.terminate();
      const w = new Worker("/prove.js");
      worker.current = w;
      w.onmessage = (e) => {
        const d = e.data;
        if (d.error) return setS({ k: "bad", why: d.error });
        if (d.mismatch) {
          return setS({
            k: "bad",
            why: `the circuit disagrees at x = ${num(d.mismatch.x)}, output bit ${d.mismatch.bit}`,
          });
        }
        if (d.done) setS({ k: "done", checked: d.checked, ms: d.ms, gates: d.gates });
        else setS({ k: "running", checked: d.checked, total: d.total, ms: d.ms });
      };
      w.postMessage({ netlist: bytes.buffer, nIn, nOut, strike: STRIKE }, [bytes.buffer]);
    } catch (err) {
      setS({ k: "bad", why: err instanceof Error ? err.message : "the processor did not answer" });
    }
  }, [client]);

  const pct =
    s.k === "running" ? (s.checked / s.total) * 100 : s.k === "done" ? 100 : 0;

  return (
    <div className="prove">
      <div className="prove-top">
        <div>
          <span className="k">circuit #{NVDA_CIRCUIT_ID} · min(x, {num(STRIKE)})</span>
          <div className="prove-n mono">
            {s.k === "done" || s.k === "running" ? num(s.checked) : num(2 ** 24)}
            <span className="prove-of"> / {num(2 ** 24)} inputs</span>
          </div>
        </div>
        <button className="btn sm" type="button" onClick={run} disabled={s.k === "running" || s.k === "reading"}>
          {s.k === "idle" ? "Prove it now" : s.k === "reading" ? "Reading the chain…" : s.k === "running" ? "Proving…" : "Prove it again"}
        </button>
      </div>

      <div className="prove-bar" role="progressbar" aria-valuenow={Math.round(pct)} aria-valuemin={0} aria-valuemax={100}>
        <i className={s.k === "bad" ? "bad" : ""} style={{ width: `${pct}%` }} />
      </div>

      <p className="prove-foot">
        {s.k === "idle" && (
          <>
            The netlist is read from{" "}
            <a href={scanAddr(STAMP_CPU)} target="_blank" rel="noreferrer">the processor</a> first,
            so what gets proved is the code the vault will run — not a copy of it.
          </>
        )}
        {s.k === "reading" && <>Reading the netlist from the processor…</>}
        {s.k === "running" && <>{s.ms.toFixed(0)} ms elapsed, in a worker, on the bytes from the chain.</>}
        {s.k === "done" && (
          <>
            <span className="good">
              {num(s.checked)} / {num(s.checked)} ✓
            </span>{" "}
            · {s.ms.toFixed(0)} ms · {s.gates} gates · <strong>no input disagrees</strong>. Proved
            in this browser just now, against the netlist on chain.
          </>
        )}
        {s.k === "bad" && <span className="bad">{s.why}</span>}
      </p>
    </div>
  );
}
