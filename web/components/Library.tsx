"use client";

import { STAMP_CPU, scanAddr } from "@/lib/chain";
import { num } from "@/lib/format";
import { useLibrary } from "@/lib/useStamp";

/**
 * The component library, paid for once.
 *
 * Circuit #5 is `min(a, b)` over 24-bit operands built from #3 and #4 as two
 * REF records and nothing else: 353 bytes, no gates of its own. It burned
 * **zero** transistors — so a library's cost falls on whoever published the
 * components and on nobody after — and `circuitInfo` still reports its fully
 * **resolved** 385 gates, so composition cannot be used to understate how large
 * a payoff function really is.
 *
 * Those two numbers are the whole economic argument, and they are read live
 * rather than quoted, because the second one is the surprising one.
 */
export default function Library() {
  const { data, isLoading } = useLibrary();
  return (
    <div className="wide">
      <table className="libtable">
        <thead>
          <tr>
            <th>Circuit</th>
            <th>Inputs</th>
            <th>Outputs</th>
            <th>Latches</th>
            <th>Gates</th>
          </tr>
        </thead>
        <tbody>
          {(data ?? []).map((c) => (
            <tr key={String(c.id)} className={c.id === 5n ? "hero" : undefined}>
              <td>
                <a href={scanAddr(STAMP_CPU)} target="_blank" rel="noreferrer">
                  #{String(c.id)} {c.name}
                </a>{" "}
                <span className="dim">— {c.note}</span>
              </td>
              <td>{c.nIn === null ? <span className="dim">—</span> : num(c.nIn)}</td>
              <td>{c.nOut === null ? <span className="dim">—</span> : num(c.nOut)}</td>
              <td>{c.nLatch === null ? <span className="dim">—</span> : num(c.nLatch)}</td>
              <td>{c.nGates === null ? <span className="dim">—</span> : num(c.nGates)}</td>
            </tr>
          ))}
          {isLoading && !data && (
            <tr>
              <td colSpan={5} className="dim">
                reading the processor…
              </td>
            </tr>
          )}
        </tbody>
      </table>
    </div>
  );
}
