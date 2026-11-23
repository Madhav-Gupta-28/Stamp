/**
 * Money, formatted exactly.
 *
 * Nothing here goes through `Number` on a value that decides what a transaction
 * pays, and nothing goes through `toLocaleString`. Both have cost this project a
 * real bug and both are easy to reach for, so the safe versions live in one
 * file with the reasons attached.
 */

export const ONE = 10n ** 18n;
export const MAX_UINT256 = (1n << 256n) - 1n;

/**
 * Group digits with an explicit comma.
 *
 * `toLocaleString()` returns whatever the viewer's browser is set to: in de-DE
 * it gives "1.234.567", so a balance of 1,234,567.89 renders as
 * "1.234.567.890000" and the grouping separator is indistinguishable from the
 * decimal point. A money readout must not depend on where the reader happens to
 * be sitting.
 */
export const group = (digits: string) => digits.replace(/\B(?=(\d{3})+(?!\d))/g, ",");

/**
 * Parse a decimal string into integer units, exactly.
 *
 * Never via `Number`: "0.1" is not 0.1 in binary floating point, and this value
 * decides what a transaction pays. Returns `null` -- rather than throwing or
 * guessing -- on anything that is not a plain non-negative decimal, so a typo
 * cannot become a number.
 */
export function toUnits(str: string, decimals: number): bigint | null {
  const m = String(str).trim().match(/^(\d*)(?:\.(\d*))?$/);
  if (!m) return null;
  if (m[1] === "" && (m[2] === undefined || m[2] === "")) return null;
  const whole = m[1] || "0";
  const frac = (m[2] || "").slice(0, decimals).padEnd(decimals, "0");
  return BigInt(whole + frac);
}

/** The inverse, also exact, with locale-independent grouping. */
export function fromUnits(v: bigint | number | string, decimals: number, maxFrac?: number): string {
  let n = BigInt(v);
  const neg = n < 0n;
  if (neg) n = -n;
  if (decimals === 0) return (neg ? "-" : "") + group(n.toString());
  const d = n.toString().padStart(decimals + 1, "0");
  let frac = d.slice(d.length - decimals);
  if (maxFrac !== undefined) frac = frac.slice(0, maxFrac);
  frac = frac.replace(/0+$/, "");
  const whole = group(BigInt(d.slice(0, d.length - decimals)).toString());
  return (neg ? "-" : "") + (frac ? `${whole}.${frac}` : whole);
}

/**
 * A whole count, parsed exactly.
 *
 * `BigInt()` is not usable for this. It throws a raw internal message
 * ("Cannot convert 1.5 to a BigInt") straight onto the page, and it silently
 * accepts "0x2", "0b11" and "0o7" as numbers -- a leg count is a quantity a
 * person typed into a box, not a numeric literal. Returns `null` on anything
 * that is not plain digits.
 */
export function toCount(str: string): bigint | null {
  const t = String(str).trim();
  return /^\d+$/.test(t) ? BigInt(t) : null;
}

/** `w` has 18 decimals. Printed in full, because the digits are the claim. */
export const fmtW = (w: bigint) => {
  const d = w.toString().padStart(19, "0");
  return `${d.slice(0, d.length - 18)}.${d.slice(d.length - 18)}`;
};

/** `w` as a share, to two decimal places. */
export const pct = (w: bigint) => (Number((w * 1000000n) / ONE) / 10000).toFixed(2) + "%";

/** `w` in basis points, grouped. */
export const bps = (w: bigint) => group(String(Number((w * 10000n) / ONE)));

export const num = (n: bigint | number) => group(BigInt(n).toString());

export const short = (a: string) => (a.length > 12 ? `${a.slice(0, 6)}…${a.slice(-4)}` : a);

/** ISO, in UTC. A local timestamp on a settlement instant is a different claim. */
export const ts = (t: bigint | number) => {
  const n = Number(t);
  if (!n) return "—";
  return new Date(n * 1000).toISOString().replace("T", " ").slice(0, 19) + "Z";
};

export const dur = (seconds: bigint | number) => {
  const s = Number(seconds);
  if (!s) return "0 s";
  const d = Math.floor(s / 86400);
  const h = Math.floor((s % 86400) / 3600);
  const m = Math.floor((s % 3600) / 60);
  const parts = [d && `${d} d`, h && `${h} h`, m && `${m} min`].filter(Boolean) as string[];
  return parts.length ? parts.join(" ") : `${s} s`;
};

/** mulDiv, floored -- the same direction `StampSeries._claim` rounds. */
export const mulDiv = (a: bigint, b: bigint, c: bigint) => (a * b) / c;

/**
 * `Observation.Fault` is reported by the lens with +100 added so the two enums
 * cannot be confused; `PayoffCircuit.Fault` is reported as-is. Named rather than
 * printed as a bare integer, because a number a reader cannot interpret is not a
 * disclosure.
 */
const CIRCUIT_FAULT = [
  "none",
  "the processor reverted or hit the gas cap",
  "the return was not the expected ABI shape",
  "the output width did not match the pinned circuit",
  "the observation was the wrong number of bytes",
  "the declared denominator evaluated to zero",
];
const OBS_FAULT = [
  "none",
  "the proof was the wrong shape",
  "the feed reverted",
  "that round does not exist",
  "the answer was not positive",
  "the round is outside the window",
  "decimals() + expo is negative",
  "that source kind is not supported",
];

export function faultName(code: number): string {
  if (code === 0) return "none";
  if (code >= 100) return OBS_FAULT[code - 100] ?? `observation fault ${code}`;
  return CIRCUIT_FAULT[code] ?? `circuit fault ${code}`;
}

/** `DenomKind`, in words. */
export const denomName = (kind: number, constant: bigint, source: number) =>
  kind === 0 ? `constant ${num(constant)}` : `source #${source} (the observation itself)`;

export const PHASE = ["Open", "Settled"] as const;
export const phaseName = (p: number) => PHASE[p] ?? "?";
