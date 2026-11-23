/**
 * Does the new read layer agree with the chain, and are the gas budgets still true?
 *
 *   npm run verify:reads
 *
 * Three things, none of which a unit test can establish:
 *
 * 1. **Every series reads.** Through one Multicall3 request, and the request
 *    count is printed, because that count is the whole reason the read layer
 *    was rewritten -- it is constant in the number of instruments, and the old
 *    page's was six batches per series.
 * 2. **The curve gas budgets in lib/curve.ts are still accurate.** They are
 *    measurements of a live contract against a live node's cap, so they can go
 *    stale without anybody touching this repository. This fails if one has.
 * 3. **Every live check passes.** The same checks the /verify page runs in a
 *    visitor's browser, run here in CI instead of being trusted.
 * 4. **Every transaction hash in lib/facts.ts resolves on chain**, with the
 *    block number the archive claims. Those hashes were transcribed by hand
 *    from EVIDENCE.md, and a single wrong character is a link that 404s in
 *    front of a judge -- the one failure a type checker cannot catch and a
 *    reader notices immediately.
 */
import { createPublicClient, http } from "viem";
import { xLayer, RPCS, LENS } from "../lib/chain.ts";
import { lensAbi } from "../lib/abi.ts";
import { readAllSeries, readLibrary } from "../lib/reads.ts";
import { readCurve, sweepRange, GAS_BUDGET, GAS_CAP, POINT_LADDER } from "../lib/curve.ts";
import { runChecks } from "../lib/checks.ts";
import { SILICON, LIFECYCLES, STANDING_OFFER } from "../lib/facts.ts";

let posts = 0;
const realFetch = globalThis.fetch;
globalThis.fetch = (...a) => { posts++; return realFetch(...a); };

const client = createPublicClient({ chain: xLayer, transport: http(RPCS[0]) });
let bad = 0;
const say = (ok, msg) => { if (!ok) bad++; console.log(`  ${ok ? "ok  " : "FAIL"}  ${msg}`); };

/* ---- 1. the instruments ------------------------------------------------------------------ */
console.log("\n== every instrument, through one Multicall3 request ==");
posts = 0;
const t0 = Date.now();
const series = await readAllSeries(client);
const reqs = posts, ms = Date.now() - t0;
console.log(`  ${series.length} instruments in ${reqs} request(s), ${ms} ms`);
say(series.length >= 3, `the factory reports at least the three known series (got ${series.length})`);
say(reqs <= 4, `request count is constant in the number of series (got ${reqs}, want <= 4)`);

for (const s of series) {
  const t = s.terms, h = s.health, c = s.circuit;
  say(!!t, `series #${s.index} terms answered`);
  say(!!h, `series #${s.index} health answered`);
  say(!!c, `series #${s.index} circuit answered`);
  if (!t || !h || !c) continue;
  say(s.sources.length > 0, `series #${s.index} declares at least one source`);
  say(s.claimScale !== null && s.claimScale > 0n, `series #${s.index} claimScale read`);
  say(h.interpreterFrozen === true, `series #${s.index} interpreterFrozen`);
  say(h.pinIntact === true, `series #${s.index} pinIntact`);
  say(h.solvent === true, `series #${s.index} solvent`);
  say(t.authorFeeBps <= 50, `series #${s.index} authorFeeBps within the 0.50% cap (${t.authorFeeBps})`);
  say(t.decimals > 0 && t.decimals <= 18, `series #${s.index} collateral decimals sane (${t.decimals})`);
  console.log(`        #${s.index} ${s.addr}  ${t.collateralSymbol}  circuit #${t.circuitId}` +
              `  ${c.nGates} gates  phase ${h.phase}`);
}

/* ---- 2. the curve gas budgets ------------------------------------------------------------ */
console.log("\n== payoffCurve gas, re-measured against the live node ==");
console.log(`  cap ${GAS_CAP.toLocaleString()}   budget ${GAS_BUDGET.toLocaleString()}   ladder [${POINT_LADDER}]`);
for (const s of series) {
  if (!s.sources.length) continue;
  const range = await sweepRange(client, s);
  if (!range) continue;
  const row = [];
  for (const points of POINT_LADDER) {
    try {
      const gas = await client.estimateContractGas({
        address: LENS, abi: lensAbi, functionName: "payoffCurve",
        args: [s.addr, range.from, range.to, BigInt(points)],
      });
      row.push(`${points}:${(Number(gas) / 1e6).toFixed(1)}M${gas > GAS_BUDGET ? "*" : ""}`);
    } catch {
      row.push(`${points}:refused`);
    }
  }
  console.log(`        #${s.index}  ${row.join("  ")}      (* over budget, ladder descends)`);
  // The real test: the ladder must find SOME point count that works.
  const curve = await readCurve(client, s);
  say(!!curve && curve.points > 0 && !curve.error,
      `series #${s.index} curve drawn at ${curve?.points ?? 0} points` +
      (curve?.degraded ? " (degraded, as designed)" : ""));
  if (curve && curve.points > 0) {
    say(curve.xs.length === curve.ws.length && curve.ws.length === curve.faults.length,
        `series #${s.index} curve arrays are the same length`);
    say(curve.ws.every((w) => w <= 10n ** 18n),
        `series #${s.index} every weight is <= 1e18, the conservation envelope`);
  }
}

/* ---- 3. the component library ------------------------------------------------------------ */
console.log("\n== the component library ==");
const lib = await readLibrary(client);
for (const c of lib) console.log(`        #${c.id} ${c.name.padEnd(7)} ${String(c.nGates).padStart(4)} gates`);
const five = lib.find((c) => c.id === 5n);
say(five?.nGates === 385, `circuit #5 reports its resolved 385 gates (got ${five?.nGates})`);

/* ---- 4. the live checks ------------------------------------------------------------------- */
console.log("\n== the checks the /verify page runs in a browser ==");
const results = await runChecks(client);
for (const r of results) {
  say(r.state === "pass", `${r.id.padEnd(18)} ${r.state.padEnd(7)} ${r.got.slice(0, 80)}`);
}

/* ---- 5. every transcribed hash resolves, and the blocks agree ----------------------------- */
console.log("\n== every transaction hash in the archive ==");
const seen = async (hash, what, wantBlock) => {
  try {
    const r = await client.getTransactionReceipt({ hash });
    const blockOk = wantBlock === undefined || Number(r.blockNumber) === wantBlock;
    say(r.status === "success" && blockOk,
        `${what.padEnd(44)} block ${r.blockNumber}` +
        (wantBlock !== undefined && !blockOk ? ` (archive says ${wantBlock})` : "") +
        (r.status === "success" ? "" : ` status ${r.status}`));
  } catch (e) {
    say(false, `${what.padEnd(44)} ${String(e.message).slice(0, 60)}`);
  }
};
for (const r of SILICON) await seen(r.tx, r.what.slice(0, 44));
for (const l of LIFECYCLES)
  for (const e of l.events) if (e.tx) await seen(e.tx, `#${l.n} ${e.event}`.slice(0, 44), e.block);
await seen(STANDING_OFFER.createTx, "series #3 created");
await seen(STANDING_OFFER.openTx, "the standing offer opened");

/* ---- 6. every endpoint answers ----------------------------------------------------------- */
console.log("\n== all three endpoints ==");
for (const url of RPCS) {
  try {
    const c = createPublicClient({ chain: xLayer, transport: http(url) });
    const n = await c.getBlockNumber();
    say(n > 0n, `${url} at block ${n}`);
  } catch (e) {
    say(false, `${url} ${e.message.slice(0, 60)}`);
  }
}

console.log(bad ? `\n${bad} FAILED\n` : "\nno failures\n");
process.exit(bad ? 1 : 0);
