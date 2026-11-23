import { describe, expect, it } from "vitest";
import {
  ONE, bps, fmtW, fromUnits, group, mulDiv, num, pct, short, toCount, toUnits,
} from "../lib/format";

/**
 * These are the functions the old page got wrong.
 *
 * Every case below that looks paranoid is a real defect from ARCHITECTURE.md
 * §16.36: `BigInt()` accepting "0x2" as a leg count, `toLocaleString()` making
 * money depend on the reader's locale, and `Number` being used on a value that
 * decides what a transaction pays. A port is exactly when those come back, so
 * they are pinned here rather than trusted.
 */

describe("toCount — a leg count is a quantity somebody typed, not a numeric literal", () => {
  it("accepts plain digits", () => {
    expect(toCount("1")).toBe(1n);
    expect(toCount("995")).toBe(995n);
    expect(toCount("0")).toBe(0n);
    expect(toCount("  42  ")).toBe(42n);
  });

  // The whole point. `BigInt("0x2")` is 2n, which is a silent reinterpretation
  // of what the person typed.
  it.each(["0x2", "0b11", "0o7", "1e3", "1.5", "-1", "", " ", ".", "1,000", "٣", "1n", "Infinity"])(
    "rejects %j",
    (bad) => {
      expect(toCount(bad)).toBeNull();
    },
  );
});

describe("toUnits — exact, never via Number", () => {
  it("parses decimals exactly", () => {
    expect(toUnits("0.1", 18)).toBe(10n ** 17n);
    expect(toUnits("1", 6)).toBe(1_000_000n);
    expect(toUnits("0.000001", 6)).toBe(1n);
    expect(toUnits("123.456", 6)).toBe(123_456_000n);
    expect(toUnits("0", 6)).toBe(0n);
    expect(toUnits(" 5 ", 6)).toBe(5_000_000n);
    expect(toUnits("61876", 2)).toBe(6_187_600n);
  });

  it("truncates past the token's precision rather than rounding up", () => {
    // Rounding up would let a display value exceed what the user holds.
    expect(toUnits("0.0000001", 6)).toBe(0n);
    expect(toUnits("1.9999999", 6)).toBe(1_999_999n);
  });

  it("returns null on anything that is not a plain non-negative decimal", () => {
    for (const bad of ["", ".", "1.2.3", "-1", "1e3", "abc", "0x1", "1,5", "+1"]) {
      expect(toUnits(bad, 6), bad).toBeNull();
    }
  });

  it("round-trips through fromUnits", () => {
    for (const s of ["0", "1", "995", "0.000001", "123.456789", "1000000"]) {
      const u = toUnits(s, 6);
      expect(u).not.toBeNull();
      expect(toUnits(fromUnits(u as bigint, 6).replace(/,/g, ""), 6)).toBe(u);
    }
  });
});

describe("fromUnits — locale-independent, because money must not depend on where you sit", () => {
  it("formats without toLocaleString", () => {
    expect(fromUnits(995_000_000n, 6)).toBe("995");
    expect(fromUnits(1n, 6)).toBe("0.000001");
    expect(fromUnits(0n, 6)).toBe("0");
    expect(fromUnits(1_234_567_890_123n, 6)).toBe("1,234,567.890123");
    expect(fromUnits(10n ** 18n, 18)).toBe("1");
  });

  it("groups with a comma whatever the host locale is", () => {
    // In de-DE, toLocaleString returns "1.234.567" and the grouping separator
    // becomes indistinguishable from the decimal point.
    expect(group("1234567")).toBe("1,234,567");
    expect(group("100")).toBe("100");
    expect(group("1000")).toBe("1,000");
    expect(fromUnits(84_139_275n, 6)).toBe("84.139275");
  });

  it("honours maxFrac without rounding", () => {
    expect(fromUnits(1_999_999n, 6, 2)).toBe("1.99");
  });

  it("handles decimals === 0", () => {
    expect(fromUnits(995n, 0)).toBe("995");
    expect(fromUnits(1_000_000n, 0)).toBe("1,000,000");
  });
});

describe("the weight, and the arithmetic the vault actually does", () => {
  it("prints w in full, because the digits are the claim", () => {
    expect(fmtW(1_956_947_162_426_614n)).toBe("0.001956947162426614");
    expect(fmtW(841_392_754_060_224_873n)).toBe("0.841392754060224873");
    expect(fmtW(ONE)).toBe("1.000000000000000000");
    expect(fmtW(0n)).toBe("0.000000000000000000");
  });

  it("matches the settlement of series #1, to the unit", () => {
    const w = 1_956_947_162_426_614n;
    const amount = 100_000_000n;
    const floor = mulDiv(amount, w, ONE);
    const upside = mulDiv(amount, ONE - w, ONE);
    expect(floor).toBe(195_694n);
    expect(upside).toBe(99_804_305n);
    // The predicted dust: both legs floor independently, so one unit stays.
    expect(amount - floor - upside).toBe(1n);
  });

  it("matches the settlement of series #2, to the unit", () => {
    const w = 841_392_754_060_224_873n;
    const amount = 100_000_000n;
    const floor = mulDiv(amount, w, ONE);
    const upside = mulDiv(amount, ONE - w, ONE);
    expect(floor).toBe(84_139_275n);
    expect(upside).toBe(15_860_724n);
    expect(amount - floor - upside).toBe(1n);
  });

  it("derives series #2's w from the collar itself", () => {
    // w = min(K, S) / S, with K = 5,000,000 and S = 5,942,528 (cents).
    const K = 5_000_000n;
    const S = 5_942_528n;
    const w = (K < S ? K : S) * ONE / S;
    expect(w).toBe(841_392_754_060_224_873n);
  });

  it("never lets w exceed ONE, whatever the circuit returns", () => {
    const den = 5_942_528n;
    for (const num_ of [0n, 1n, den - 1n, den, den + 1n, 2n ** 200n, 2n ** 256n - 1n]) {
      const w = (num_ < den ? num_ : den) * ONE / den;
      expect(w).toBeLessThanOrEqual(ONE);
    }
  });

  it("formats shares and basis points", () => {
    expect(pct(841_392_754_060_224_873n)).toBe("84.14%");
    expect(pct(ONE)).toBe("100.00%");
    expect(bps(841_392_754_060_224_873n)).toBe("8,413");
  });
});

describe("small helpers", () => {
  it("abbreviates an address but leaves a short string alone", () => {
    expect(short("0x752706fF54C93C2Bd699578b31D58c459138a903")).toBe("0x7527…a903");
    expect(short("short")).toBe("short");
  });

  it("groups plain numbers", () => {
    expect(num(76_388_226)).toBe("76,388,226");
    expect(num(50n)).toBe("50");
  });
});
