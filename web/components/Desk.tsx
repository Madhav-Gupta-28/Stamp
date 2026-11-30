"use client";

import { useEffect, useRef, useState } from "react";
import { useAccount, useConnect, usePublicClient, useSwitchChain, useWalletClient } from "wagmi";
import type { PublicClient } from "viem";
import { erc20Abi, seriesAbi } from "@/lib/abi";
import { KNOWN_SERIES, MAKER, WNVDAX, scanTx, xLayer } from "@/lib/chain";
import { MAX_UINT256, fromUnits, num, short, toUnits } from "@/lib/format";
import { readOffer, readWallet, type Offer, type Series } from "@/lib/reads";
import { Addr } from "./bits";

/**
 * The exact decimal string for `v` units: no grouping, no rounding, so
 * `toUnits(exactUnits(v, d), d) === v`.
 *
 * `fromUnits` is for DISPLAY -- it groups the whole part with commas and takes a
 * `maxFrac` that rounds. Neither is survivable here, because the quantity field is
 * read back through `toUnits` to compute the cost: a value that does not round-trip
 * quotes a different number than the one on screen, and a comma makes `toUnits`
 * return null, which reads to the page as "nothing typed".
 */
function exactUnits(v: bigint, decimals: number): string {
  if (decimals === 0) return v.toString();
  const d = v.toString().padStart(decimals + 1, "0");
  const whole = d.slice(0, d.length - decimals);
  const frac = d.slice(d.length - decimals).replace(/0+$/, "");
  return frac ? `${whole}.${frac}` : whole;
}

/**
 * Take the live offer.
 *
 * There is a real offer resting on X Layer mainnet and anyone may take it. The
 * quote asset is an openly mintable stand-in whose faucet below is the token's
 * own public `mint` — not a privilege anybody here holds — so this costs a few
 * thousandths of a cent in gas and nothing else, and the reader ends up holding
 * a real upside claim on a real vault that settles against a circuit.
 *
 * ── The four defects this component exists to not have again ──────────────────
 *
 * The single-file page this replaces had all four, and every one of them was
 * invisible to a syntax check. They were found by driving its own JavaScript
 * with a wallet that records calldata instead of signing it (ARCHITECTURE.md
 * §16.36), and they are the reason the code below is shaped the way it is:
 *
 * 1. **A stale quote built a doomed transaction.** When a refresh failed, the
 *    old page still signed — with the amount for 500 legs and the price of one.
 *    Here the offer is read *directly, not from the cache*, in the click
 *    handler, immediately before signing. No answer means nothing is signed.
 *    Cheap to get wrong, too: `maxCost` was already exact, so the worst case
 *    was a revert rather than an overpayment — which is precisely what stopped
 *    anybody noticing. Capping the damage is not the same as refusing to act.
 * 2. **`BigInt()` on a typed leg amount.** It accepts "0x2", "0b11" and "0o7" as
 *    numbers and throws V8's internal message ("Cannot convert 1.5 to a
 *    BigInt") straight onto the page. `toUnits` parses a plain decimal at the
 *    collateral's own precision, or returns null. It used to be `toCount`,
 *    which took whole numbers only -- correct for a 6-decimal stand-in where a
 *    leg is a unit, and wrong the moment the collateral was wNVDAx, where a
 *    two-dollar position is 0.0132 of one leg and "1" is more than the offer
 *    holds.
 * 3. **A shared guard restored the button's caption**, turning "Connected" back
 *    into "Connect a wallet" — a button inviting a connection it had already
 *    made. Nothing here writes a caption from a finally block; captions are
 *    derived from state.
 * 4. **`toLocaleString()` on money.** In de-DE it renders 1,234,567.89 as
 *    "1.234.567.890000", where the grouping separator cannot be told from the
 *    decimal point. Everything goes through `fromUnits`.
 */
export default function Desk({
  series,
  /**
   * The instrument the reader asked for, from `?series=` on /app.
   *
   * Without this the desk always quoted the NEWEST open series, so "Buy the
   * upside" on series #4's own page -- the one holding real wrapped NVIDIA --
   * landed on a desk quoting series #5, an OKB collar. The page named neither,
   * so the swap was silent: a reader following the one button that moves money
   * bought exposure to an asset they had not been looking at.
   */
  prefer,
}: {
  series: Series[];
  prefer?: string;
}) {
  const client = usePublicClient();
  const { data: wallet } = useWalletClient();
  const { address, chainId, isConnected } = useAccount();
  const { connect, connectors, isPending: connecting } = useConnect();
  const { switchChain } = useSwitchChain();

  /*
    The newest instrument still in phase Open. Whether an offer is actually
    resting on it is not known until the lens is asked — so this finds a
    candidate, and the readout, not this line, is what decides the desk is
    usable.
  */
  const open = (x: Series) => x.health?.phase === 0;
  const s =
    series.find((x) => open(x) && x.addr.toLowerCase() === prefer?.toLowerCase()) ??
    [...series].reverse().find(open);

  const [legsRaw, setLegsRaw] = useState("1");
  const [offer, setOffer] = useState<Offer | null>(null);
  const [bal, setBal] = useState<Awaited<ReturnType<typeof readWallet>> | null>(null);
  const [log, setLog] = useState<React.ReactNode>(
    "This page never sees a key. Every button builds one transaction and hands it to your wallet to sign.",
  );
  const [busy, setBusy] = useState<string | null>(null);

  /*
    Which series we have already chosen an opening quantity for.

    The quantity defaulted to a hardcoded "1". That is a fine opening bid on series
    #3, which rests 995 whole legs, and an impossible one on series #4 -- a real
    tokenised equity bought with two dollars, whose entire depth is 0.013175 of a
    leg. The desk shows the NEWEST open series, so the moment series #4 existed the
    primary Take button on this site quoted a cost of 0 and refused to arm, which is
    the one path here that has to work on a stranger's first click.

    So the opening quantity is the whole offer when the offer is smaller than one
    leg. Clamping rather than defaulting would be worse: it would silently overwrite
    a number somebody deliberately typed.
  */
  const pickedFor = useRef<string | null>(null);

  // Legs are divisible. A leg is `claimScale` units of collateral, and on an 18-decimal
  // collateral a two-dollar position is a hundredth of one -- so the quantity a taker types
  // is parsed at the collateral's precision rather than as a whole number.
  const dec = s?.terms?.decimals ?? 18;
  const amount = toUnits(legsRaw, dec);
  const legs = amount;
  const scale = s?.claimScale ?? null;
  const wrongChain = isConnected && chainId !== undefined && chainId !== xLayer.id;

  /* ---- reads ------------------------------------------------------------------------------ */

  async function refresh() {
    if (!client || !s || !scale) return;
    const want = amount ?? scale;
    const o = await readOffer(client as PublicClient, s.addr, MAKER, want);
    setOffer(o);
    if (o && s.addr !== pickedFor.current) {
      pickedFor.current = s.addr;
      if (o.escrowed > 0n && want > o.escrowed) setLegsRaw(exactUnits(o.escrowed, dec));
    }
    if (address && o && s.terms) {
      setBal(
        await readWallet(
          client as PublicClient,
          address,
          s.addr,
          o.quote,
          s.terms.junior,
          s.terms.senior,
        ),
      );
    }
  }

  useEffect(() => {
    void refresh();
  }, [client, s?.addr, address, legsRaw]); // eslint-disable-line react-hooks/exhaustive-deps

  /* ---- writes ----------------------------------------------------------------------------- */

  /**
   * Send one transaction and wait on the **public** nodes rather than on the
   * wallet. The wallet may be pointed anywhere; these are the same endpoints
   * every other figure on the page came from.
   */
  async function send(label: string, fn: () => Promise<`0x${string}`>) {
    if (!wallet || !client) throw new Error("no wallet is connected");
    if (chainId !== xLayer.id) {
      await switchChain({ chainId: xLayer.id });
      throw new Error("your wallet was on another network. It has been switched — press again.");
    }
    const hash = await fn();
    setLog(
      <>
        <b>{label}</b> — sent <TxA h={hash} />, waiting for the chain…
      </>,
    );
    const r = await (client as PublicClient).waitForTransactionReceipt({ hash, timeout: 120_000 });
    if (r.status !== "success") throw new Error("the transaction reverted on chain");
    setLog(
      <>
        <b>{label}</b> — <span className="good">confirmed</span> <TxA h={hash} />
      </>,
    );
    await refresh();
    return hash;
  }

  async function guard(name: string, fn: () => Promise<void>) {
    setBusy(name);
    try {
      await fn();
    } catch (e) {
      const m = e instanceof Error ? e.message : String(e);
      setLog(<span className="bad">{m.slice(0, 300)}</span>);
    } finally {
      // Only the busy flag is cleared here. No caption is restored — see 3 above.
      setBusy(null);
      await refresh().catch(() => {});
    }
  }

  async function take() {
    if (!s || !scale || !client || !wallet) throw new Error("the desk is not ready");
    // (2) a leg count is a quantity somebody typed, not a numeric literal.
    const n = toUnits(legsRaw, s.terms?.decimals ?? 18);
    if (n === null) throw new Error("the amount must be a plain decimal number");
    if (n <= 0n) throw new Error("buy more than zero");
    const want = n;

    // (1) Read the offer fresh, directly, not from any cache, and refuse on silence.
    const fresh = await readOffer(client as PublicClient, s.addr, MAKER, want);
    if (!fresh) {
      throw new Error(
        "the offer could not be re-read just now, so nothing was signed. Press Take again.",
      );
    }
    setOffer(fresh);
    if (!fresh.takeable) throw new Error("the offer is not takeable right now");
    if (want > fresh.escrowed) {
      throw new Error(`the offer only has ${fromUnits(fresh.escrowed, s.terms?.decimals ?? 18)} legs left`);
    }

    // `maxCost` is the exact quoted cost, never a blank cheque: if the maker has
    // moved the ask between the quote and the signature this reverts instead of
    // overpaying.
    await send(`Take ${n} leg${n === 1n ? "" : "s"}`, () =>
      wallet.writeContract({
        address: s.addr,
        abi: seriesAbi,
        functionName: "take",
        args: [MAKER, want, fresh.cost],
      }),
    );
    setLog(
      <>
        <span className="good">Done.</span> You hold {n.toString()} upside claim
        {n === 1n ? "" : "s"} on <Addr a={s.addr} />. It is an ERC-20 at{" "}
        <Addr a={s.terms?.junior} /> — it settles against the circuit, and nobody can change the
        terms.
      </>,
    );
  }

  /* ---- render ----------------------------------------------------------------------------- */

  if (!s) {
    return (
      <div className="panel">
        <p className="note" style={{ margin: 0 }}>
          No instrument is open for trading right now. Series 1 and 2 have settled and both legs
          were claimed on each — every transaction is on the{" "}
          <a href="/proof">proof page</a>.
        </p>
      </div>
    );
  }

  const qd = offer?.quoteCheck.decimals ?? 6;
  const qsym = offer?.quoteCheck.symbol ?? "quote";
  const known = KNOWN_SERIES.find((k) => k.addr.toLowerCase() === s.addr.toLowerCase());
  const realEquity = s.terms?.collateral.toLowerCase() === WNVDAX.toLowerCase();
  const legsLeft = offer && s?.terms ? fromUnits(offer.escrowed, s.terms.decimals, 6) : null;
  const canTake =
    !!offer && offer.takeable && !!amount && !!address && offer.escrowed >= amount && !busy;

  return (
    <div className="panel">
      <div className="row" style={{ alignItems: "center" }}>
        {!isConnected ? (
          <button
            className="btn"
            disabled={connecting || connectors.length === 0}
            onClick={() => connectors[0] && connect({ connector: connectors[0] })}
          >
            {connectors.length === 0
              ? "No wallet found"
              : connecting
                ? "Connecting…"
                : "Connect a wallet"}
          </button>
        ) : wrongChain ? (
          <button className="btn" onClick={() => switchChain({ chainId: xLayer.id })}>
            Switch to X Layer
          </button>
        ) : null}
        <span className="eyebrow">
          {isConnected && address
            ? wrongChain
              ? "connected, wrong network"
              : `${short(address)} on X Layer`
            : "not connected"}
        </span>
      </div>

      {/*
        Which instrument this desk is quoting.

        It said nothing at all, which is indefensible on the one panel here that
        signs a transaction: four figures, a quantity and a Take button, and no
        statement of what was being bought. `Floor` named its series from the
        start; this did not, and this is the side a reader reaches first.
      */}
      <p className="note" style={{ marginTop: 14, marginBottom: 0 }}>
        Buying the upside on <strong>series #{s.index}</strong>
        {known ? ` \u2014 ${known.title}` : ""} &middot; collateral{" "}
        <Addr a={s.terms?.collateral ?? s.addr} />
        {realEquity ? ", real wrapped NVIDIA" : ""}
      </p>

      <div className="readout" style={{ marginTop: 16 }}>
        <div>
          <div className="k">your {qsym}</div>
          <div className="v">
            {bal?.quoteBalance !== undefined && bal?.quoteBalance !== null
              ? fromUnits(bal.quoteBalance, qd)
              : "—"}
          </div>
        </div>
        <div>
          <div className="k">approved to vault</div>
          <div className="v">
            {bal?.allowance === null || bal?.allowance === undefined
              ? "—"
              : bal.allowance > 1n << 200n
                ? "unlimited"
                : fromUnits(bal.allowance, qd)}
          </div>
        </div>
        <div>
          <div className="k">your upside claims</div>
          <div className="v">
            {bal?.upside !== undefined && bal?.upside !== null && scale
              ? fromUnits(bal.upside / scale, 0)
              : "—"}
          </div>
        </div>
        <div>
          <div className="k">legs still on offer</div>
          <div className="v">{legsLeft ?? "—"}</div>
        </div>
      </div>

      <div className="row" style={{ marginTop: 16 }}>
        <div className="field" style={{ flex: "0 1 130px" }}>
          <label htmlFor="legs">Legs to buy</label>
          <input
            id="legs"
            type="text"
            inputMode="numeric"
            value={legsRaw}
            onChange={(e) => setLegsRaw(e.target.value)}
          />
          {offer && offer.escrowed > 0n && (
            <button
              type="button"
              className="linkish"
              onClick={() => setLegsRaw(exactUnits(offer.escrowed, dec))}
            >
              all {fromUnits(offer.escrowed, dec, 6)} of it
            </button>
          )}
        </div>
        <div className="field" style={{ flex: "0 1 180px" }}>
          <label>Cost</label>
          <div className="v mono" style={{ fontSize: 19, paddingBottom: 4 }}>
            {offer && amount ? `${fromUnits(offer.cost, qd)} ${qsym}` : "—"}
          </div>
        </div>
        <button
          className="btn ghost"
          disabled={!isConnected || !offer || !!busy}
          onClick={() =>
            void guard("faucet", async () => {
              if (!offer || !wallet) throw new Error("the quote asset has not been read yet");
              const ten = 10n * 10n ** BigInt(qd);
              await send(`Faucet: 10 ${qsym}`, () =>
                wallet.writeContract({
                  address: offer.quote,
                  abi: erc20Abi,
                  functionName: "mint",
                  args: [address as `0x${string}`, ten],
                }),
              );
            })
          }
        >
          {busy === "faucet" ? "…" : `1 · Get 10 ${qsym}`}
        </button>
        <button
          className="btn ghost"
          disabled={!isConnected || !offer || !!busy}
          onClick={() =>
            void guard("approve", async () => {
              if (!offer || !wallet) throw new Error("the quote asset has not been read yet");
              await send("Approve the vault", () =>
                wallet.writeContract({
                  address: offer.quote,
                  abi: erc20Abi,
                  functionName: "approve",
                  args: [s.addr, MAX_UINT256],
                }),
              );
            })
          }
        >
          {busy === "approve" ? "…" : "2 · Approve"}
        </button>
        <button className="btn" disabled={!canTake} onClick={() => void guard("take", take)}>
          {busy === "take" ? "…" : "3 · Take"}
        </button>
      </div>

      <div className="log">{log}</div>

      {offer && !offer.quoteCheck.wellFormed && (
        <div className="err" style={{ marginTop: 12 }}>
          <strong>The quote token on this offer is not a well-formed ERC-20.</strong> The lens
          reports{" "}
          {[
            !offer.quoteCheck.hasCode && "no code at the address",
            !offer.quoteCheck.decimalsOk && "decimals() will not answer",
            !offer.quoteCheck.symbolOk && "symbol() is the wrong ABI shape",
            !offer.quoteCheck.totalSupplyOk && "totalSupply() will not answer",
            !offer.quoteCheck.balanceOfOk && "balanceOf() will not answer",
          ]
            .filter(Boolean)
            .join(", ")}
          . That is usually a typo or a wrong-chain address. Do not approve anything to it.
        </div>
      )}

      {offer && (
        <p className="note" style={{ marginTop: 12 }}>
          Quote asset <Addr a={offer.quote} /> — {qsym}, {qd} decimals,{" "}
          {offer.quoteCheck.wellFormed ? (
            <span className="good">a well-formed ERC-20</span>
          ) : (
            <span className="bad">not a well-formed ERC-20</span>
          )}
          . The ask is {fromUnits(offer.askPerLeg, qd)} {qsym} per leg, set by the maker{" "}
          <Addr a={MAKER} />. Fee-on-transfer is <em>not</em> detectable from a read-only call at
          all, so this check is deliberately modest about what it proves.
        </p>
      )}
    </div>
  );
}

function TxA({ h }: { h: string }) {
  return (
    <a className="mono" href={scanTx(h)} target="_blank" rel="noreferrer">
      {h.slice(0, 10)}…
    </a>
  );
}
