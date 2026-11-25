/*
  Prove a taped-out netlist on every input it can ever receive, in the reader's browser.

  This runs in a Worker against the bytes read from the chain -- not a copy, not a model of
  the circuit, the netlist the processor will actually execute when the vault settles.

  ── Why this is fast enough to watch ────────────────────────────────────────────────────

  A 24-bit circuit has 16,777,216 inputs and 112 gates, which is 1.9 billion gate
  evaluations. One input at a time, that is a frozen tab.

  So it is BIT-SLICED. A signal is not a bit, it is a 32-bit word holding that signal's
  value for 32 different inputs at once, and a NAND over 32 inputs is a single `~(a & b)`.
  That turns 1.9 billion gate evaluations into 59 million machine words, which is about a
  second.

  The input words come out almost free, which is what makes the trick work here:

    bit i < 5    the pattern repeats every 32 inputs, so the word is the SAME in every
                 chunk and is computed once: 0xAAAAAAAA, 0xCCCCCCCC, 0xF0F0F0F0, ...
    bit i >= 5   within a 32-aligned chunk the bit cannot change, so the word is all ones
                 or all zeros depending on one test

  The expected answers are bit-sliced the same way. For `min(x, K)` a chunk of 32
  consecutive x is entirely below K, entirely at or above it, or -- for exactly one chunk
  in the whole sweep -- straddling, which is the only case that is done one lane at a time.

  TAP-02 numbering, which this relies on:
    signal 0        constant 0
    signal 1        constant 1
    signals 2..     the inputs, in order
    then            each element's output, in record order
    the outputs     are the LAST nOut signals, in index order
*/

/** @param {Uint8Array} bytes @returns {{a: Int32Array, b: Int32Array}} */
function parseNands(bytes) {
  const a = [];
  const b = [];
  let p = 0;
  while (p < bytes.length) {
    const kind = bytes[p];
    if (kind !== 0x00) {
      // 0x02 is a REF: a reference to a component on another processor. Resolving one
      // means fetching that circuit too, so this prover handles the flat case and says
      // so rather than silently proving something smaller than what it was handed.
      throw new Error("this netlist contains a REF record, which this prover does not resolve");
    }
    a.push((bytes[p + 1] << 16) | (bytes[p + 2] << 8) | bytes[p + 3]);
    b.push((bytes[p + 4] << 16) | (bytes[p + 5] << 8) | bytes[p + 6]);
    p += 7;
  }
  return { a: Int32Array.from(a), b: Int32Array.from(b) };
}

/** The repeating input words for bits 0..4, computed once. */
const LOW = new Int32Array(5);
for (let i = 0; i < 5; i++) {
  let w = 0;
  for (let j = 0; j < 32; j++) if ((j >> i) & 1) w |= 1 << j;
  LOW[i] = w;
}

self.onmessage = (e) => {
  const { netlist, nIn, nOut, strike } = e.data;
  let gates;
  try {
    gates = parseNands(new Uint8Array(netlist));
  } catch (err) {
    self.postMessage({ done: true, error: String(err.message || err) });
    return;
  }

  const nGates = gates.a.length;
  const total = 2 + nIn + nGates;
  const firstOut = total - nOut;
  const sig = new Int32Array(total);
  sig[0] = 0;
  sig[1] = -1; // all ones

  const CHUNKS = 2 ** nIn / 32;
  const t0 = performance.now();
  let checked = 0;
  let mismatch = null;

  for (let c = 0; c < CHUNKS; c++) {
    const base = c * 32;

    // ── drive the inputs ────────────────────────────────────────────────────
    for (let i = 0; i < nIn; i++) {
      sig[2 + i] = i < 5 ? LOW[i] : ((base >>> i) & 1) !== 0 ? -1 : 0;
    }

    // ── run every gate, 32 inputs at a time ─────────────────────────────────
    for (let g = 0; g < nGates; g++) {
      sig[2 + nIn + g] = ~(sig[gates.a[g]] & sig[gates.b[g]]);
    }

    // ── what the answer should have been ────────────────────────────────────
    // min(x, K) for 32 consecutive x: below, at-or-above, or (once) straddling.
    const last = base + 31;
    for (let i = 0; i < nOut; i++) {
      let want;
      if (last < strike) {
        want = i < 5 ? LOW[i] : ((base >>> i) & 1) !== 0 ? -1 : 0; // min is x
      } else if (base >= strike) {
        want = ((strike >>> i) & 1) !== 0 ? -1 : 0; // min is K
      } else {
        want = 0;
        for (let j = 0; j < 32; j++) {
          const m = base + j < strike ? base + j : strike;
          if ((m >>> i) & 1) want |= 1 << j;
        }
      }
      const got = sig[firstOut + i];
      if (got !== want && mismatch === null) {
        // Name the exact input, not just the chunk. A proof that says "something in
        // here is wrong" is a bug report nobody can act on.
        const diff = got ^ want;
        const lane = 31 - Math.clz32(diff & -diff);
        mismatch = { x: base + lane, bit: i };
      }
    }

    checked += 32;
    // Roughly 60 reports over the whole sweep: often enough to animate, rare enough
    // that postMessage is not what the run is actually measuring.
    if ((c & 0x1fff) === 0 || c === CHUNKS - 1) {
      self.postMessage({ checked, total: 2 ** nIn, ms: performance.now() - t0, mismatch });
    }
    if (mismatch) break;
  }

  self.postMessage({
    done: true,
    checked,
    total: 2 ** nIn,
    ms: performance.now() - t0,
    gates: nGates,
    mismatch,
  });
};
