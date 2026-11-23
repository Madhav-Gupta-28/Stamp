"use client";

import { useState } from "react";
import { scanAddr, scanTx } from "@/lib/chain";
import { short } from "@/lib/format";

/** An address, linked to the explorer, abbreviated but with the full value on hover. */
export function Addr({ a, full }: { a?: string | null; full?: boolean }) {
  if (!a) return <Dim />;
  return (
    <a className="mono" href={scanAddr(a)} target="_blank" rel="noreferrer" title={a}>
      {full ? a : short(a)}
    </a>
  );
}

export function Tx({ h, label }: { h: string; label?: string }) {
  return (
    <a className="mono" href={scanTx(h)} target="_blank" rel="noreferrer" title={h}>
      {label ?? short(h)}
    </a>
  );
}

/**
 * A value that was not read.
 *
 * This exists so that "missing" has exactly one appearance everywhere on the
 * site and can never be confused with zero. A solvency flag or a resting-leg
 * count that fails closed to 0 is a false statement; an em dash is an obvious
 * absence.
 */
export function Dim({ children }: { children?: React.ReactNode }) {
  return <span className="dim">{children ?? "—"}</span>;
}

/** A boolean rendered with a word as well as a colour. Never colour alone. */
export function YesNo({
  v,
  yes,
  no,
}: {
  v: boolean | null | undefined;
  yes: string;
  no: string;
}) {
  if (v === null || v === undefined) return <Dim />;
  return <span className={v ? "good" : "bad"}>{v ? yes : no}</span>;
}

/** A key over a value, for the readout grids. */
export function KV({
  k,
  children,
  small,
}: {
  k: string;
  children: React.ReactNode;
  small?: boolean;
}) {
  return (
    <div>
      <div className="k">{k}</div>
      <div className={small ? "v sm" : "v"}>{children}</div>
    </div>
  );
}

/** A row in a spec table. */
export function Row({ k, children }: { k: React.ReactNode; children: React.ReactNode }) {
  return (
    <tr>
      <th>{k}</th>
      <td>{children}</td>
    </tr>
  );
}

export function Copy({ text, label }: { text: string; label?: string }) {
  const [done, setDone] = useState(false);
  return (
    <button
      className="btn ghost sm"
      onClick={async () => {
        try {
          await navigator.clipboard.writeText(text);
          setDone(true);
          setTimeout(() => setDone(false), 1400);
        } catch {
          // Clipboard is blocked in some contexts. Say so rather than appear to work.
          setDone(false);
        }
      }}
    >
      {done ? "Copied" : (label ?? "Copy")}
    </button>
  );
}

/** A `cast` command with a copy button, for a reader who would rather not trust this page. */
export function Cast({ cmd }: { cmd: string }) {
  return (
    <div style={{ display: "flex", gap: 8, alignItems: "flex-start", marginTop: 10 }}>
      <pre style={{ flex: 1, margin: 0 }}>{cmd}</pre>
      <Copy text={cmd} />
    </div>
  );
}
