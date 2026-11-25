"use client";

import { useEffect, useState } from "react";
import { usePublicClient } from "wagmi";
import type { PublicClient } from "viem";
import { feedAbi } from "@/lib/abi";
import { OKB_USD_FEED } from "@/lib/chain";

/*
  What a tape-out costs, in dollars, right now.

  0.0013 OKB is a protocol constant and does not move. Its price in dollars does, and this
  project has already been caught twice writing one into prose: "fifteen cents" was true at
  OKB $112 and false by the time anyone read it. A figure a reader can disprove by checking
  is worse than no figure at all, so this one is read from the same Chainlink feed the rest
  of the site uses, and renders nothing if the feed does not answer.

  The gate count is 112 for ANY strike, so this is the price of every strike, not an example.
*/

export const TAPEOUT_OKB = 0.0013;

export function useOkbUsd() {
  const client = usePublicClient();
  const [px, setPx] = useState<number | null>(null);

  useEffect(() => {
    if (!client) return;
    const c = client as PublicClient;
    Promise.all([
      c.readContract({ address: OKB_USD_FEED, abi: feedAbi, functionName: "latestRoundData" }),
      c.readContract({ address: OKB_USD_FEED, abi: feedAbi, functionName: "decimals" }),
    ])
      .then(([round, dec]) => {
        const answer = (round as readonly bigint[])[1];
        setPx(Number(answer) / 10 ** Number(dec));
      })
      .catch(() => setPx(null));
  }, [client]);

  return px;
}

/**
 * The dollar cost of one tape-out.
 *
 * Falls back to the OKB amount rather than to a dash, because this renders inside a
 * heading: a dash there reads as a broken page, and the OKB figure is the protocol
 * constant, so it is correct at every price and can never go stale.
 */
export default function TapeCost() {
  const px = useOkbUsd();
  if (px === null) return <>{TAPEOUT_OKB} OKB</>;
  return <>${(TAPEOUT_OKB * px).toFixed(2)}</>;
}
