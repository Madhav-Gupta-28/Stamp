"use client";

import { useEffect, useState } from "react";
import { usePublicClient } from "wagmi";
import type { PublicClient } from "viem";
import { erc20Abi } from "@/lib/abi";
import { NVDA_ATTESTOR, NVDAX, POOL_MANAGER, WNVDAX, scanAddr } from "@/lib/chain";
import { num } from "@/lib/format";

/*
  How much tokenised NVIDIA is on X Layer, and how much of it can be traded.

  This is the whole argument for the product, so it is a measurement and not a sentence.
  Every number is read when the page loads:

    supply      NVDAx.totalSupply() + wNVDAx.totalSupply()
    tradeable   both tokens' balanceOf(PoolManager) -- Uniswap v4 is a singleton, so one
                contract holds every pool's reserves, and that balance IS the v4 depth
    price       our own attestor, the same feed series #4 settles against

  A hardcoded "$69 million" would be wrong within a day and unfalsifiable on the day it
  was written. This is neither, and every address is linked so the reader can repeat it.
*/

const attestorAbi = [
  {
    inputs: [],
    name: "latestRoundData",
    outputs: [
      { type: "uint80" },
      { type: "int256" },
      { type: "uint256" },
      { type: "uint256" },
      { type: "uint80" },
    ],
    stateMutability: "view",
    type: "function",
  },
] as const;

type Shot = { supply: number; pooled: number; px: number };

const usd = (n: number) =>
  n >= 1e6 ? `$${(n / 1e6).toFixed(1)}M` : n >= 1e3 ? `$${num(Math.round(n))}` : `$${n.toFixed(0)}`;

export default function Idle() {
  const client = usePublicClient();
  const [d, setD] = useState<Shot | null>(null);
  const [err, setErr] = useState(false);

  useEffect(() => {
    if (!client) return;
    const c = client as PublicClient;
    const bal = (t: `0x${string}`, who: `0x${string}`) =>
      c.readContract({
        address: t,
        abi: erc20Abi,
        functionName: "balanceOf",
        args: [who],
      }) as Promise<bigint>;
    const sup = (t: `0x${string}`) =>
      c.readContract({ address: t, abi: erc20Abi, functionName: "totalSupply" }) as Promise<bigint>;

    Promise.all([
      sup(NVDAX),
      sup(WNVDAX),
      bal(NVDAX, POOL_MANAGER),
      bal(WNVDAX, POOL_MANAGER),
      c.readContract({ address: NVDA_ATTESTOR, abi: attestorAbi, functionName: "latestRoundData" }),
    ])
      .then(([s1, s2, p1, p2, round]) => {
        const e18 = (v: bigint) => Number(v) / 1e18;
        const px = Number((round as readonly bigint[])[1]) / 1e8;
        setD({ supply: e18(s1) + e18(s2), pooled: e18(p1) + e18(p2), px });
      })
      .catch(() => setErr(true));
  }, [client]);

  // Nothing rather than a stale figure. The claim is the measurement; without the
  // measurement there is no claim worth making.
  if (err) return null;

  const share = d ? (d.pooled / d.supply) * 100 : 0;

  return (
    <div className="idle">
      <div className="idle-two">
        <div>
          <span className="k">tokenised NVIDIA on X Layer</span>
          <b className="idle-big">{d ? usd(d.supply * d.px) : "—"}</b>
          <span className="note">
            {d ? `${num(Math.round(d.supply))} shares, held by somebody` : ""}
          </span>
        </div>
        <div>
          <span className="k">of it you could trade today</span>
          <b className="idle-big bad">{d ? usd(d.pooled * d.px) : "—"}</b>
          <span className="note">
            {d ? `${d.pooled.toFixed(2)} shares across every Uniswap v4 pool` : ""}
          </span>
        </div>
      </div>

      <div
        className="idle-bar"
        role="img"
        aria-label="Almost none of the tokenised NVIDIA on X Layer sits in a market."
      >
        {/* A floor on the width, or the true figure draws nothing at all and the bar
            reads as a rendering bug rather than as the point. */}
        <i style={{ width: `${Math.max(share, 0.35)}%` }} />
      </div>

      <p className="idle-foot">
        {d ? (
          <>
            <strong>{share.toFixed(3)}%</strong> of it is in a market. The rest sits still,
            because on this chain holding is the only thing a share can do.
          </>
        ) : (
          "Reading X Layer…"
        )}
      </p>

      <p className="note" style={{ fontSize: 11, marginTop: 10 }}>
        Read live, just now:{" "}
        <a href={scanAddr(NVDAX)} target="_blank" rel="noreferrer">
          NVDAx
        </a>{" "}
        and{" "}
        <a href={scanAddr(WNVDAX)} target="_blank" rel="noreferrer">
          wNVDAx
        </a>{" "}
        supply, their balance in the{" "}
        <a href={scanAddr(POOL_MANAGER)} target="_blank" rel="noreferrer">
          v4 PoolManager
        </a>{" "}
        (a singleton, so that is every pool), priced by{" "}
        <a href={scanAddr(NVDA_ATTESTOR)} target="_blank" rel="noreferrer">
          the attestor
        </a>
        .
      </p>
    </div>
  );
}
