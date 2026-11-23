"use client";

import Link from "next/link";
import { Barrier, Chip, Envelope, Fee, Frozen, Schedule, Trade } from "@/components/figures";
import { Addr, Cast } from "@/components/bits";
import { CIRCUIT_BEACON, REPO, STAMP_CPU, repoFile, spec } from "@/lib/chain";

/**
 * How it works.
 *
 * Seven questions a sceptic asks, in the order they ask them, with a picture
 * each. Every chapter ends in links that are *checkable* — a section of the
 * specification, a line of source, a `cast` command — because the claim this
 * whole project makes is that its claims can be falsified, and a page about how
 * it works that ends in prose rather than in a command is not making that claim.
 *
 * This is not a docs page. The documentation is ARCHITECTURE.md, which is 300 KB
 * and renders perfectly well on GitHub; a hand-built HTML copy of it would be a
 * worse version of a file that already exists. What this page does instead is
 * get somebody from not knowing what a netlist is to being able to read that
 * file.
 */
export default function How() {
  return (
    <>
      <section className="band open" style={{ paddingTop: 80, paddingBottom: 44 }}>
        <div className="wrap">
          <h1 className="claim" style={{ maxWidth: "24ch" }}>
            Seven pictures. That is the whole mechanism.
          </h1>
          <p className="lede" style={{ marginTop: 20 }}>
            Built on TapeOut, on X Layer mainnet: payoffs taped out as logic circuits, a vault
            whose arithmetic bounds what any of them can do, and settlement nobody needs to be
            trusted with.
          </p>
          <div className="checks" style={{ marginTop: 24 }}>
            {[
              ["compute", "TapeOut circuits · a netlist NFT"],
              ["bound", "the conservation envelope · in the vault"],
              ["settle", "a named round · no keeper"],
            ].map(([k, v]) => (
              <div key={k}>
                <span className="k">{k}</span>
                <span className="v">{v}</span>
              </div>
            ))}
          </div>
        </div>
      </section>

      <Chapter
        n="One"
        title="A payoff is a circuit, not code."
        sub="Which is what makes it something neither side can argue about afterwards."
        figure={<Chip />}
        caption={
          <>
            An instrument&rsquo;s payoff function is a <strong>netlist</strong> — a list of logic
            gates — taped out onto a TapeOut processor as an NFT. A contract can read the clock,
            see the caller and consult its own storage, so what it does depends on when and by whom
            it is asked. A netlist has no opcode for any of that. Given the same reading it returns
            the same number, for everybody, forever.
          </>
        }
        links={[
          ["The standard", "TAP-02 · netlist encoding", spec("35-tap-02-interfaces-used-verified-from-v800-source")],
          ["Our compiler", "tools/compile_instruments.py", repoFile("tools/compile_instruments.py")],
          ["Proved on", "all 16,777,216 inputs", spec("1618-the-exhaustive-check-earned-its-keep-on-the-first-run")],
        ]}
      />

      <Chapter
        n="Two"
        title="The vault only lets it choose a split."
        sub="So a payoff written by a stranger needs no review before money goes near it."
        figure={<Envelope />}
        caption={
          <>
            A payoff circuit returns <strong>one number</strong>. The vault clamps it against a
            denominator the instrument declared and does the division itself:{" "}
            <span className="mono">w = min(num, den) × 1e18 / den</span>, which is ≤ 1e18 for every
            number a circuit can possibly return. Conservation is therefore arithmetic performed
            outside the circuit, not a property the circuit is trusted to have. The worst a
            malicious or broken netlist can do is misallocate between two claim classes who both
            chose that instrument.
          </>
        }
        extra={
          <p className="note" style={{ marginTop: 14 }}>
            It leaves <strong>exactly one unit</strong> of dust, and that is the design rather than
            a bug: the two legs are burned by different people at different times, so each payout
            floors independently and neither can be the other&rsquo;s remainder. There is no sweep
            function, because a sweep would be a privileged withdrawal and this protocol has none.
          </p>
        }
        links={[
          ["The library", "src/PayoffCircuit.sol", repoFile("src/PayoffCircuit.sol")],
          ["The rounding argument", "§8.3", spec("83-rounding-has-exactly-one-safe-direction")],
          ["Where we had it wrong", "§16.27", spec("1627-the-junior-payout-is-the-remainder-and-fill-rounding-does-not-compound-wrong-twice")],
        ]}
      />

      <Chapter
        n="Three"
        title="Nobody can change the interpreter."
        sub="This is the finding the rest of the design rests on, and it is newer than the documentation."
        figure={<Frozen />}
        caption={
          <>
            TapeOut&rsquo;s processors are beacon proxies, and every published description of them
            — including TapeOut&rsquo;s own TAP-02 and TAP-10, and Cerebr&rsquo;s README — says the
            interpreter behind the beacon can be replaced.{" "}
            <strong>On X Layer that stopped being true on 22 October 2026.</strong> Both circuit
            beacons had their ownership renounced in one deliberate transaction, and the beacon
            address inside every processor proxy is a bytecode immutable rather than a storage slot.
            So the interpreter is frozen for every processor on the chain, nobody can change it, and
            TAP-02&rsquo;s one remaining open question — when stored netlists become immutable — is
            already answered here, by a mechanism the specification does not mention.
          </>
        }
        extra={
          <>
            <p className="note" style={{ marginTop: 14 }}>
              Check it without taking our word for it. The answer is the zero address:
            </p>
            <Cast
              cmd={`cast call ${CIRCUIT_BEACON} "owner()(address)" \\\n  --rpc-url https://rpc.xlayer.tech`}
            />
            <p className="note" style={{ marginTop: 12 }}>
              The pattern of pinning the beacon is <strong>Stego&rsquo;s</strong> — MIT, and we
              understated them in an earlier draft. Our implementation is independent and adds the
              netlist pin, but the idea came from reading theirs and it belongs to them.
            </p>
          </>
        }
        links={[
          ["The beacon", "owner() is 0x0", `https://www.okx.com/web3/explorer/xlayer/address/${CIRCUIT_BEACON}`],
          ["Full evidence", "§3.2 · the bisected block", spec("32-the-interpreter-is-immutable--and-this-is-new")],
          ["What we got wrong", "§16.6", spec("166-tapeouts-processors-are-upgradeable-so-a-netlists-meaning-is-not-permanent-wrong-since-22-october-2026-and-still-the-published-position-everywhere")],
        ]}
      />

      <Chapter
        n="Four"
        title="The price is a reading somebody names, and anyone can challenge it."
        sub="No oracle committee, no keeper, and nothing watching a price."
        figure={<Schedule />}
        caption={
          <>
            An instrument&rsquo;s observation instants are <strong>terms</strong>. Settling means
            naming a feed round, and the vault checks it: that it exists, that the answer is
            positive, that it falls inside a two-sided window, and that it scales the way the terms
            declared. Anyone may do this, nobody has to, and a challenger who names a{" "}
            <em>closer</em> reading replaces it. If nobody ever settles, a fallback weight agreed
            in advance applies after a declared delay.
          </>
        }
        extra={
          <p className="note" style={{ marginTop: 14 }}>
            Honest limit: a tight window is a bet that the feed publishes in a particular hour.
            Measured gaps between BTC/USD rounds on this chain run from minutes to three hours, and
            on mainnet our first attempt reverted <span className="mono">OutsideWindow</span>{" "}
            because the newest round was 73 minutes old — <strong>every fork test had chosen a
            schedule mainnet cannot choose.</strong> The live series use a one-day window because
            of it.
          </p>
        }
        links={[
          ["The checker", "src/Observation.sol · never reverts", repoFile("src/Observation.sol")],
          ["The mainnet lesson", "§16.29", spec("1629-every-fork-test-chose-an-observation-schedule-mainnet-cannot-choose")],
          ["Challenge griefing", "accepted and bounded · A-1", `${REPO}/blob/master/AUDIT.md`],
        ]}
      />

      <Chapter
        n="Five"
        title="A barrier needs no latch. It needs a declared schedule."
        sub="The cleverest thing in the design, and it came out of being wrong about the opposite."
        figure={<Barrier />}
        caption={
          <>
            A barrier looks stateful — &ldquo;has the price <em>ever</em> touched B&rdquo; — and a
            stateful barrier needs something watching the price, which is a keeper, which this
            design refuses to have. But over a <strong>finite set of named moments</strong> the
            question is a pure function of the readings at those moments. So the barrier is
            combinational, one transaction settles it, and no keeper exists. The two series in{" "}
            <span className="mono">test/fork/BarrierPath.t.sol</span> read the same four real BTC
            rounds and differ only in where the barrier sits: one pays 0.7996, the other pays
            nothing.
          </>
        }
        extra={
          <p className="note" style={{ marginTop: 14 }}>
            Chasing the latch is what surfaced a real bug: overlapping windows let{" "}
            <strong>one</strong> feed round answer several points of a declared path, so a
            four-point barrier could have been settled with a single sample. Fixed structurally —
            same-feed instants must now be more than <span className="mono">2 × window</span>{" "}
            apart.
          </p>
        }
        links={[
          ["The design", "§6.6", spec("66-a-barrier-needs-no-latch-it-needs-a-declared-schedule")],
          ["Where we had it wrong", "§16.24", spec("1624-the-barrier-needs-nlatch--1-wrong-and-it-was-hiding-a-worse-problem")],
          ["The bug it surfaced", "§16.26", spec("1626-a-declared-path-could-be-answered-with-one-reading-found-by-audit-fixed-structurally")],
        ]}
      />

      <Chapter
        n="Six"
        title="Two people, not a pool."
        sub="Because this chain does not have the market a split-token vault would need."
        figure={<Trade />}
        caption={
          <>
            A maker deposits collateral, names an ask and keeps the leg they want. A taker reads
            the terms, pays the ask and keeps the other. There is no pool, no market maker and no
            liquidity assumption — the legs are created <strong>as a trade</strong>. The reason is
            measured rather than aesthetic: there is 0.311 NVDAx across every Uniswap v4 pool on X
            Layer, so a vault that hands you two tokens and assumes you can sell one is assuming
            something false here.
          </>
        }
        links={[
          ["The argument", "§2.9 · a counterparty, not a market", spec("29-a-counterparty-not-a-market")],
          ["The vault", "src/StampSeries.sol", repoFile("src/StampSeries.sol")],
          ["Take one now", "the live offer", "/app"],
        ]}
      />

      <Chapter
        n="Seven"
        title="The author of the payoff gets paid."
        sub="On mainnet, already, with no agreement and no invoice."
        figure={<Fee />}
        caption={
          <>
            Every deposit pays a fee to <strong>whoever holds the circuit&rsquo;s NFT</strong>. It
            is capped at 0.50% in code, it is not discretionary, not upgradeable and not ours to
            redirect — it sits in the instrument&rsquo;s terms, so it sits in the terms digest, so
            it sits in the series&rsquo; address. An instrument with a different fee is a different
            instrument at a different address.
          </>
        }
        extra={
          <p className="note" style={{ marginTop: 14 }}>
            <strong>Stamp itself takes nothing</strong>, and there is no admin key that could add a
            protocol fee. Disclosed plainly: on series #3 we hold circuit 2, so that fee returns to
            us. The claim is not that we earned five stand-in tokens — it is that the path executes
            unprivileged, and that on an instrument somebody else taped out the identical path pays
            them instead, with no way for us to interfere.
          </p>
        }
        links={[
          ["Who pays what", "BUSINESS.md", `${REPO}/blob/master/BUSINESS.md`],
          ["The ceiling", "MAX_AUTHOR_FEE_BPS = 50", repoFile("src/Instrument.sol")],
          ["Our processor", "CPU #436", `https://www.okx.com/web3/explorer/xlayer/address/${STAMP_CPU}`],
        ]}
      />

      {/* ── what it does not have ─────────────────────────────────────────────── */}
      <section className="band">
        <div className="wrap">
          <h2 className="claim sm" style={{ maxWidth: "20ch" }}>
            Six things it does not have.
          </h2>
          <p className="note" style={{ marginTop: 12 }}>
            Each of these is a missing function rather than a disabled one, which is the stronger
            version of the claim: there is no owner to renounce, no pause to forget to remove and
            no upgrade path to argue about.
          </p>
          <div className="checks" style={{ marginTop: 20 }}>
            {[
              ["No owner", "on any contract here"],
              ["No pause", "nothing can be halted"],
              ["No upgrade", "the code is the code"],
              ["No keeper", "nothing watches a price"],
              ["No curator", "no whitelist, no bond, no slashing"],
              ["No privileged withdrawal", "three exits, plus the author fee"],
            ].map(([k, v]) => (
              <div key={k}>
                <span className="k">{k}</span>
                <span className="v">{v}</span>
              </div>
            ))}
          </div>
          <div className="row" style={{ marginTop: 28 }}>
            <Link className="btn" href="/app">
              Price one, then take one
            </Link>
            <Link className="btn ghost" href="/verify">
              Check all of this
            </Link>
          </div>
        </div>
      </section>
    </>
  );
}

function Chapter({
  n, title, sub, figure, caption, extra, links,
}: {
  n: string;
  title: string;
  sub: string;
  figure: React.ReactNode;
  caption: React.ReactNode;
  extra?: React.ReactNode;
  links: readonly (readonly [string, string, string])[];
}) {
  return (
    <section className="band">
      <div className="wrap">
        <p className="eyebrow">{n}</p>
        <h2 className="claim sm" style={{ marginTop: 10, maxWidth: "26ch" }}>
          {title}
        </h2>
        <p className="lede" style={{ marginTop: 12, maxWidth: "58ch" }}>
          {sub}
        </p>
        <div className="figure" style={{ marginTop: 22 }}>
          {figure}
        </div>
        <p className="cap">{caption}</p>
        {extra}
        <div className="checks" style={{ marginTop: 22 }}>
          {links.map(([k, v, href]) => (
            <a key={k} href={href} target={href.startsWith("/") ? undefined : "_blank"}
               rel={href.startsWith("/") ? undefined : "noreferrer"}>
              <span className="k">{k}</span>
              <span className="v">{v}</span>
            </a>
          ))}
        </div>
      </div>
    </section>
  );
}
