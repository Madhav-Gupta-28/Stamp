"use client";

import { Machine } from "@/components/mech/Machine";
import { EnvelopeMech } from "@/components/mech/Envelope";
import { Settlement } from "@/components/mech/Settlement";
import CurveChart from "@/components/Curve";
import { Rise, SmoothScroll, WordReveal } from "@/components/Motion";
import { CIRCUIT_BEACON, REPO, STAMP_CPU, repoFile, spec } from "@/lib/chain";
import { useCurve, useSeries } from "@/lib/useStamp";

/**
 * How it works, in three pictures.
 *
 * The rule: a reader gets the whole mechanism from the three figures alone,
 * with the prose switched off. A chapter is a numeral, one claim, one line, the
 * picture, and the links that let somebody go and disagree. If a sentence is
 * not doing one of those four jobs it is not here.
 *
 * Nothing was cut to get from seven chapters to three. Each figure absorbs the
 * ones that argued for the same thing, and every link that sat under a chapter
 * still sits under the figure that absorbed it — as a chip rather than a card,
 * because twenty of them as cards was a second page of furniture under a figure
 * meant to be the whole point.
 */
export default function How() {
  const { data: series } = useSeries();
  const list = series ?? [];
  const a = useCurve(list[0]);
  const b = useCurve(list[1]);

  return (
    <>
      <SmoothScroll />

      {/* Deliberately small. This page's job is the three figures; a full
          screen of title before the first one is a toll gate. */}
      <section className="band open" style={{ paddingTop: 56, paddingBottom: 20 }}>
        <div className="wrap">
          <WordReveal
            as="h1"
            className="claim sm"
            style={{ maxWidth: "20ch", margin: "0 auto", textAlign: "center" }}
          >
            Three pictures. That is the whole thing.
          </WordReveal>
        </div>
      </section>

      <Chapter
        n="One"
        title="The payoff is a chip."
        sub="Which is why nobody has to review it."
        links={[
          ["standard", "TAP-02", spec("35-tap-02-interfaces-used-verified-from-v800-source")],
          ["compiler", "compile_instruments.py", repoFile("tools/compile_instruments.py")],
          ["proved on", "16,777,216 inputs", spec("1618-the-exhaustive-check-earned-its-keep-on-the-first-run")],
          ["beacon", "owner() is 0x0", `https://www.okx.com/web3/explorer/xlayer/address/${CIRCUIT_BEACON}`],
          ["evidence", "§3.2", spec("32-the-interpreter-is-immutable--and-this-is-new")],
          ["we got this wrong", "§16.6", spec("166-tapeouts-processors-are-upgradeable-so-a-netlists-meaning-is-not-permanent-wrong-since-22-october-2026-and-still-the-published-position-everywhere")],
        ]}
      >
        <Machine />

        {/* The two curves used to be a section of /app arguing that the lens
            flatters nothing. They belong here: they are simply what two
            different chips answer, which is this chapter's claim with the
            evidence attached. */}
        <Rise delay={120} style={{ marginTop: 18 }}>
          <div className="beside" style={{ alignItems: "start", gap: 18 }}>
            <CurveChart curve={a.data} label="Payoff curve for series #1" compact />
            <CurveChart curve={b.data} label="Payoff curve for series #2" compact />
          </div>
          <p className="cap" style={{ textAlign: "center", margin: "14px auto 0" }}>
            Two chips, same lens. Ours is a clean floor; a stranger&rsquo;s is jagged, because it is
            a logic circuit and not a financial payoff — and a drawing that smoothed it into
            something plausible would be <strong>lying</strong>.
          </p>
        </Rise>
      </Chapter>

      <Chapter
        n="Two"
        title="The chip picks the split. Nothing else."
        sub="Hand the vault nonsense and the money is still only ever divided in two."
        links={[
          ["library", "PayoffCircuit.sol", repoFile("src/PayoffCircuit.sol")],
          ["rounding", "§8.3", spec("83-rounding-has-exactly-one-safe-direction")],
          ["we got this wrong", "§16.27", spec("1627-the-junior-payout-is-the-remainder-and-fill-rounding-does-not-compound-wrong-twice")],
          ["who pays what", "BUSINESS.md", `${REPO}/blob/main/BUSINESS.md`],
          ["the ceiling", "MAX_AUTHOR_FEE_BPS = 50", repoFile("src/Instrument.sol")],
          ["our processor", "CPU #436", `https://www.okx.com/web3/explorer/xlayer/address/${STAMP_CPU}`],
        ]}
      >
        <EnvelopeMech />
      </Chapter>

      <Chapter
        n="Three"
        title="Nobody watches it. Anyone can close it."
        sub="And anyone with a closer reading of the price replaces yours."
        links={[
          ["the checker", "Observation.sol", repoFile("src/Observation.sol")],
          ["mainnet lesson", "§16.29", spec("1629-every-fork-test-chose-an-observation-schedule-mainnet-cannot-choose")],
          ["griefing", "bounded · A-1", `${REPO}/blob/main/AUDIT.md`],
          ["barriers", "§6.6", spec("66-a-barrier-needs-no-latch-it-needs-a-declared-schedule")],
          ["the bug it found", "§16.26", spec("1626-a-declared-path-could-be-answered-with-one-reading-found-by-audit-fixed-structurally")],
          ["the argument", "§2.9", spec("29-a-counterparty-not-a-market")],
        ]}
      >
        <Settlement />
      </Chapter>

      {/* ── the absences ──────────────────────────────────────────────────── */}
      <section className="band open" style={{ paddingTop: 76, paddingBottom: 92 }}>
        <div className="wrap">
          <WordReveal
            className="claim sm"
            style={{ maxWidth: "18ch", margin: "0 auto", textAlign: "center" }}
          >
            Six things it does not have.
          </WordReveal>
          <Rise
            as="p"
            delay={80}
            style={{
              margin: "14px auto 0",
              textAlign: "center",
              maxWidth: "52ch",
              fontSize: 15,
              color: "var(--upside-ink)",
              fontWeight: 500,
            }}
          >
            Each is a missing function, not a disabled one.
          </Rise>
          {/* Three across, two deep. Six in an auto-fit grid wrapped five and
              one, which reads as a layout accident rather than a list. */}
          <Rise
            className="checks"
            delay={120}
            style={{ marginTop: 28, gridTemplateColumns: "repeat(auto-fit, minmax(240px, 1fr))" }}
          >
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
        <Rise delay={80} style={{ marginTop: 30 }}>
          {children}
        </Rise>
        <Rise className="chips" delay={160}>
          {links.map(([k, v, href]) => (
            <a key={k} href={href} target="_blank" rel="noreferrer">
              <span className="n">{k}</span>
              {v} ↗
            </a>
          ))}
        </Rise>
      </div>
    </section>
  );
}
