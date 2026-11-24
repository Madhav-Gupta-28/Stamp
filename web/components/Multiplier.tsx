"use client";

import { useQuery } from "@tanstack/react-query";
import { usePublicClient } from "wagmi";
import type { PublicClient } from "viem";
import { fmtW } from "@/lib/format";
import type { Series } from "@/lib/reads";

/*
  The corporate-action signal, read from the collateral itself.

  ARCHITECTURE.md section 9 treats a corporate action as an instrument-level
  risk disclosed to the buyer, because `uiMultiplier()` — ERC-8056, which Aarka
  relies on — reverts on X Layer's tokenised equities. That is true and it is
  also not the whole story, which we found by asking the token instead of the
  standard.

  xStocks does not mint on a split. It REBASES, through a multiplier the token
  carries itself, and NVDAx answers `multiplier()` today with
  1.001701196801074e18 — already off 1.0. So the signal this design was said to
  lack exists, under a different name, one `eth_call` away.

  Why it matters here: a split quarters the price the feed reports and
  quadruples the multiplier, so the strike baked into the circuit is suddenly
  denominated in the wrong units. The payoff settles plausibly and wrongly, in
  exactly the way a mis-declared exponent does.

  What this component can and cannot do:

  * It CAN show the multiplier live, and compare it against the value recorded
    when the instrument was created. A difference means a corporate action has
    happened during the instrument's life, and the strike is stale.
  * It CANNOT stop the settlement. The vault has no owner and no pause, which
    is the point of the design; a guard here would be a privilege.

  The complete fix is a payoff written over `price × multiplier`, which is
  split-invariant because the two move inversely. That needs a source kind that
  can read an ERC-20's multiplier, which is a v2 change to `Types.sol`. Stated
  here rather than implied.
*/

const ONE = 10n ** 18n;

/** `multiplier()` — xStocks' own rebasing factor. Not ERC-8056. */
const multiplierAbi = [
  {
    inputs: [],
    name: "multiplier",
    outputs: [{ internalType: "uint256", name: "", type: "uint256" }],
    stateMutability: "view",
    type: "function",
  },
] as const;

export default function Multiplier({
  s,
  /** The multiplier when this instrument was created, if it was recorded. */
  baseline,
}: {
  s: Series;
  baseline?: bigint;
}) {
  const client = usePublicClient();
  const token = s.terms?.collateral;

  const { data, isLoading } = useQuery({
    queryKey: ["multiplier", token],
    enabled: Boolean(client && token),
    staleTime: 60_000,
    queryFn: async () => {
      try {
        return (await (client as PublicClient).readContract({
          address: token as `0x${string}`,
          abi: multiplierAbi,
          functionName: "multiplier",
        })) as bigint;
      } catch {
        // Most collateral does not rebase, and a token that has no multiplier
        // is not a fault — it is the ordinary case. `null`, never a zero.
        return null;
      }
    },
  });

  if (isLoading || data === undefined || data === null) return null;

  const moved = baseline !== undefined && data !== baseline;

  return (
    <div className={moved ? "err" : "scale"} style={{ marginTop: 14 }}>
      <div className="scale-row" style={{ paddingTop: 0 }}>
        <span className="k">this collateral rebases · multiplier now</span>
        <span className="v sm mono">{fmtW(data)}</span>
      </div>
      {baseline !== undefined && (
        <div className="scale-row">
          <span className="k">when this instrument was created</span>
          <span className="v sm mono">{fmtW(baseline)}</span>
        </div>
      )}
      <p className="note" style={{ marginTop: 12, marginBottom: 0 }}>
        {moved ? (
          <>
            <strong className="bad">A corporate action has happened.</strong> The multiplier has
            moved since this instrument was created, so the strike inside the circuit is
            denominated in pre-event units and the payoff will settle{" "}
            <strong>plausibly and wrongly</strong>. Do not trade this.
          </>
        ) : (
          <>
            {s.terms?.collateralSymbol} is a <strong>rebasing</strong> token: a split or dividend
            moves this number rather than minting new tokens, and{" "}
            <span className="mono">1.000000…</span> is not the normal value — it drifts. The
            strike in the circuit is fixed, so a move here is what a stale strike looks like
            before it settles.
          </>
        )}
      </p>
    </div>
  );
}
