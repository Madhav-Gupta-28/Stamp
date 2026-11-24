"use client";

import Link from "next/link";
import { Machine } from "@/components/mech/Machine";
import { EnvelopeMech } from "@/components/mech/Envelope";
import { Settlement } from "@/components/mech/Settlement";
import { Rise, SmoothScroll, WordReveal } from "@/components/Motion";
import { CIRCUIT_BEACON, REPO, STAMP_CPU, repoFile, spec } from "@/lib/chain";

/**
 * How it works, in three pictures.
 *
 * The rule this page is written to: a reader gets the whole mechanism from the
 * three figures alone, with the prose switched off. Every chapter is a numeral,
 * one claim, one line under it, the picture, and the links that let somebody go
 * and disagree. If a sentence is not doing one of those four jobs it is gone.
 *
 * Nothing was cut to get from seven chapters to three. Each figure absorbs the
 * ones that were arguing for the same thing — the netlist and the frozen
 * interpreter are one claim, the conservation envelope and the fee ceiling are
 * one piece of arithmetic, and the trade, the schedule and the barrier are
 * three consequences of refusing to have a keeper. Every link that sat under a
 * chapter still sits under the figure that absorbed it.
 */
export default function How() {
  return (
    <>
      <SmoothScroll />

      <section className="band open" style={{ paddingTop: 92, paddingBottom: 56 }}>
        <div className="wrap">
          <p className="eyebrow" style={{ textAlign: "center" }}>compute · bound · settle</p>
          <WordReveal
            as="h1"
            className="claim"
            style={{ maxWidth: "17ch", margin: "14px auto 0", textAlign: "center" }}
          >
            Three pictures. That is the whole thing.
          </WordReveal>
          <Rise
            as="p"
            className="lede"
            delay={120}
            style={{ margin: "20px auto 0", textAlign: "center", maxWidth: "44ch" }}
          >
            What decides the payoff, what the money is allowed to do, and who closes it.
          </Rise>
        </div>
      </section>

      <Chapter
        n="One"
        title="The payoff is a chip."
        sub="Nobody has to review it, because there is nothing in it that could read the world."
        links={[
          ["The standard", "TAP-02 · netlist encoding", spec("35-tap-02-interfaces-used-verified-from-v800-source")],
          ["Our compiler", "tools/compile_instruments.py", repoFile("tools/compile_instruments.py")],
          ["Proved on", "all 16,777,216 inputs", spec("1618-the-exhaustive-check-earned-its-keep-on-the-first-run")],
          ["The beacon", "owner() is 0x0", `https://www.okx.com/web3/explorer/xlayer/address/${CIRCUIT_BEACON}`],
          ["Full evidence", "§3.2 · the bisected block", spec("32-the-interpreter-is-immutable--and-this-is-new")],
          ["What we got wrong", "§16.6", spec("166-tapeouts-processors-are-upgradeable-so-a-netlists-meaning-is-not-permanent-wrong-since-22-october-2026-and-still-the-published-position-everywhere")],
        ]}
      >
        <Machine />
      </Chapter>

      <Chapter
        n="Two"
        title="The chip picks the split. It cannot pick anything else."
        sub="Hand the vault nonsense and the money is still only ever divided in two."
        links={[
          ["The library", "src/PayoffCircuit.sol", repoFile("src/PayoffCircuit.sol")],
          ["The rounding argument", "§8.3", spec("83-rounding-has-exactly-one-safe-direction")],
          ["Where we had it wrong", "§16.27", spec("1627-the-junior-payout-is-the-remainder-and-fill-rounding-does-not-compound-wrong-twice")],
          ["Who pays what", "BUSINESS.md", `${REPO}/blob/main/BUSINESS.md`],
          ["The ceiling", "MAX_AUTHOR_FEE_BPS = 50", repoFile("src/Instrument.sol")],
          ["Our processor", "CPU #436", `https://www.okx.com/web3/explorer/xlayer/address/${STAMP_CPU}`],
        ]}
      >
        <EnvelopeMech />
      </Chapter>

      <Chapter
        n="Three"
        title="Nobody watches it. Anyone can close it."
        sub="And anyone who can name a better reading of the price gets to replace yours."
        links={[
          ["The checker", "src/Observation.sol · never reverts", repoFile("src/Observation.sol")],
          ["The mainnet lesson", "§16.29", spec("1629-every-fork-test-chose-an-observation-schedule-mainnet-cannot-choose")],
          ["Challenge griefing", "accepted and bounded · A-1", `${REPO}/blob/main/AUDIT.md`],
          ["The barrier design", "§6.6", spec("66-a-barrier-needs-no-latch-it-needs-a-declared-schedule")],
          ["The bug it surfaced", "§16.26", spec("1626-a-declared-path-could-be-answered-with-one-reading-found-by-audit-fixed-structurally")],
          ["The argument", "§2.9 · a counterparty, not a market", spec("29-a-counterparty-not-a-market")],
        ]}
      >
        <Settlement />
      </Chapter>

      {/* ── the absences ──────────────────────────────────────────────────── */}
      <section className="band open" style={{ paddingTop: 84, paddingBottom: 96 }}>
        <div className="wrap">
          <WordReveal
            className="claim sm"
            style={{ maxWidth: "18ch", margin: "0 auto", textAlign: "center" }}
          >
            Six things it does not have.
          </WordReveal>
          <Rise
            as="p"
            className="note"
            delay={80}
            style={{ margin: "14px auto 0", textAlign: "center", maxWidth: "48ch" }}
          >
            Each is a missing function rather than a disabled one — no owner to renounce, no pause
            to forget to remove.
          </Rise>
          <Rise className="checks" delay={120} style={{ marginTop: 28 }}>
            {[
              ["No owner", "on any contract here"],
              ["No pause", "nothing can be halted"],
              ["No upgrade", "the code is the code"],
              ["No keeper", "nothing watches a price"],
              ["No curator", "no whitelist, no slashing"],
              ["No privileged exit", "three ways out, all public"],
            ].map(([k, v]) => (
              <div key={k}>
                <span className="k">{k}</span>
                <span className="v">{v}</span>
              </div>
            ))}
          </Rise>
          <Rise
            className="row"
            delay={180}
            style={{ marginTop: 34, justifyContent: "center" }}
          >
            <Link className="btn" href="/app">
              Try it — no wallet
            </Link>
            <Link className="btn ghost" href="/verify">
              Check all of this
            </Link>
          </Rise>
        </div>
      </section>
    </>
  );
}

/**
 * One idea: numeral, claim, one line, the picture, and somewhere to go and
 * disagree. The links are the point — a page about how something works that
 * ends in prose rather than in something checkable is not making the claim
 * this project makes.
 */
function Chapter({
  n,
  title,
  sub,
  children,
  links,
}: {
  n: string;
  title: string;
  sub: string;
  children: React.ReactNode;
  links: readonly (readonly [string, string, string])[];
}) {
  return (
    <section className="chapter">
      <div className="wrap">
        <Rise>
          <p className="num">{n}</p>
          <h2>{title}</h2>
          <p className="sub">{sub}</p>
        </Rise>
        <Rise delay={80}>{children}</Rise>
        <Rise className="checks" delay={120} style={{ marginTop: 22 }}>
          {links.map(([k, v, href]) => (
            <a
              key={k}
              href={href}
              target={href.startsWith("/") ? undefined : "_blank"}
              rel={href.startsWith("/") ? undefined : "noreferrer"}
            >
              <span className="k">{k}</span>
              <span className="v">{v}</span>
            </a>
          ))}
        </Rise>
      </div>
    </section>
  );
}
