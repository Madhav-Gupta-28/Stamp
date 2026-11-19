#!/usr/bin/env python3
"""Compile a collar payoff to a TapeOut netlist, and prove it correct on every input.

The payoff is `num = min(x, K)`: the circuit half of ARCHITECTURE.md section 6.3. The vault
supplies `x` -- the observation, LSB-first -- and divides by it, so this circuit only has to
compute the numerator. `K` is a compile-time constant, which is correct: the strike is a term of
the instrument, and terms are immutable.

    build    --strike N --bits B     write the netlist and print its shape
    verify   --strike N --bits B     check it on EVERY input, not a sample
    wellform --strike N --bits B     ask X Layer itself whether it would accept it
    selfcheck                        run the whole thing over a range of strikes and widths

Verification is exhaustive rather than sampled, and that is the point: a payoff is a function of
`B` bits, so for B = 24 there are 16,777,216 inputs and all of them can be checked. That is the
step that replaces an audit, and it is only possible because the artifact is this small.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
import urllib.request

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "tap02"))
import reference as ref  # noqa: E402  TAP-02's own implementation, unmodified

RPC = os.environ.get("XLAYER_RPC", "https://rpc.xlayer.tech")

# A processor on X Layer, used only to simulate `tapeout` and to read the fee. Nothing is sent.
PROCESSOR = "0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF"
TAPEOUT_SELECTOR = "0x7bd3ac1d"  # tapeout(bytes,uint32,uint32); checked by tools/selectors.sh
# OpenZeppelin's ERC-1155 balance error. Seeing this from a simulated `tapeout` means every
# TAP-02 section 3 check passed and execution reached the gate burn, which an address holding no
# transistors cannot complete. It is the chain's way of saying the netlist is well-formed.
ERC1155_INSUFFICIENT_BALANCE = "0x03dee4c5"

CONST0, CONST1 = 0, 1


# --------------------------------------------------------------------------- building


class Builder:
    """Emits NAND records, and nothing else.

    TAP-02 numbers signals 0 = constant 0, 1 = constant 1, then the inputs, then each element's
    output in record order. So a signal index is just the position of the gate that produced it,
    and `nand` returning `next` is the whole bookkeeping.
    """

    def __init__(self, n_in: int):
        self.n_in = n_in
        self.gates: list[tuple[int, int]] = []
        self.next = 2 + n_in

    def nand(self, a: int, b: int) -> int:
        # TAP-02 section 3 rule 4: a NAND may only reference signals that already exist.
        assert a < self.next and b < self.next, f"forward reference: {a},{b} >= {self.next}"
        self.gates.append((a, b))
        self.next += 1
        return self.next - 1

    def not_(self, a: int) -> int:
        return self.nand(a, a)

    def and_(self, a: int, b: int) -> int:
        return self.not_(self.nand(a, b))

    def input_bit(self, i: int) -> int:
        return 2 + i

    def encode(self) -> bytes:
        out = bytearray()
        for a, b in self.gates:
            out += b"\x00" + a.to_bytes(3, "big") + b.to_bytes(3, "big")
        return bytes(out)


def build_collar(strike: int, bits: int, mutate: str = "") -> tuple[bytes, int, int]:
    """`min(x, K)` over `bits` bits. Returns (netlist, nIn, nOut).

    `mutate` deliberately breaks the compiler, and exists so the verifier can be shown to catch
    the mistakes that were actually made rather than only the ones that were imagined:

      msb_first   ripple the comparator downwards, which needs a second "still equal" bit.
                  This was the real bug. It passes 512 random inputs and fails at x = 1.
    """
    if not 1 <= bits <= 64:
        raise ValueError("bits out of range")
    if not 0 <= strike < (1 << bits):
        raise ValueError(f"strike {strike} does not fit in {bits} bits")

    b = Builder(bits)
    x = [b.input_bit(i) for i in range(bits)]
    nx = [b.not_(x[i]) for i in range(bits)]

    # lt := (x < K), as a ripple from the LEAST significant bit upwards:
    #
    #     lt_i = (x_i < K_i) or ((x_i == K_i) and lt_(i-1))
    #
    # Going upwards is what makes one state bit sufficient: a more significant bit is processed
    # later, so it overrides whatever the lower bits decided, which is exactly how magnitude
    # comparison works. Going downwards -- which this did at first -- needs a second "still
    # equal" bit, and without it every x below the lowest set bit of K compared as not-less.
    # Sampling 512 random inputs never caught it; the exhaustive check found x = 1 immediately.
    #
    #   K_i = 1 -> lt' = (not x_i) or lt      ... x_i = 0 settles it, x_i = 1 defers to lt
    #   K_i = 0 -> lt' = (not x_i) and lt     ... x_i = 1 settles the other way
    lt = CONST0
    for i in (range(bits - 1, -1, -1) if mutate == "msb_first" else range(bits)):
        if (strike >> i) & 1:
            # or(a, b) == nand(not a, not b); here a = not x_i, so not a = x_i
            lt = b.nand(x[i], b.not_(lt))
        else:
            lt = b.and_(nx[i], lt)

    # Per output bit, one signal that the final gate will complete:
    #   K_i = 1 -> out_i = x_i or (not lt) == nand(not x_i, lt)      one gate, no precursor
    #   K_i = 0 -> out_i = x_i and lt       == not(nand(x_i, lt))    precursor nand(x_i, lt)
    pre = []
    for i in range(bits):
        if (strike >> i) & 1:
            pre.append(None)
        else:
            pre.append(b.nand(x[i], lt))

    # TAP-02 section 4: the outputs are the LAST nOut signals, in index order. So every other
    # gate has to be emitted before this block, and the block has to be exactly nOut long.
    first_out = b.next
    for i in range(bits):
        if (strike >> i) & 1:
            b.nand(nx[i], lt)
        else:
            b.nand(pre[i], pre[i])
    assert b.next - first_out == bits, "the output block must be exactly nOut gates"

    return b.encode(), bits, bits


# --------------------------------------------------------------------------- evaluating



def _input_vector(i: int, bits: int) -> int:
    """Bit `j` of the result is `(j >> i) & 1`, for every `j` below `2**bits`.

    Built by doubling rather than by concatenating one period at a time. The naive loop is
    quadratic in the number of periods -- each `(v << period) | block` copies the whole
    accumulator -- and at 24 bits that is 8.4 million copies of a growing 2 MB integer, which
    does not finish. Doubling is `log2(n / period)` operations.
    """
    n = 1 << bits
    v = ((1 << (1 << i)) - 1) << (1 << i)  # one period: low half zeros, high half ones
    w = 1 << (i + 1)
    while w < n:
        v |= v << w
        w <<= 1
    return v & ((1 << n) - 1)


def bitslice_eval(netlist: bytes, bits: int) -> list[int]:
    """Evaluate the netlist for EVERY input at once, and return one big integer per output bit.

    Each signal is held as a 2**bits-wide integer whose bit `j` is that signal's value when the
    input is `j`. A NAND over all inputs is then a single `~(a & b)` on two large integers, so
    the whole exhaustive run is one pass over the gates rather than 2**bits passes.

    For 24 bits that is ~170 operations on 2 MB integers instead of 16,777,216 evaluations of a
    170-element interpreter loop -- seconds instead of days. `verify` cross-checks this against
    TAP-02's own reference implementation on random inputs, because a fast evaluator that is
    wrong in the same way as the compiler would prove nothing.
    """
    n = 1 << bits
    mask = (1 << n) - 1

    sig = [0, mask]  # constant 0, constant 1
    for i in range(bits):
        sig.append(_input_vector(i, bits))

    p = 0
    while p < len(netlist):
        assert netlist[p] == 0x00, "this compiler emits NAND only"
        a = int.from_bytes(netlist[p + 1 : p + 4], "big")
        bb = int.from_bytes(netlist[p + 4 : p + 7], "big")
        sig.append(~(sig[a] & sig[bb]) & mask)
        p += 7

    return sig[-bits:]


def expected_bitslices(strike: int, bits: int) -> list[int]:
    """The model, as bit-vectors: `min(j, K)` for every `j`, one integer per output bit."""
    n = 1 << bits
    mask = (1 << n) - 1
    below = (1 << min(strike, n)) - 1  # bit j set iff j < K
    at_or_above = mask & ~below

    out = []
    for i in range(bits):
        xi = _input_vector(i, bits)
        k_i = (strike >> i) & 1
        out.append((xi & below) | (at_or_above if k_i else 0))
    return out


# --------------------------------------------------------------------------- commands


def _shape(netlist: bytes, n_in: int, n_out: int) -> dict:
    circuit = ref.load(netlist, n_in, n_out)  # TAP-02 section 3 well-formedness
    return {
        "bytes": len(netlist),
        "records": len(circuit.elements),
        "gates": circuit.n_gates,
        "nIn": n_in,
        "nOut": n_out,
        "nState": circuit.n_state,
        "signals": circuit.n_signals,
    }


def cmd_build(args):
    netlist, n_in, n_out = build_collar(args.strike, args.bits)
    s = _shape(netlist, n_in, n_out)
    print(f"collar  min(x, {args.strike})  over {args.bits} bits")
    for k, v in s.items():
        print(f"  {k:<10} {v}")
    gas = 47_023 + 2_303 * s["gates"]
    print(f"  {'eval gas':<10} ~{gas:,}  ({gas / 210_000_000 * 100:.2f}% of an X Layer block)")
    print(f"  {'transistors':<10} {s['gates']}  = {s['gates'] * 0.00001:.5f} OKB to mint")
    print(f"  {'tape-out':<10} 0.0013 OKB")
    if args.out:
        with open(args.out, "wb") as f:
            f.write(netlist)
        print(f"\nwritten to {args.out}")
    return 0


def cmd_verify(args):
    netlist, n_in, n_out = build_collar(args.strike, args.bits)
    s = _shape(netlist, n_in, n_out)
    n = 1 << args.bits
    print(f"collar  min(x, {args.strike})  over {args.bits} bits "
          f"({s['gates']} gates, {s['bytes']} bytes)")

    # 1. the fast evaluator must agree with TAP-02's own, or it proves nothing
    print(f"\n1. bit-sliced evaluator vs TAP-02 reference.py, on {args.sample} random inputs")
    import random

    rng = random.Random(args.seed)
    circuit = ref.load(netlist, n_in, n_out)
    slices = bitslice_eval(netlist, args.bits)
    bad = 0
    for _ in range(args.sample):
        j = rng.randrange(n)
        _, outs = ref.beat(circuit, [], [(j >> i) & 1 for i in range(args.bits)])
        for i in range(args.bits):
            if outs[i] != ((slices[i] >> j) & 1):
                bad += 1
    print(f"   {args.sample - 0 if not bad else 0}/{args.sample} agree" if bad == 0
          else f"   MISMATCH on {bad} bits")
    if bad:
        return 1
    print(f"   [ok] {args.sample}/{args.sample}")

    # 2. the exhaustive check
    print(f"\n2. every input: {n:,} of them")
    t0 = time.time()
    want = expected_bitslices(args.strike, args.bits)
    mismatched = [i for i in range(args.bits) if slices[i] != want[i]]
    dt = time.time() - t0
    if mismatched:
        # locate one concrete counterexample so the failure is reportable
        i = mismatched[0]
        diff = slices[i] ^ want[i]
        j = (diff & -diff).bit_length() - 1
        got = sum(((slices[k] >> j) & 1) << k for k in range(args.bits))
        exp = min(j, args.strike)
        print(f"   MISMATCH at x={j}: circuit says {got}, min(x,K) is {exp}")
        return 1
    print(f"   [ok] {n:,}/{n:,} inputs, all {args.bits} output bits, in {dt:.1f}s")

    # 3. the boundaries, named explicitly, because they are where a comparator goes wrong
    print("\n3. the boundaries")
    for j in sorted({0, 1, args.strike - 1, args.strike, args.strike + 1, n - 1} & set(range(n))):
        got = sum(((slices[i] >> j) & 1) << i for i in range(args.bits))
        flag = "ok" if got == min(j, args.strike) else "FAIL"
        print(f"   x={j:<12} min(x,K)={min(j, args.strike):<12} circuit={got:<12} [{flag}]")
        if got != min(j, args.strike):
            return 1

    print("\n4. the committed fixture")
    drift = _fixture_matches(netlist, args.strike, args.bits, _fixture_path(args))
    if drift:
        print(f"   [FAIL] {drift}; re-run `fixture` and review the diff")
        return 1
    print("   [ok] the compiler still produces the committed bytes")

    print("\n[ok] the netlist computes min(x, K) on every input it can be given")
    return 0


def _rpc(method: str, params: list):
    body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode()
    req = urllib.request.Request(RPC, data=body, headers={"content-type": "application/json"})
    return json.load(urllib.request.urlopen(req, timeout=60))


def cmd_wellform(args):
    """Ask the deployed TapeOut contract whether it would accept this netlist.

    TAP-02 section 6: a simulated `tapeout` reaches the well-formedness checks only when it
    carries the fee from an address whose balance covers it, which an `eth_call` state override
    can arrange. It then reverts with a section 3 reason for an ill-formed netlist, and at the
    transistor burn for a well-formed one when the caller holds no tokens. So "reverts with an
    ERC-1155 balance error" is the chain saying yes.
    """
    netlist, n_in, n_out = build_collar(args.strike, args.bits)
    caller = "0x000000000000000000000000000000000000dEaD"

    head = (
        (0x60).to_bytes(32, "big").hex()
        + n_in.to_bytes(32, "big").hex()
        + n_out.to_bytes(32, "big").hex()
    )
    pad = (-len(netlist)) % 32
    data = TAPEOUT_SELECTOR + head + len(netlist).to_bytes(32, "big").hex() + netlist.hex() + "00" * pad

    fee = 1_300_000_000_000_000  # TAPEOUT_FEE on X Layer; see ARCHITECTURE.md section 3.11
    out = _rpc(
        "eth_call",
        [
            {"to": PROCESSOR, "from": caller, "data": data, "value": hex(fee)},
            "latest",
            {caller: {"balance": hex(fee * 10)}},
        ],
    )
    err = out.get("error") or {}
    raw = err.get("data") or ""
    print(f"simulated tapeout of {len(netlist)} bytes against {PROCESSOR}")
    print(f"  nIn={n_in} nOut={n_out} fee={fee} wei, balance supplied by a state override")

    reason = _revert_string(raw)
    if reason is not None:
        print(f"  -> Error({reason!r})")
        print(f"\n[FAIL] the chain refused it. That is a TAP-02 section 3 reason, or the fee.")
        return 1

    if raw.startswith(ERC1155_INSUFFICIENT_BALANCE):
        print(f"  -> {ERC1155_INSUFFICIENT_BALANCE} ERC1155InsufficientBalance(...)")
        print("\n[ok] the chain accepted the netlist and reached the transistor burn, which is")
        print("     as far as a simulation by an address holding no transistors can get.")
        print("     Every section 3 check passed, on the deployed contract, not on our loader.")
        return 0

    print(f"  -> {raw[:90] or out.get('result')}")
    print("\n[??] neither a section 3 reason nor the burn. UNVERIFIED; raw result above.")
    return 2


def _revert_string(raw: str):
    """The message of a standard `Error(string)` revert, or None if it is not one."""
    if not isinstance(raw, str) or not raw.startswith("0x08c379a0"):
        return None
    b = bytes.fromhex(raw[10:])
    n = int.from_bytes(b[32:64], "big")
    return b[64 : 64 + n].decode("utf8", "replace")


_HERE = os.path.dirname(os.path.abspath(__file__))
FIXTURE = os.path.join(_HERE, "collar_vectors.json")


def _fixture_path(args) -> str:
    return os.path.join(_HERE, getattr(args, "fixture", None) or "collar_vectors.json")


def cmd_fixture(args):
    """Pin the compiler's output, so a change to it shows up as a diff rather than silently."""
    netlist, n_in, n_out = build_collar(args.strike, args.bits)
    slices = bitslice_eval(netlist, args.bits)
    n = 1 << args.bits
    probes = sorted({0, 1, 2, args.strike - 1, args.strike, args.strike + 1,
                     args.strike * 2, n - 2, n - 1} & set(range(n)))
    out = {
        "format": "stamp-collar-vectors/1",
        "note": "Generated by tools/compile_collar.py fixture. `verify` refuses to pass if the "
                "compiler no longer produces these exact bytes, so a change to the gate "
                "construction is visible in a diff instead of silent.",
        "strike": args.strike,
        "bits": args.bits,
        "shape": _shape(netlist, n_in, n_out),
        "netlist": "0x" + netlist.hex(),
        "probes": [
            {"x": j,
             "expected": min(j, args.strike),
             "circuit": sum(((slices[i] >> j) & 1) << i for i in range(args.bits))}
            for j in probes
        ],
    }
    path = _fixture_path(args)
    with open(path, "w") as f:
        json.dump(out, f, indent=2)
        f.write("\n")
    print(f"[ok] {len(netlist)} bytes, {out['shape']['gates']} gates -> {path}")
    return 0


def _fixture_matches(netlist: bytes, strike: int, bits: int, path: str = FIXTURE) -> str:
    if not os.path.exists(path):
        return "no fixture committed"
    f = json.load(open(path))
    if f["strike"] != strike or f["bits"] != bits:
        return ""
    if f["netlist"] != "0x" + netlist.hex():
        return "the compiler no longer produces the committed bytes"
    return ""


def cmd_selfcheck(args):
    """Exhaustive verification over many strikes and every width up to a bound."""
    failures = 0
    for bits in range(2, args.bits + 1):
        n = 1 << bits
        strikes = sorted({0, 1, n // 3, n // 2, n - 2, n - 1})
        for k in strikes:
            netlist, n_in, n_out = build_collar(k, bits)
            ref.load(netlist, n_in, n_out)
            got = bitslice_eval(netlist, bits)
            want = expected_bitslices(k, bits)
            ok = got == want
            if not ok:
                failures += 1
            print(f"  bits={bits:<3} K={k:<12} {n:>10,} inputs  "
                  f"{len(netlist) // 7:>4} gates  [{'ok' if ok else 'FAIL'}]")
    # The verifier has to be shown to fail on a circuit that is actually wrong, or passing it
    # means nothing. This is the real bug, reintroduced on purpose.
    print("\n  the verifier, checked against the mistake that was actually made:")
    nl, ni, no = build_collar(22_000, 16, mutate="msb_first")
    ref.load(nl, ni, no)  # still well-formed -- the bug is semantic, not structural
    caught = bitslice_eval(nl, 16) != expected_bitslices(22_000, 16)
    print(f"  msb_first comparator at bits=16  [{'caught' if caught else 'NOT CAUGHT'}]")
    if not caught:
        failures += 1

    import random as _r

    rng = _r.Random(1)
    sl = bitslice_eval(nl, 16)
    missed = sum(
        1 for _ in range(512)
        for j in [rng.randrange(1 << 16)]
        if sum(((sl[i] >> j) & 1) << i for i in range(16)) == min(j, 22_000)
    )
    print(f"  and 512 random inputs would have passed it {missed}/512 of the time")

    print(f"\n{'[ok] every strike and width verified exhaustively' if not failures else f'[FAIL] {failures}'}")
    return 1 if failures else 0


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    for name in ("build", "verify", "wellform"):
        sp = sub.add_parser(name)
        sp.add_argument("--strike", type=int, default=22_000)
        sp.add_argument("--bits", type=int, default=24)
        if name == "build":
            sp.add_argument("--out")
        if name == "verify":
            sp.add_argument("--sample", type=int, default=512)
            sp.add_argument("--seed", type=int, default=7)
            sp.add_argument("--fixture")
    fx = sub.add_parser("fixture")
    fx.add_argument("--strike", type=int, default=22_000)
    fx.add_argument("--bits", type=int, default=24)
    fx.add_argument("--fixture")
    sc = sub.add_parser("selfcheck")
    sc.add_argument("--bits", type=int, default=12)
    args = p.parse_args()
    return {"build": cmd_build, "verify": cmd_verify, "wellform": cmd_wellform,
            "fixture": cmd_fixture, "selfcheck": cmd_selfcheck}[args.cmd](args)


if __name__ == "__main__":
    sys.exit(main())
