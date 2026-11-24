"use client";

import { useQuery } from "@tanstack/react-query";
import { usePublicClient } from "wagmi";
import type { PublicClient } from "viem";
import { feedAbi } from "@/lib/abi";
import { fromUnits, num } from "@/lib/format";
import type { Series } from "@/lib/reads";

/*
  The exponent, shown rather than described.

  ARCHITECTURE.md section 14 item 16 is the project's most uncomfortable open
  limit: a mis-declared `expo` settles PLAUSIBLY rather than failing loudly, and
  the lens cannot catch it — because `StampLens` sweeps the already-scaled
  value, so its payoff curve looks identical whichever exponent was declared.
  Declare it wrong and a real price pins to `cap`, the series settles at
  `min(cap, strike) / cap`, and nothing anywhere says a word.

  The fix named in that item is this component: sweep the FEED's domain instead
  and show the scaled value beside the price, so anybody can see
  "$59,425.28 -> 5,942,528" before they trade.

  It is arithmetic a reader can do themselves:

      shift  = feed.decimals() + expo
      scaled = answer / 10**shift      then clamped to cap

  Both inputs are read live — the feed's own `decimals()` and `latestRoundData()`
  — and `expo` and `cap` come from the instrument's terms, which are in the
  digest and therefore in its address. So this cannot flatter a mis-declared
  instrument: if the scaled value is pinned to the cap, it says so.
*/

export default function ScaleCheck({ s }: { s: Series }) {
  const client = usePublicClient();
  const src = s.sources[0];

  const { data, error } = useQuery({
    queryKey: ["scale", s.addr, src?.feed],
    enabled: Boolean(client && src?.feed),
    staleTime: 30_000,
    queryFn: async () => {
      const c = client as PublicClient;
      const [round, dec] = await Promise.all([
        c.readContract({ address: src.feed, abi: feedAbi, functionName: "latestRoundData" }),
        c.readContract({ address: src.feed, abi: feedAbi, functionName: "decimals" }),
      ]);
      const r = round as unknown as readonly [bigint, bigint, bigint, bigint, bigint];
      return { answer: r[1], decimals: Number(dec) };
    },
  });

  if (!src) return null;

  const shift = data ? data.decimals + src.expo : null;
  // A negative shift would be a multiplication, which registration refuses, so
  // it cannot occur on a live instrument. Guarded anyway rather than rendering
  // NaN at somebody.
  const scaled =
    data && shift !== null && shift >= 0 && data.answer > 0n
      ? data.answer / 10n ** BigInt(shift)
      : null;
  const pinned = scaled !== null && scaled >= src.cap;

  return (
    <div className="scale">
      <div className="scale-row">
        <span className="k">the feed reports</span>
        <span className="v sm mono">{data ? `${data.decimals} decimals` : "—"}</span>
      </div>
      <div className="scale-row">
        <span className="k">this instrument declares</span>
        <span className="v sm mono">expo {src.expo}</span>
      </div>
      <div className="scale-row">
        <span className="k">so the scaling is</span>
        <span className="v sm mono">{shift === null ? "—" : `÷ 10^${shift}`}</span>
      </div>

      <div className="scale-big">
        <div>
          <span className="k">live price</span>
          <b className="mono">
            {data && data.answer > 0n ? `$${fromUnits(data.answer, data.decimals, 2)}` : "—"}
          </b>
        </div>
        <span className="scale-arrow" aria-hidden>
          →
        </span>
        <div>
          <span className="k">the circuit sees</span>
          <b className={"mono " + (pinned ? "bad" : "")}>{scaled === null ? "—" : num(scaled)}</b>
        </div>
      </div>

      <div className="scale-row">
        <span className="k">the declared cap</span>
        <span className="v sm mono">{num(src.cap)}</span>
      </div>

      <p className="note" style={{ marginTop: 12, marginBottom: 0 }}>
        {error ? (
          <>The feed could not be read just now, so nothing is shown rather than a stale number.</>
        ) : pinned ? (
          <>
            <strong className="bad">Pinned to the cap.</strong> A live price that clamps is what a{" "}
            <strong>mis-declared exponent</strong> looks like, and it would still settle at a
            plausible-looking weight. Do not trade this without reading the terms.
          </>
        ) : (
          <>
            This is the arithmetic the vault performs before the circuit ever runs. A wrong{" "}
            <span className="mono">expo</span> would pin the value to the cap and settle plausibly
            anyway — so it is shown here, where it can be checked, rather than only disclosed.
          </>
        )}
      </p>
    </div>
  );
}
