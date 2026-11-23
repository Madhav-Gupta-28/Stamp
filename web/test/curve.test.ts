import { describe, expect, it } from "vitest";
import { GAS_BUDGET, GAS_CAP, POINT_LADDER } from "../lib/curve";

/**
 * The gas ladder is the measured constraint that shapes the read layer.
 *
 * Measured on all three X Layer endpoints: series #1's 33-point curve is
 * 45,351,354 gas against a 50,000,000 cap, and 41 points is refused. The ladder
 * exists so that a curve degrades instead of vanishing. These are the
 * properties that must hold for that to work at all; `npm run verify:reads`
 * re-measures the gas itself against mainnet.
 */

describe("the curve gas budget", () => {
  it("leaves real headroom under the node's cap", () => {
    expect(GAS_BUDGET).toBeLessThan(GAS_CAP);
    // A fifth, so somebody else's circuit with a gate count we do not control
    // has somewhere to land.
    expect(GAS_BUDGET).toBe((GAS_CAP * 4n) / 5n);
  });

  it("descends, so each rung is cheaper than the last", () => {
    for (let i = 1; i < POINT_LADDER.length; i++) {
      expect(POINT_LADDER[i]).toBeLessThan(POINT_LADDER[i - 1]);
    }
  });

  it("is odd at every rung, so a knee lands on a point rather than between two", () => {
    for (const p of POINT_LADDER) expect(p % 2).toBe(1);
  });

  it("starts where the old page's fixed constant was, and has somewhere to go", () => {
    expect(POINT_LADDER[0]).toBe(33);
    expect(POINT_LADDER.length).toBeGreaterThan(2);
    // Measured: series #1 costs ~1.374 M gas per point. The last rung must fit
    // inside the budget even at that rate.
    const worstPerPoint = 1_374_000n;
    expect(BigInt(POINT_LADDER[POINT_LADDER.length - 1]) * worstPerPoint).toBeLessThan(GAS_BUDGET);
  });

  it("would reject the point count the node actually refused", () => {
    // 41 points measured at 56,326,917 gas.
    expect(POINT_LADDER).not.toContain(41);
    expect(56_326_917n).toBeGreaterThan(GAS_CAP);
  });
});
