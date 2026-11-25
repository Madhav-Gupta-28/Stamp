"use client";

import { useCallback, useEffect, useState } from "react";
import { useAccount, useConnect, usePublicClient, useSwitchChain, useWalletClient } from "wagmi";
import type { PublicClient } from "viem";
import { erc20Abi } from "@/lib/abi";
import { MAX_UINT256, fromUnits, num, toUnits } from "@/lib/format";
import { SQUOTE, scanTx, xLayer } from "@/lib/chain";
import type { Series } from "@/lib/reads";
import { Addr } from "./bits";

/*
  Keep the floor.

  For most of this build the floor half of /app said "this page does not do it yet", which
  was honest and was also half the product missing. It turned out to be one call.

  `open(amount, askPerLeg, quote)` mints BOTH legs, sends the senior to the caller and
  escrows the junior at the caller's own price. That IS keeping the floor and selling the
  upside -- not a sequence this page has to choreograph, one transaction the contract
  already had. ARCHITECTURE.md section 2.9: `open` then `cancel` is exactly `mint`, so the
  offer is strictly additive and the no-offer case is just the branch nobody took.

  The collateral on series #3 is sCOLL, whose `mint` is public -- the faucet below is the
  token's own, not a privilege anybody here holds -- so a reader can hold a real floor
  claim on a real vault for the price of gas.
*/

const seriesWriteAbi = [
  {
    inputs: [
      { name: "amount", type: "uint256" },
      { name: "askPerLeg", type: "uint256" },
      { name: "quote", type: "address" },
    ],
    name: "open",
    outputs: [{ name: "net", type: "uint256" }],
    stateMutability: "nonpayable",
    type: "function",
  },
  {
    inputs: [{ name: "amount", type: "uint256" }, { name: "to", type: "address" }],
    name: "mint",
    outputs: [{ name: "net", type: "uint256" }],
    stateMutability: "nonpayable",
    type: "function",
  },
] as const;

const faucetAbi = [
  {
    inputs: [{ name: "to", type: "address" }, { name: "amount", type: "uint256" }],
    name: "mint",
    outputs: [],
    stateMutability: "nonpayable",
    type: "function",
  },
] as const;

type Wall = { coll: bigint; allow: bigint; senior: bigint };

export default function Floor({ series }: { series: Series[] }) {
  const client = usePublicClient();
  const { data: wallet } = useWalletClient();
  const { address, chainId, isConnected } = useAccount();
  const { connect, connectors, isPending: connecting } = useConnect();
  const { switchChain } = useSwitchChain();

  /*
    The oldest open series, which is deliberately NOT what the take desk picks.

    The desk shows the newest, which is series #4 -- a real equity whose collateral has to
    be bought on a market holding about four thousand dollars of it. Minting there means
    acquiring wNVDAx first, so this side offers the series whose collateral has a public
    faucet. Both are real vaults on mainnet; one of them a stranger can actually use.
  */
  const s = series.find((x) => x.health?.phase === 0 && x.terms?.decimals === 6)
    ?? series.find((x) => x.health?.phase === 0);

  const [depRaw, setDepRaw] = useState("100");
  const [askRaw, setAskRaw] = useState("1");
  const [w, setW] = useState<Wall | null>(null);
  const [log, setLog] = useState<React.ReactNode>(
    "One call mints both halves, hands you the floor and lists the upside at your price.",
  );
  const [busy, setBusy] = useState<string | null>(null);

  const cd = s?.terms?.decimals ?? 6;
  const qd = 6;
  const amount = toUnits(depRaw, cd);
  const ask = toUnits(askRaw, qd);
  const scale = s?.claimScale ?? null;
  // `authorFeeBps` is a number on Terms; the arithmetic below is in wei.
  const feeBps = BigInt(s?.terms?.authorFeeBps ?? 50);
  const wrongChain = isConnected && chainId !== undefined && chainId !== xLayer.id;

  const refresh = useCallback(async () => {
    if (!client || !s || !address || !s.terms) return setW(null);
    const c = client as PublicClient;
    const t = s.terms;
    const [coll, allow, senior] = await Promise.all([
      c.readContract({ address: t.collateral, abi: erc20Abi, functionName: "balanceOf", args: [address] }),
      c.readContract({ address: t.collateral, abi: erc20Abi, functionName: "allowance", args: [address, s.addr] }),
      c.readContract({ address: t.senior, abi: erc20Abi, functionName: "balanceOf", args: [address] }),
    ]);
    setW({ coll: coll as bigint, allow: allow as bigint, senior: senior as bigint });
  }, [client, s, address]);

  useEffect(() => {
    void refresh();
  }, [refresh]);

  async function send(label: string, fn: () => Promise<`0x${string}`>) {
    if (!wallet || !client) throw new Error("no wallet is connected");
    if (chainId !== xLayer.id) {
      await switchChain({ chainId: xLayer.id });
      throw new Error("your wallet was on another network. It has been switched — press again.");
    }
    const hash = await fn();
    setLog(
      <>
        <b>{label}</b> — sent{" "}
        <a href={scanTx(hash)} target="_blank" rel="noreferrer" className="mono">
          {hash.slice(0, 10)}…
        </a>
        , waiting for the chain…
      </>,
    );
    const r = await (client as PublicClient).waitForTransactionReceipt({ hash, timeout: 120_000 });
    if (r.status !== "success") throw new Error("the transaction reverted on chain");
    setLog(
      <>
        <b>{label}</b> — <span className="good">confirmed</span>{" "}
        <a href={scanTx(hash)} target="_blank" rel="noreferrer" className="mono">
          {hash.slice(0, 10)}…
        </a>
      </>,
    );
    await refresh();
  }

  function guard(label: string, fn: () => Promise<void>) {
    return async () => {
      setBusy(label);
      try {
        await fn();
      } catch (e) {
        const m = e instanceof Error ? e.message : String(e);
        setLog(<span className="bad">{m.slice(0, 220)}</span>);
      } finally {
        setBusy(null);
      }
    };
  }

  if (!s || !s.terms || !scale) {
    return <p className="note">Reading X Layer…</p>;
  }
  const t = s.terms;

  // What `open` will actually mint. `_pullAndMint` takes the author fee off the deposit
  // first, so the claims are strictly less than what was put in -- and the page says so
  // rather than showing the deposit twice and letting the fee turn up as a surprise.
  const net = amount === null ? null : amount - (amount * feeBps) / 10_000n;
  const legs = net === null ? null : net / scale;

  return (
    <div className="panel">
      <div className="row" style={{ justifyContent: "space-between", alignItems: "center" }}>
        {!isConnected ? (
          <button
            className="btn"
            type="button"
            disabled={connecting || !connectors[0]}
            onClick={() => connectors[0] && connect({ connector: connectors[0] })}
          >
            {connectors[0] ? (connecting ? "Connecting…" : "Connect a wallet") : "No wallet found"}
          </button>
        ) : (
          <span className="eyebrow">{wrongChain ? "wrong network" : "connected"}</span>
        )}
        <span className="note" style={{ fontSize: 12 }}>
          series #{s.index} · collateral <Addr a={t.collateral} />
        </span>
      </div>

      <div className="readout" style={{ marginTop: 16 }}>
        <div>
          <div className="k">your {t.collateralSymbol ?? "collateral"}</div>
          <div className="v sm mono">{w ? fromUnits(w.coll, cd, 2) : "—"}</div>
        </div>
        <div>
          <div className="k">approved to vault</div>
          <div className="v sm mono">
            {!w ? "—" : w.allow > 1n << 200n ? "unlimited" : fromUnits(w.allow, cd, 2)}
          </div>
        </div>
        <div>
          <div className="k">floor claims you hold</div>
          <div className="v sm floor">{w ? fromUnits(w.senior, cd, 2) : "—"}</div>
        </div>
        <div>
          <div className="k">author fee</div>
          <div className="v sm mono">{(Number(feeBps) / 100).toFixed(2)}%</div>
        </div>
      </div>

      <div className="row" style={{ alignItems: "flex-end", marginTop: 16 }}>
        <div className="field">
          <label htmlFor="dep">Deposit</label>
          <input
            id="dep"
            type="text"
            inputMode="decimal"
            autoComplete="off"
            value={depRaw}
            onChange={(e) => setDepRaw(e.target.value)}
          />
        </div>
        <div className="field">
          <label htmlFor="ask">Your price per upside leg</label>
          <input
            id="ask"
            type="text"
            inputMode="decimal"
            autoComplete="off"
            value={askRaw}
            onChange={(e) => setAskRaw(e.target.value)}
          />
        </div>
      </div>

      <div className="log" style={{ marginTop: 14 }}>
        {net === null || legs === null || ask === null ? (
          <span className="dim">A deposit and a price, both plain numbers.</span>
        ) : (
          <>
            You keep <strong className="floor">{fromUnits(net, cd, 2)}</strong> floor claims, and{" "}
            <strong className="up">{num(legs)}</strong> upside leg{legs === 1n ? "" : "s"} go on
            the book at <strong>{askRaw}</strong> each. The{" "}
            {fromUnits(amount! - net, cd, 6)} difference is the author fee, taken on the way in.
          </>
        )}
      </div>

      <div className="row" style={{ marginTop: 16 }}>
        <button
          className="btn ghost sm"
          type="button"
          disabled={!!busy || !isConnected}
          onClick={guard("faucet", async () => {
            await send("Got collateral", async () =>
              wallet!.writeContract({
                address: t.collateral,
                abi: faucetAbi,
                functionName: "mint",
                args: [address!, toUnits("1000", cd)!],
              }),
            );
          })}
        >
          {busy === "faucet" ? "…" : `1 · Get 1,000 ${t.collateralSymbol ?? "collateral"}`}
        </button>

        <button
          className="btn ghost sm"
          type="button"
          disabled={!!busy || !isConnected || (!!w && !!amount && w.allow >= amount)}
          onClick={guard("approve", async () => {
            await send("Approved", async () =>
              wallet!.writeContract({
                address: t.collateral,
                abi: erc20Abi,
                functionName: "approve",
                args: [s.addr, MAX_UINT256],
              }),
            );
          })}
        >
          {busy === "approve" ? "…" : "2 · Approve"}
        </button>

        <button
          className="btn sm"
          type="button"
          disabled={
            !!busy ||
            !isConnected ||
            !amount ||
            !ask ||
            !w ||
            w.coll < amount ||
            w.allow < amount
          }
          onClick={guard("open", async () => {
            await send("Kept the floor", async () =>
              wallet!.writeContract({
                address: s.addr,
                abi: seriesWriteAbi,
                functionName: "open",
                args: [amount!, ask!, SQUOTE],
              }),
            );
          })}
        >
          {busy === "open" ? "…" : "3 · Keep the floor"}
        </button>
      </div>

      <div className="log" style={{ marginTop: 14 }}>
        {log}
      </div>

      <p className="note" style={{ marginTop: 14, maxWidth: "66ch" }}>
        One transaction. <span className="mono">open()</span> mints both halves, sends the floor
        to you and escrows the upside at the price you named — and{" "}
        <span className="mono">cancel()</span> takes it back off the book at any time, which is
        why listing it costs you nothing you cannot undo.
      </p>
    </div>
  );
}
