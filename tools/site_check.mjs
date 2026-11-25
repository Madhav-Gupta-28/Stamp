// Drive site/index.html's own JavaScript against live X Layer, in Node, with a DOM stub.
//
// Checking that a page parses is not checking that it works: the four bugs this file exists
// to catch -- the 10-call batch cap, batch replies with no `id`, ABI sign-extension turning
// expo = -2 into an enormous number, and `a < b` unescaped into innerHTML -- were all invisible
// to a syntax check and all visible here. Run by ./verify.sh.
//
//   node tools/site_check.mjs
import fs from "node:fs";
import vm from "node:vm";

const els = new Map();
function el(id) {
  if (!els.has(id)) {
    els.set(id, {
      id, _t: "", _h: "", hidden: false, value: "", className: "", style: {},
      max: "", min: "", step: "", disabled: false,
      get textContent() { return this._t; },
      set textContent(v) { this._t = String(v); },
      get innerHTML() { return this._h; },
      set innerHTML(v) { this._h = String(v); },
      setAttribute() {}, addEventListener(ev, fn) { (this._ls || (this._ls = {}))[ev] = fn; },
      querySelectorAll() { return []; },
      querySelector() { return el(id + "q"); }
    });
  }
  return els.get(id);
}
const document = {
  getElementById: el,
  querySelector: (s) => el("s:" + s),
  querySelectorAll: () => []
};
const sandbox = {
  document, window: {}, fetch, console, setTimeout, clearTimeout,
  TextDecoder, location: { reload() {} }
};
sandbox.globalThis = sandbox;
const ctx = vm.createContext(sandbox);

// Extract the page's own <script> so this tests the file that ships, never a copy of it.
const page = fs.readFileSync(new URL("../site/index.html", import.meta.url), "utf8");
const m = page.match(/\n<script>\n([\s\S]*?)\n<\/script>/);
if (!m) throw new Error("no <script> block in site/index.html");
let src = m[1];
const bootAt = src.indexOf("(async function main()");
if (bootAt < 0) throw new Error("could not find the boot IIFE");
src = src.slice(0, bootAt);
vm.runInContext(src, ctx);

const g = (n) => vm.runInContext(n, ctx);
let fails = 0;
function chk(name, cond) {
  if (!cond) { fails++; console.log("  FAIL  " + name); }
  else console.log("  ok    " + name);
}

const FACTORY = g("FACTORY"), SEL = g("SEL"), U = g("U"), A = g("A");
const callMany = g("callMany"), callReq = g("callReq");

const cntHex = (await callMany([callReq(FACTORY, SEL.seriesCount)]))[0];
const cnt = Number(U(cntHex, 0));
console.log("series on the factory:", cnt);
chk("the factory reports at least 3 series", cnt >= 3);

const addrs = (await callMany(
  Array.from({ length: cnt }, (_, i) =>
    callReq(FACTORY, SEL.seriesAt + i.toString(16).padStart(64, "0")))
)).map((h) => h && A(h, 0));

const readSeries = g("readSeries");
const list = [];
for (let i = 0; i < addrs.length; i++) {
  const s = await readSeries(addrs[i]);
  list.push({ s });
  console.log("  #" + (i + 1) + " " + addrs[i] +
    " phase=" + s.health.phase + " circuit=" + s.circuitId +
    " expo=" + s.sources[0].expo + " cap=" + s.sources[0].cap +
    " sym=" + s.symbol + " dec=" + s.decimals);
}
// hand the discovered series to the page's own `loaded`
vm.runInContext("loaded.length = 0;", ctx);
sandbox.__list = list;
vm.runInContext("for (const x of __list) loaded.push(x);", ctx);

chk("series #3 is Open (phase 0)", list[2].s.health.phase === 0);
chk("series #1 and #2 are Settled",
  list[0].s.health.phase === 1 && list[1].s.health.phase === 1);

const simPick = g("simPick"), simRun = g("simRun");
simPick(2);
await new Promise((r) => setTimeout(r, 400));

async function at(price) {
  el("simPrice").value = price;
  await simRun();
  return {
    w: el("simW").textContent, f: el("simF").textContent,
    u: el("simU").textContent, fault: el("simFault").textContent,
    log: el("simLog").innerHTML
  };
}

console.log("\n== simulator against the live chain ==");
for (const p of ["40000", "50000", "60000", "80000", "61234.56"]) {
  const r = await at(p);
  console.log("  $" + p.padEnd(10) + " w=" + r.w.padEnd(11) +
    " floor=" + r.f.padEnd(8) + " upside=" + r.u.padEnd(8) + " fault=" + r.fault);
}

chk("at $60,000 floor is 83.33% (= 50000/60000)", (await at("60000")).f === "83.33%");
chk("at $40,000 floor is 100% (below the strike)", (await at("40000")).f === "100.00%");
chk("at $50,000 floor is 100% (at the strike)", (await at("50000")).f === "100.00%");
chk("at $80,000 floor is 62.50%", (await at("80000")).f === "62.50%");
chk("no fault at $60,000", (await at("60000")).fault === "none");

console.log("\n== hostile / edge input ==");
chk("letters are refused", /not a price/.test((await at("abc")).log));
chk("zero is refused, with the reason", /Zero is not/.test((await at("0")).log));
chk("above the cap clamps and says so",
  /clamped to the declared cap/.test((await at("999999999")).log));
chk("a lone dot is refused", /not a price/.test((await at(".")).log));
chk("a negative is refused", /not a price/.test((await at("-1")).log));

console.log("\n== the worked split is the vault's own arithmetic ==");
const l = (await at("60000")).log;
chk("log shows the 100-unit split", /100 sCOLL would split into/.test(l));
chk("log shows the dust and why", /unit(s)? in the vault/.test(l));
console.log("   " + l.replace(/<[^>]+>/g, "").replace(/\s+/g, " ").slice(0, 300));

console.log("\n== offer desk (read path) ==");
await g("deskInit")();
const WAL = g("WAL");
console.log("  legs on offer:", el("balE").textContent);
console.log("  cost for 1:   ", el("takeCost").textContent);
chk("the desk found the open series", !!WAL.s && WAL.s.health.phase === 0);
// These used to be pinned to series #3 -- "995 legs", "1 sQUOTE", "claimScale === 1000000n".
// The desk shows the NEWEST open series, so every one of them broke the day series #4 was
// created: a real tokenised equity on 18-decimal collateral, whose whole depth is 0.013175
// of a leg. Pinning the expected answer to one instrument made this suite a test of which
// series happened to be newest. Each check below is now the INVARIANT it was reaching for.
const legsTxt = el("balE").textContent;
chk("legs on offer is a real non-zero number, whole or fractional",
  /^[\d,]*\.?\d+$/.test(legsTxt) && Number(legsTxt.replace(/,/g, "")) > 0);
chk("the cost quoted is the ask applied to the size asked for",
  WAL.offer.cost === WAL.offer.ask * WAL.quotedFor / WAL.s.claimScale);
chk("the quote asset was read from the chain",
  WAL.s.quote.toLowerCase() === "0x2a3074db80dc6e6b68ff88ef0e56833bcea52121");
chk("the offer is takeable", WAL.offer.takeable === true);
chk("claimScale was read, not assumed, and is a power of ten",
  WAL.s.claimScale > 0n && /^10*$/.test(WAL.s.claimScale.toString()));
chk("the desk opens on a size that can actually be bought",
  WAL.quotedFor <= WAL.offer.escrowed);

// ---------------------------------------------------------------------------------------
// The take path, driven for real against the live chain with a wallet that records instead
// of signing. Every check below is a bug that was actually in this file and is not any more.
// ---------------------------------------------------------------------------------------
console.log("\n== the take path, with a recording wallet ==");
const FAKE = "0x1111111111111111111111111111111111111111";
const sent = [];
sandbox.__eth = {
  request: async ({ method, params }) => {
    if (method === "eth_chainId") return "0xc4";
    if (method === "eth_requestAccounts") return [FAKE];
    if (method === "eth_sendTransaction") { sent.push(params[0]); return "0x" + "ab".repeat(32); }
    return null;
  },
  on() {}
};
sandbox.window.ethereum = sandbox.__eth;
vm.runInContext("waitFor = async () => ({ status: '0x1' });", ctx);   // the fake hash has no receipt
g("wireDesk")();
await el("wConnect")._ls.click();

// A successful connect must leave the button saying so. `guard` used to restore the label it
// captured on entry, which turned "Connected" back into an invitation to connect again.
chk("the connect button stops inviting a connection", el("wConnect").textContent === "Connected");
chk("the account is shown", /on X Layer$/.test(el("wWho").textContent));

// A leg count is a quantity somebody typed, not a numeric literal. `BigInt()` accepted "0x2"
// as two and threw its own internal text onto the page for "1.5".
//
// "1.5" has moved OUT of this list. It was rejected because `BigInt("1.5")` throws, and the
// cure at the time -- whole digits only -- refused a quantity the contract has always taken:
// `take` is denominated in collateral units, so one and a half legs is 1,500,000 of them on
// series #3. Rejecting it was a parser limitation dressed up as a rule. It is a good case now,
// checked below. "1e3" stays hostile: exponent notation is how a typo becomes a thousand.
const press = () => el("wTake")._ls.click();
for (const bad of ["1e3", "abc", "0x2", "0b11", "-1", "", "0", "."]) {
  el("takeAmt").value = bad;
  sent.length = 0;
  await press();
  chk(`a leg count of ${JSON.stringify(bad)} signs nothing`, sent.length === 0);
  chk(`  ...and says why in this page's own words, not BigInt's`,
    !/BigInt/.test(el("wLog").innerHTML));
}

// The calldata for a real take, checked field by field.
//
// The size is chosen against what is actually resting rather than hardcoded to 3. Three legs
// is more than series #4 holds in total, so a fixed 3 tested the "offer only has N legs left"
// refusal while claiming to test the take path.
const legsToUnits = g("legsToUnits");
const SIZE = WAL.offer.escrowed >= 3n * WAL.s.claimScale
  ? "1.5"                                   // fractional, and well inside a deep offer
  : g("legsOf")(WAL.offer.escrowed, WAL.s.claimScale);
const WANT = legsToUnits(SIZE, WAL.s.claimScale);
el("takeAmt").value = SIZE;
// Setting .value does not fire `input`, so the desk has not re-quoted and Take is still
// disabled from the last hostile string -- and a click on a disabled button is a silent
// no-op, which reads here as "the take path is broken". A real typist fires the handler;
// this is that handler.
await g("deskRead")();
sent.length = 0;
await press();
chk(`a size of ${SIZE} legs builds exactly one transaction`, sent.length === 1);
if (sent.length === 1) {
  const d = sent[0].data.replace(/^0x/, "");
  chk("it goes to the series, not the lens",
    sent[0].to.toLowerCase() === WAL.s.addr.toLowerCase());
  chk("the selector is take()", "0x" + d.slice(0, 8) === SEL.take);
  chk("the maker is the one resting the offer",
    "0x" + d.slice(32, 72) === g("MAKER").toLowerCase());
  chk("the amount is the typed size against claimScale, fraction and all",
    BigInt("0x" + d.slice(72, 136)) === WANT);
  chk("maxCost is the quote for that size, not a blank cheque",
    BigInt("0x" + d.slice(136, 200)) === WAL.offer.cost &&
    BigInt("0x" + d.slice(136, 200)) !== (1n << 256n) - 1n);
  chk("the calldata is exactly 4 + 32*3 bytes", d.length / 2 === 100);
}

// If the quote cannot be refreshed, the page must not sign. It used to spend a `maxCost` from
// an older, smaller quote, which reverts on chain and costs the viewer gas for nothing.
el("takeAmt").value = "1";
await g("deskRead")();
el("takeAmt").value = "500";
const realFetch = sandbox.fetch;
sandbox.fetch = async () => { throw new Error("network down"); };
sent.length = 0;
await press();
sandbox.fetch = realFetch;
chk("a quote that cannot be refreshed signs nothing", sent.length === 0);
chk("  ...and says so rather than failing silently",
  /could not be re-read/.test(el("wLog").innerHTML));

// Money must not be formatted by the viewer's locale: de-DE groups with "." and would render
// 1,234,567.89 as "1.234.567.890000", where grouping and decimal point are the same character.
console.log("\n== number formatting is the same everywhere ==");
const fromUnits = g("fromUnits");
chk("grouping uses a comma regardless of locale",
  fromUnits(1234567890123n, 6) === "1,234,567.890123");
chk("no locale separator leaks in", !/\u00a0|\u202f/.test(fromUnits(1234567890123n, 6)));
chk("num() groups with a comma too", g("num")(1234567n) === "1,234,567");

console.log(fails ? "\n" + fails + " FAILED" : "\nall live checks passed");
process.exit(fails ? 1 : 0);
