import { describe, expect, it } from "vitest";
import {
  CORRECTIONS, LIFECYCLES, LIMITS, SILICON, SPEND, STANDING_OFFER,
} from "../lib/facts";
import { KNOWN_SERIES, MAKER, TAKER } from "../lib/chain";

/**
 * The archive is data, so it can be checked like data.
 *
 * None of this proves the facts are true — EVIDENCE.md and the chain do that.
 * What it catches is the failure that actually happens to a file like this: a
 * hash transcribed with a character missing, a reconciliation that no longer
 * adds up, or an address that drifted out of agreement with lib/chain.ts.
 */

const isTx = (h: string) => /^0x[0-9a-f]{64}$/i.test(h);
const isAddr = (a: string) => /^0x[0-9a-fA-F]{40}$/.test(a);

describe("every hash is a well-formed transaction hash", () => {
  it("in the silicon table", () => {
    for (const r of SILICON) expect(isTx(r.tx), `${r.what}: ${r.tx}`).toBe(true);
  });

  it("in both lifecycles", () => {
    for (const l of LIFECYCLES) {
      for (const e of l.events) {
        if (e.tx) expect(isTx(e.tx), `series ${l.n} ${e.event}`).toBe(true);
        else expect(e.note, `series ${l.n} ${e.event} has neither tx nor note`).toBeTruthy();
      }
    }
  });

  it("on the standing offer", () => {
    expect(isTx(STANDING_OFFER.createTx)).toBe(true);
    expect(isTx(STANDING_OFFER.openTx)).toBe(true);
  });

  it("with no duplicates anywhere", () => {
    const all = [
      ...SILICON.map((r) => r.tx),
      ...LIFECYCLES.flatMap((l) => l.events.map((e) => e.tx).filter(Boolean) as string[]),
      STANDING_OFFER.createTx,
      STANDING_OFFER.openTx,
    ].map((h) => h.toLowerCase());
    expect(new Set(all).size).toBe(all.length);
  });
});

describe("every address is a well-formed address", () => {
  it("in the lifecycles and the offer", () => {
    for (const l of LIFECYCLES) expect(isAddr(l.series), `series ${l.n}`).toBe(true);
    expect(isAddr(STANDING_OFFER.series)).toBe(true);
    expect(isAddr(STANDING_OFFER.floorClaim)).toBe(true);
    expect(isAddr(STANDING_OFFER.upsideClaim)).toBe(true);
    expect(isAddr(MAKER)).toBe(true);
    expect(isAddr(TAKER)).toBe(true);
  });

  it("and the archive agrees with lib/chain.ts about which series is which", () => {
    for (const l of LIFECYCLES) {
      const known = KNOWN_SERIES.find((k) => k.n === l.n);
      expect(known, `series #${l.n} is not in KNOWN_SERIES`).toBeDefined();
      expect(l.series.toLowerCase()).toBe(known!.addr.toLowerCase());
    }
    const standing = KNOWN_SERIES.find((k) => k.n === 3)!;
    expect(STANDING_OFFER.series.toLowerCase()).toBe(standing.addr.toLowerCase());
  });

  it("and the maker and taker are different wallets", () => {
    // A lifecycle between one wallet and itself proves considerably less.
    expect(MAKER.toLowerCase()).not.toBe(TAKER.toLowerCase());
  });
});

describe("the spend reconciliation still adds up", () => {
  it("to the wei", () => {
    // 0.1 - maker - taker = total spent. Shown rather than asserted, because an
    // earlier version of this figure was stale by 0.000164 OKB.
    const [line] = SPEND.reconciliation;
    const nums = line.match(/[\d.]+/g)!.map((x) => x);
    expect(nums).toHaveLength(4);
    const toWei = (s: string) => {
      const [w, f = ""] = s.split(".");
      return BigInt(w + f.padEnd(18, "0").slice(0, 18));
    };
    const [float, maker, taker, spent] = nums.map(toWei);
    expect(float - maker - taker).toBe(spent);
  });

  it("the second line nets out the collateral purchase", () => {
    // Not everything that left the float was spent. 0.025 OKB bought the wNVDAx that
    // series #4 escrows, which is an asset rather than a cost, so it is subtracted on
    // its own line instead of being quietly folded into the headline.
    // Found by shape, not by prefix. This used to exclude the first line with
    // `!l.includes("0.1  -")`, which silently stopped working the moment the float
    // became 0.15 -- the selector would have matched the four-number line instead.
    const line = SPEND.reconciliation.find(
      (l) => /=/.test(l) && (l.match(/[\d.]+/g) ?? []).length === 3,
    )!;
    const nums = line.match(/[\d.]+/g)!;
    expect(nums).toHaveLength(3);
    const toWei = (x: string) => {
      const [w, f = ""] = x.split(".");
      return BigInt(w + f.padEnd(18, "0").slice(0, 18));
    };
    const [left, collateral, protocol] = nums.map(toWei);
    expect(left - collateral).toBe(protocol);
  });

  it("and the headline figure is a prefix of the protocol spend, never a rounding of it", () => {
    // Derived, not pinned. A hardcoded literal here went stale the moment the project
    // spent anything else, and a headline that rounds UP would overstate what was spent
    // by a digit nobody could trace back to the subtraction.
    const line = SPEND.reconciliation.find(
      (l) => /=/.test(l) && (l.match(/[\d.]+/g) ?? []).length === 3,
    )!;
    const protocol = line.split("=")[1].trim();
    const headline = SPEND.total.replace(" OKB", "");
    expect(protocol.startsWith(headline)).toBe(true);
  });
});

describe("the two lifecycles conserve", () => {
  it("each settlement block shows a one-unit shortfall against a 100,000,000 deposit", () => {
    for (const l of LIFECYCLES) {
      const text = l.settlement.join("\n");
      expect(text, `series ${l.n}`).toContain("99,999,999");
      expect(text, `series ${l.n}`).toContain("100,000,000");
      expect(text, `series ${l.n}`).toMatch(/left behind\s+1\s+unit/);
      // Never settled by the fallback: a real observation, not a default.
      expect(text, `series ${l.n}`).toContain("settledByFallback: false");
    }
  });
});

describe("the prose data is complete", () => {
  it("every correction has a verdict, an explanation and a spec anchor", () => {
    for (const c of CORRECTIONS) {
      expect(c.claim.length).toBeGreaterThan(10);
      expect(c.verdict.length).toBeGreaterThan(5);
      expect(c.how.length).toBeGreaterThan(40);
      expect(c.anchor).toMatch(/^16\d/);
    }
  });

  it("every limit has a status, so none reads as an unacknowledged hole", () => {
    for (const l of LIMITS) {
      expect(l.detail.length, l.limit).toBeGreaterThan(30);
      expect(l.status.length, l.limit).toBeGreaterThan(5);
    }
  });

  it("the author fee is at the protocol ceiling on the standing offer", () => {
    expect(STANDING_OFFER.authorFeeBps).toBe(50);
  });
});
