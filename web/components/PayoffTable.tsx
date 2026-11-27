"use client";

import type { Curve } from "@/lib/curve";

/**
 * What it pays, as a table.
 *
 * This was a hand-drawn SVG curve, and the curve was the problem. A reader could
 * see a line bend but could not read a single number off it, and the one question
 * somebody deciding about an order actually has is "if it settles at X, what do I
 * get". A chart answers that only for a reader who already knows what the axes
 * are, which on this page means knowing that x is a scaled integer carrying the
 * source's own exponent.
 *
 * Same data and the same source -- every row is TapeOut's interpreter answering
 * on chain, not a model of the circuit -- sampled down to six rows a person reads
 * in one pass. The full point count is still stated, because that was the claim
 * the picture was really making, and a fault at a point is still called a fault
 * rather than drawn as a gap somebody has to notice.
 */
export default function PayoffTable({ curve }: { curve: Curve | null | undefined }) {
  if (!curve) {
    return (
      <p className="note" style={{ margin: 0 }}>
        Reading the payoff from the chain…
      </p>
    );
  }
  if (curve.error || !curve.xs.length) {
    return (
      <p className="note" style={{ margin: 0 }}>
        {curve.error ?? "The payoff could not be read from the chain."}
      </p>
    );
  }

  // Six evenly spaced samples with both endpoints kept, so the table always spans
  // the whole range the circuit was asked about rather than its middle.
  const n = curve.xs.length;
  const want = Math.min(6, n);
  const rows = Array.from({ length: want }, (_, k) =>
    want === 1 ? 0 : Math.round((k * (n - 1)) / (want - 1)),
  );
  const usd = (x: bigint) =>
    (Number(x) * 10 ** curve.expo).toLocaleString("en-US", {
      minimumFractionDigits: 2,
      maximumFractionDigits: 2,
    });
  const faults = curve.faults.filter((f) => f !== 0).length;

  return (
    <>
      <div className="wide">
        <table className="libtable">
          <thead>
            <tr>
              <th style={{ textAlign: "left" }}>If it settles at</th>
              <th style={{ textAlign: "left" }}>The floor gets</th>
              <th style={{ textAlign: "left" }}>The upside gets</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((i) => {
              const w = Number(curve.ws[i]) / 1e18;
              return (
                <tr key={i}>
                  <td style={{ textAlign: "left" }} className="mono">
                    ${usd(curve.xs[i])}
                  </td>
                  {curve.faults[i] ? (
                    <td style={{ textAlign: "left" }} className="bad" colSpan={2}>
                      the circuit faulted at this price
                    </td>
                  ) : (
                    <>
                      <td style={{ textAlign: "left" }} className="floor">
                        {(w * 100).toFixed(1)}%
                      </td>
                      <td style={{ textAlign: "left" }} className="up">
                        {((1 - w) * 100).toFixed(1)}%
                      </td>
                    </>
                  )}
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
      <p className="note" style={{ marginTop: 10 }}>
        Read at <strong>{curve.points}</strong> prices on chain
        {faults === 0 ? ", none of which faulted" : `, ${faults} of which faulted`}. The two
        columns always sum to 100%, at every price, which is the whole guarantee.
      </p>
    </>
  );
}
