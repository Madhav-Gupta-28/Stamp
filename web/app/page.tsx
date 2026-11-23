"use client";

import Link from "next/link";
import Stats from "@/components/Stats";
import Simulator from "@/components/Simulator";
import { Chip, Envelope, Trade } from "@/components/figures";
import { Addr } from "@/components/bits";
import { CEREBR, REPO, STAMP_CPU, spec } from "@/lib/chain";
import { LIFECYCLES, CORRECTION_COUNT, SPEND } from "@/lib/facts";
import { useSeries } from "@/lib/useStamp";

/**
 * The landing page.
 *
 * Its only job is to get a stranger from nothing to one of three places: the
 * simulator, /how, or the repository. So it is ordered by what a sceptic asks,
 * in the order they ask it — what is this, why would it work, has it actually
 * happened, and what is wrong with it — and the simulator is embedded here
 * rather than linked, because the single most persuasive thing this project owns
 * is a reader typing a number and watching TapeOut's interpreter answer.
 *
 * Nothing on this page is a claim the site cannot support two clicks away.
 */
export default function Home() {
  const { data: series } = useSeries();

  return (
    <>
      {/* ── the claim ─────────────────────────────────────────────────────────── */}
      <section className="band open" style={{ paddingTop: 84, paddingBottom: 40 }}>
        <div className="wrap">
          <p className="eyebrow">X Layer mainnet · chain 196</p>
          <h1 className="claim" style={{ maxWidth: "19ch", marginTop: 14 }}>
            The payoff is a chip.
          </h1>
          <p className="lede" style={{ marginTop: 22, fontSize: 19 }}>
            A Stamp instrument settles against a <strong>taped-out logic circuit</strong> on X
            Layer — a netlist NFT — not a contract. A netlist has no opcode that could read the
            clock, see the caller or touch storage, and the interpreter that runs it has had its
            ownership <strong>renounced</strong>. So &ldquo;neither side can change the terms&rdquo;
            stops being a promise backed by a team and becomes a property of the chain.
          </p>
          <div className="row" style={{ marginTop: 28 }}>
            <Link className="btn" href="#try">
              Price one — no wallet
            </Link>
            <Link className="btn ghost" href="/how">
              How it works
            </Link>
            <Link className="btn ghost" href="/verify">
              Verify every claim
            </Link>
          </div>
        </div>
      </section>

      {/* ── live numbers ──────────────────────────────────────────────────────── */}
      <section className="band tight">
        <div className="wrap">
          <Stats />
          <p className="note" style={{ marginTop: 14 }}>
            Read from the chain as you look at them. The resting-leg count is the one figure here
            we do not control — anybody can take them.
          </p>
        </div>
      </section>

      {/* ── try it ────────────────────────────────────────────────────────────── */}
      <section className="band" id="try">
        <div className="wrap">
          <div className="shead">
            <h2>Price it yourself</h2>
            <span className="eyebrow">no wallet · nothing moves</span>
          </div>
          <p className="note" style={{ marginTop: 14 }}>
            Name a settlement price. The page sends it to{" "}
            <strong>TapeOut&rsquo;s own interpreter on X Layer</strong>, which runs the taped-out
            netlist and returns the split. This is the same call the vault makes when it settles —
            not a model of it, and not our arithmetic.
          </p>
          <div style={{ marginTop: 18 }}>
            <Simulator series={series ?? []} />
          </div>
        </div>
      </section>

      {/* ── what a payoff circuit is ──────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>A payoff that cannot read the clock</h2>
            <span className="eyebrow">one</span>
          </div>
          <div className="figure" style={{ marginTop: 20 }}>
            <Chip />
          </div>
          <p className="cap">
            A contract can look at the time, the caller and its own storage, so what it does
            depends on when and by whom it is asked. A netlist cannot — there is no opcode for any
            of it. Given the same reading it returns the same number, for everyone, forever.
          </p>
        </div>
      </section>

      {/* ── the security model ────────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>Why nobody has to review it</h2>
            <span className="eyebrow">two</span>
          </div>
          <p className="lede" style={{ marginTop: 16, maxWidth: "56ch" }}>
            <strong>The circuit chooses the split. The vault enforces that a split is all it can
            choose.</strong>
          </p>
          <div className="figure" style={{ marginTop: 20 }}>
            <Envelope />
          </div>
          <p className="cap">
            The worst a malicious or simply broken netlist can do is misallocate between two claim
            classes who both chose that instrument. It cannot take more than was deposited, strand
            it, or reach anything else. That is why there is no curator, no bond, no slashing and
            no whitelist — and no owner on any contract here.
          </p>
        </div>
      </section>

      {/* ── the differentiator ────────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>It settles against a circuit we have never read</h2>
            <span className="eyebrow">three</span>
          </div>
          <p className="lede" style={{ marginTop: 16, maxWidth: "62ch" }}>
            Series #1&rsquo;s payoff is <Addr a={CEREBR} />
            &nbsp;— <strong>Cerebr&rsquo;s circuit 16</strong>, 18 inputs and 9 outputs, on a
            processor that is not ours. We did not write it, cannot change it and have never
            reviewed it. The vault accepted it because the pin and the conservation envelope make
            reviewing it unnecessary.
          </p>
          <p className="note" style={{ marginTop: 14 }}>
            Its curve comes back <strong>jagged</strong>, and that is the honest result: circuit 16
            is a logic circuit, not a financial payoff, so it has no business looking like a
            collar. A lens that smoothed it into something plausible would be lying. Put it beside
            series #2 — our own 112-gate collar, a clean floor then exactly{" "}
            <span className="mono">50,000 / price</span> — and you can see the lens flatters
            neither.
          </p>
          <div className="row" style={{ marginTop: 18 }}>
            <Link className="btn ghost sm" href="/app">
              Compare the two curves
            </Link>
          </div>
        </div>
      </section>

      {/* ── it has happened ───────────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>Two complete lifecycles, on mainnet</h2>
            <span className="eyebrow">four</span>
          </div>
          <p className="note" style={{ marginTop: 14 }}>
            Two separate wallets, start to finish: a series created, a two-party trade, a
            settlement against the live Chainlink BTC/USD round, and both legs claimed by the
            wallets that held them. Conservation held to the unit.
          </p>
          <div className="grid" style={{ marginTop: 18 }}>
            {LIFECYCLES.map((l) => (
              <div className="panel" key={l.n}>
                <div className="shead" style={{ borderBottom: "none", paddingBottom: 6 }}>
                  <h2 style={{ fontSize: 17 }}>Series #{l.n}</h2>
                  <span className="eyebrow">settled</span>
                </div>
                <p className="note" style={{ marginTop: 6 }}>{l.payoff}</p>
                <pre style={{ marginTop: 12 }}>{l.settlement.join("\n")}</pre>
                <p className="note" style={{ marginTop: 12 }}>
                  <strong>Shows:</strong> {l.shows}
                </p>
              </div>
            ))}
          </div>
          <p className="note" style={{ marginTop: 16 }}>
            The one unit left behind on each is the <strong>predicted dust</strong>, not a leak.
            The two legs are burned by different people at different times, so neither payout can
            be the other&rsquo;s remainder and both floor independently. There is no sweep
            function, because a sweep would be a privileged withdrawal and this protocol does not
            have one. It stays there forever.{" "}
            <a href={spec("83-rounding-has-exactly-one-safe-direction")} target="_blank" rel="noreferrer">
              §8.3
            </a>
          </p>
        </div>
      </section>

      {/* ── two people, not a pool ────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>Not a split-token vault</h2>
            <span className="eyebrow">five</span>
          </div>
          <p className="lede" style={{ marginTop: 16, maxWidth: "58ch" }}>
            <em>&ldquo;So I deposit one token and get two, then go sell one?&rdquo;</em> No — that
            needs a market this chain does not have.
          </p>
          <div className="figure" style={{ marginTop: 20 }}>
            <Trade />
          </div>
          <p className="cap">
            Stamp creates the two legs <strong>as a trade</strong>: a maker names a price, a taker
            pays it, and both sides hold the leg they chose. No pool, no market maker, no liquidity
            assumption.{" "}
            <a href={spec("29-a-counterparty-not-a-market")} target="_blank" rel="noreferrer">
              §2.9
            </a>
          </p>
        </div>
      </section>

      {/* ── TapeOut, specifically ─────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>What of TapeOut this uses</h2>
            <span className="eyebrow">six ways</span>
          </div>
          <div className="checks" style={{ marginTop: 18 }}>
            {[
              ["Circuits", "every settlement calls the processor’s eval on chain, in the settling transaction"],
              ["Processor factory", "we bought BEM, created CPU #436 and taped out five circuits"],
              ["Transistors", "609 minted and burned, one per gate"],
              ["REF composition", "circuit #5 burns 0 and still reports its resolved 385 gates"],
              ["ERC-6551 containers", "the circuit’s container hosts the instrument’s term sheet"],
              ["TapeSend", "implemented to TAP-10 Part III, and refusing to send — by the spec’s own rule"],
            ].map(([k, v]) => (
              <div key={k}>
                <span className="k">{k}</span>
                <span className="v">{v}</span>
              </div>
            ))}
          </div>
          <p className="note" style={{ marginTop: 16 }}>
            Our own processor is <Addr a={STAMP_CPU} /> — CPU #436, created on mainnet. Circuit #1
            is the reference collar <span className="mono">min(x, 22,000)</span>: 112 gates, proved
            correct on <strong>all 16,777,216 inputs</strong> against TAP-02&rsquo;s reference
            implementation, then taped out and asked again on X Layer&rsquo;s own frozen
            interpreter, which agrees at every probe.
          </p>
        </div>
      </section>

      {/* ── the honest part ───────────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <div className="shead">
            <h2>What is wrong with it</h2>
            <span className="eyebrow">stated, not hidden</span>
          </div>
          <div className="grid" style={{ marginTop: 18 }}>
            <div className="panel">
              <h3 style={{ fontSize: 16 }}>The collateral is a stand-in</h3>
              <p className="note" style={{ marginTop: 8 }}>
                WBTC has about <strong>$126</strong> of liquidity across every Uniswap v4 pool on
                X Layer, and there is 0.311 NVDAx in all of them. We measured that ourselves. A
                real position would move the market, so both live series use openly mintable
                stand-ins, labelled as such everywhere.
              </p>
            </div>
            <div className="panel">
              <h3 style={{ fontSize: 16 }}>A wrong exponent settles plausibly</h3>
              <p className="note" style={{ marginTop: 8 }}>
                And the lens <em>cannot</em> catch it, because it sweeps the already-scaled value.
                The protection is disclosure — the exponent is in the terms digest, hence in the
                series&rsquo; address — not detection. Named as a limit rather than quietly fixed.
              </p>
            </div>
            <div className="panel">
              <h3 style={{ fontSize: 16 }}>TapeSend will not send here</h3>
              <p className="note" style={{ marginTop: 8 }}>
                The DeWEB hub&rsquo;s implementation slot on X Layer holds a different address from
                the one TAP-10 lists as Current, and §13.8 says a client{" "}
                <strong>MUST NOT</strong> send when the hub is not accepted. We implemented the
                whole path and stopped at the gate the specification sets.
              </p>
            </div>
            <div className="panel">
              <h3 style={{ fontSize: 16 }}>{CORRECTION_COUNT} claims we got wrong</h3>
              <p className="note" style={{ marginTop: 8 }}>
                Including one about this very project&rsquo;s first commit date, in the line judges
                were most likely to check. Every one of them is written up with how it was caught,
                because a reader who cannot check twenty claims is really deciding whether we would
                say so when one turned out to be false.
              </p>
              <Link className="btn ghost sm" href="/verify" style={{ marginTop: 10 }}>
                Read them
              </Link>
            </div>
          </div>
        </div>
      </section>

      {/* ── close ─────────────────────────────────────────────────────────────── */}
      <section className="band open">
        <div className="wrap">
          <h2 className="claim sm" style={{ maxWidth: "22ch" }}>
            The whole thing cost {SPEND.total}.
          </h2>
          <p className="note" style={{ marginTop: 14 }}>
            About {SPEND.usd}, and {SPEND.bem}, out of a {SPEND.float} float — reconciled against
            the two wallets&rsquo; live balances to the wei. Six circuits, three instruments, two
            complete lifecycles.{" "}
            <Link href="/verify">Every transaction is listed</Link>, and{" "}
            <span className="mono">./verify.sh</span> re-runs 83 of the claims against the live
            chain.
          </p>
          <div className="row" style={{ marginTop: 24 }}>
            <Link className="btn" href="/app">
              Take the live offer
            </Link>
            <a className="btn ghost" href={REPO} target="_blank" rel="noreferrer">
              Read the source
            </a>
            <a className="btn ghost" href={spec()} target="_blank" rel="noreferrer">
              The specification
            </a>
          </div>
        </div>
      </section>
    </>
  );
}
