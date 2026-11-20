#!/usr/bin/env python3
"""Compile Stamp's instrument set to TapeOut netlists, and prove each one correct on every input.

Every circuit here computes a **numerator** only. The vault supplies the observation LSB-first
and performs the single division itself against the denominator the instrument declared, which
is why none of these needs a divider (ARCHITECTURE.md sections 6.1 and 6.2).

    collar   num = min(x, K)            denominator: the observation      -> w = min(S,K)/S
    digital  num = 1 if x >= K else 0   denominator: the constant 1       -> w = 1 or 0
    minof2   num = min(a, b)            denominator: observation b        -> w = min(A,B)/B

    build    --circuit C [params]    write the netlist and print its shape
    verify   --circuit C [params]    check it on EVERY input, not a sample
    wellform --circuit C [params]    ask X Layer itself whether it would accept it
    fixture  --circuit C [params]    pin the bytes, so a compiler change shows up as a diff
    selfcheck                        run every circuit over a range of parameters and widths

Verification is exhaustive rather than sampled, and that is the point: a payoff is a function of
`nIn` bits, so for nIn = 24 there are 16,777,216 inputs and all of them can be checked. That is
the step that replaces an audit, and it is only possible because the artifact is this small.

`digital` and `minof2` exist because the two settlement paths they exercise -- a **constant**
denominator, and a **second observation source** -- were production code with no end-to-end test
behind them. A circuit was needed before either could be settled at all.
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

# Above this many input bits, enumerating every input stops being possible: the bit-sliced
# evaluator holds one 2**nIn-bit integer per signal, so 26 bits is already 8 MB per signal and
# 68 bits is not a number of bytes that exists. Wider circuits are verified by sampling through
# TAP-02's own evaluator, and exhaustively at every width `selfcheck` can reach.
MAX_EXHAUSTIVE_BITS = 26


# --------------------------------------------------------------------------- building


class Builder:
    """Emits NAND records, and nothing else.

    TAP-02 numbers signals 0 = constant 0, 1 = constant 1, then the inputs, then each element's
    output in record order. So a signal index is just the position of the gate that produced it,
    and `nand` returning `next` is the whole bookkeeping.
    """

    def __init__(self, n_in: int):
        self.n_in = n_in
        self.gates: list[tuple[int, int]] = []  # NAND records, in order
        self.refs: list[tuple[int, bytes, int, list[int], int]] = []  # REF records, in order
        self.order: list[tuple[str, int]] = []  # the emission order of both kinds
        self.next = 2 + n_in

    def nand(self, a: int, b: int) -> int:
        # TAP-02 section 3 rule 4: a NAND may only reference signals that already exist.
        assert a < self.next and b < self.next, f"forward reference: {a},{b} >= {self.next}"
        self.gates.append((a, b))
        self.order.append(("nand", len(self.gates) - 1))
        self.next += 1
        return self.next - 1

    def ref(self, cpu: bytes, cid: int, ins: list[int], n_out: int) -> int:
        """Emit a REF to circuit `cid` on processor `cpu`. Returns its FIRST output signal.

        This is the element that makes a component library possible: a REF-composed circuit
        burns **zero** transistors (ARCHITECTURE.md section 3.11, measured from four live
        receipts), because the burn counts a circuit's own NAND and LATCH records and a REF is
        neither. The referenced gates were paid for once, by whoever taped the component out.

        TAP-02 section 2: `0x02` + cpu (20 bytes) + circuit id (8) + nIns (1) + nOut (1) +
        nIns x 3-byte signal, so 31 + 3 * nIns bytes.
        """
        assert len(cpu) == 20, "a processor address is 20 bytes"
        assert 1 <= n_out <= 255 and 0 <= len(ins) <= 255, "REF arity out of range"
        for sig in ins:
            assert sig < self.next, f"forward reference: {sig} >= {self.next}"
        self.refs.append((0x02, cpu, cid, list(ins), n_out))
        self.order.append(("ref", len(self.refs) - 1))
        first = self.next
        self.next += n_out
        return first

    def not_(self, a: int) -> int:
        return self.nand(a, a)

    def and_(self, a: int, b: int) -> int:
        return self.not_(self.nand(a, b))

    def input_bit(self, i: int) -> int:
        return 2 + i

    def or_(self, a: int, b: int) -> int:
        # or(a, b) == nand(not a, not b)
        return self.nand(self.not_(a), self.not_(b))

    def xor_(self, a: int, b: int) -> int:
        t = self.nand(a, b)
        return self.nand(self.nand(a, t), self.nand(b, t))

    def xnor_(self, a: int, b: int) -> int:
        return self.not_(self.xor_(a, b))

    def encode(self) -> bytes:
        out = bytearray()
        for kind, i in self.order:
            if kind == "nand":
                a, b = self.gates[i]
                out += b"\x00" + a.to_bytes(3, "big") + b.to_bytes(3, "big")
            else:
                _, cpu, cid, ins, n_out = self.refs[i]
                out += b"\x02" + cpu + cid.to_bytes(8, "big") + bytes([len(ins), n_out])
                for sig in ins:
                    out += sig.to_bytes(3, "big")
        return bytes(out)

    @property
    def local_gates(self) -> int:
        """The NAND records this circuit owns, which is what a tape-out burns."""
        return len(self.gates)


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


def build_digital(strike: int, bits: int) -> tuple[bytes, int, int]:
    """`1 if x >= K else 0` over `bits` bits, as a single output bit. Returns (netlist, nIn, nOut).

    The digital of ARCHITECTURE.md section 6.4. Paired with `denomKind = Constant` and
    `denomConst = 1`, the vault computes `w = min(num, 1) * ONE / 1`, so the floor leg takes the
    whole position when the observation is at or above the strike and none of it when it is
    below. There is no middle, which is what makes it a binary.

    It reuses the collar's comparator and then throws away everything but the one bit, which is
    the cheapest instrument in the set: one output gate on top of the ripple.
    """
    if not 1 <= bits <= 64:
        raise ValueError("bits out of range")
    if not 0 <= strike < (1 << bits):
        raise ValueError(f"strike {strike} does not fit in {bits} bits")

    b = Builder(bits)
    x = [b.input_bit(i) for i in range(bits)]
    nx = [b.not_(x[i]) for i in range(bits)]

    # the same LSB-upwards ripple as the collar, and for the same reason (see build_collar)
    lt = CONST0
    for i in range(bits):
        if (strike >> i) & 1:
            lt = b.nand(x[i], b.not_(lt))
        else:
            lt = b.and_(nx[i], lt)

    # TAP-02 section 4: the output is the LAST signal. `x >= K` is `not (x < K)`.
    first_out = b.next
    b.not_(lt)
    assert b.next - first_out == 1, "the output block must be exactly nOut gates"
    return b.encode(), bits, 1


def build_minof2(half: int) -> tuple[bytes, int, int]:
    """`min(a, b)` over two `half`-bit observations. Returns (netlist, nIn, nOut).

    The two-source instrument of ARCHITECTURE.md section 6.4, and the circuit that makes the
    multi-source settlement path reachable. Input bits `[0, half)` are the first observation and
    `[half, 2*half)` the second, which is exactly the order `Observation.pack` writes them in:
    source 0 first, each value LSB-first.

    Paired with `denomKind = Source` and `denomSource = 1`, the vault computes
    `w = min(A, B) / B`, so the floor leg keeps whichever of the two assets did worse, measured
    in units of the second. Nothing in the circuit knows which observation is which -- the
    instrument decides that by naming its denominator.
    """
    if not 1 <= half <= 32:
        raise ValueError("half out of range")

    n_in = 2 * half
    b = Builder(n_in)
    a = [b.input_bit(i) for i in range(half)]
    c = [b.input_bit(half + i) for i in range(half)]

    # lt := (a < b), rippling from the least significant bit upwards, as in build_collar. With
    # both operands now variable, each step needs the two facts a constant strike gave for free:
    #
    #     lt' = (a_i < b_i)  or  ((a_i == b_i) and lt)
    #
    # and a more significant bit is processed later, so it overrides the lower bits' verdict.
    lt = CONST0
    for i in range(half):
        a_lt_b = b.and_(b.not_(a[i]), c[i])  # a_i = 0, b_i = 1
        eq = b.xnor_(a[i], c[i])
        lt = b.or_(a_lt_b, b.and_(eq, lt))

    # out_i = lt ? a_i : b_i, as nand(nand(lt, a_i), nand(not lt, b_i)).
    # Every precursor is emitted first so the output block is exactly nOut contiguous gates.
    nlt = b.not_(lt)
    p1 = [b.nand(lt, a[i]) for i in range(half)]
    p2 = [b.nand(nlt, c[i]) for i in range(half)]

    first_out = b.next
    for i in range(half):
        b.nand(p1[i], p2[i])
    assert b.next - first_out == half, "the output block must be exactly nOut gates"
    return b.encode(), n_in, half


def build_barrier(bits: int, points: int, barrier: int, strike: int) -> tuple[bytes, int, int]:
    """A **down-and-out collar** over a declared path. Returns (netlist, nIn, nOut).

        num = min(x_last, K)   if  min(x_1 .. x_n) >= B
              0                otherwise

    This is the "barrier knock-out" row of ARCHITECTURE.md section 6.4, and the whole point is
    that it needs **no latch and nothing monitoring the price**. A barrier is usually described
    as stateful -- "has the price ever touched B" -- and that framing is what makes it look like
    it needs a latch and therefore a monitor. It does not. Over a **declared, finite** schedule
    the question is a pure function of the readings at those instants, so the circuit is
    combinational and one settlement transaction answers it.

    The instrument supplies the path by giving each source its own `Source.offset`: `points`
    sources on one feed at, say, -18h, -12h, -6h and 0. Input bits `[i*bits, (i+1)*bits)` are
    observation `i`, LSB-first, which is the order `Observation.pack` writes them in, and the
    LAST observation is the settlement reading the denominator refers to.

    What is lost against a continuously-monitored barrier is real and worth stating: a breach
    strictly between two appointed instants is not seen. That is a property of the instrument's
    own declared schedule, it is visible in its terms, and it is priced by whoever takes the
    other side -- which is a better place for it than in a keeper's uptime.
    """
    if not 1 <= bits <= 32:
        raise ValueError("bits out of range")
    if not 2 <= points <= 8:
        raise ValueError("points out of range")
    if not 0 <= barrier < (1 << bits) or not 0 <= strike < (1 << bits):
        raise ValueError("barrier/strike do not fit in bits")

    n_in = bits * points
    b = Builder(n_in)
    xs = [[b.input_bit(p * bits + i) for i in range(bits)] for p in range(points)]

    # 1. the path minimum, as a balanced tree of two-operand minima
    def min2(u: list[int], v: list[int]) -> list[int]:
        lt = CONST0
        for i in range(bits):
            lt = b.or_(b.and_(b.not_(u[i]), v[i]), b.and_(b.xnor_(u[i], v[i]), lt))
        nlt = b.not_(lt)
        return [b.nand(b.nand(lt, u[i]), b.nand(nlt, v[i])) for i in range(bits)]

    level = xs[:]
    while len(level) > 1:
        nxt = []
        for i in range(0, len(level) - 1, 2):
            nxt.append(min2(level[i], level[i + 1]))
        if len(level) % 2:
            nxt.append(level[-1])
        level = nxt
    pmin = level[0]

    # 2. knocked out := pmin < B, against a compile-time constant, so most of it collapses
    ko = CONST0
    for i in range(bits):
        if (barrier >> i) & 1:
            ko = b.nand(pmin[i], b.not_(ko))
        else:
            ko = b.and_(b.not_(pmin[i]), ko)
    alive = b.not_(ko)

    # 3. the collar on the LAST observation: min(x_last, K)
    last = xs[-1]
    lt_k = CONST0
    for i in range(bits):
        if (strike >> i) & 1:
            lt_k = b.nand(last[i], b.not_(lt_k))
        else:
            lt_k = b.and_(b.not_(last[i]), lt_k)
    collar = []
    for i in range(bits):
        if (strike >> i) & 1:
            collar.append(b.nand(b.not_(last[i]), lt_k))
        else:
            collar.append(b.not_(b.nand(last[i], lt_k)))

    # 4. gate the payoff on survival. Every precursor is emitted first, so the output block is
    #    exactly nOut contiguous gates (TAP-02 section 4).
    pre = [b.nand(collar[i], alive) for i in range(bits)]
    first_out = b.next
    for i in range(bits):
        b.nand(pre[i], pre[i])
    assert b.next - first_out == bits, "the output block must be exactly nOut gates"
    return b.encode(), n_in, bits


def _field_map(fn, p: int, bits: int, n_in: int) -> int:
    """Bit `j` of the result is `fn(field p of j)`, for every `j` below `2**n_in`.

    Field `p` occupies input bits `[p*bits, (p+1)*bits)`, so as `j` counts up the field holds
    each value for `2**(p*bits)` consecutive `j` and the whole cycle repeats every
    `2**((p+1)*bits)`. Built as one cycle and then doubled, for the same reason `_input_vector`
    is: tiling one period at a time is quadratic and does not finish.
    """
    nb = 1 << bits
    run = 1 << (p * bits)
    cycle = 0
    for v in range(nb):
        if fn(v):
            cycle |= ((1 << run) - 1) << (v * run)

    total = 1 << n_in
    out = cycle
    w = nb * run
    while w < total:
        out |= out << w
        w <<= 1
    return out & ((1 << total) - 1)


def expected_barrier(bits: int, points: int, barrier: int, strike: int) -> list[int]:
    """The model, as bit-vectors, derived from the payoff's definition rather than the circuit's.

    `alive` is the conjunction over observations of "this one is at or above B", which is exactly
    `min(path) >= B` without computing a minimum at all -- so this shares no reasoning with the
    tree of comparators the circuit uses.
    """
    n_in = bits * points
    mask = (1 << (1 << n_in)) - 1

    alive = mask
    for p in range(points):
        alive &= _field_map(lambda v: v >= barrier, p, bits, n_in)

    last = points - 1
    return [
        alive & _field_map(lambda v, i=i: (min(v, strike) >> i) & 1, last, bits, n_in)
        for i in range(bits)
    ]



# --------------------------------------------------------------------------- the component library
#
# ARCHITECTURE.md section 6.5. These three exist so that an instrument can be assembled out of
# circuits somebody else already paid for.
#
# The one property that makes a component a component is that it takes **no parameters**. A
# comparator against a baked-in strike is not reusable -- every strike would need its own
# tape-out, and the library would be worthless. So `cmp` and `mux` below compare and select
# between two *variable* operands, and a constant strike is supplied by wiring the operand's bits
# to TAP-02's constant signals 0 and 1, which costs nothing.


def build_cmp(bits: int) -> tuple[bytes, int, int]:
    """`a < b` for two `bits`-wide operands. Returns (netlist, nIn, nOut).

    Inputs `[0, bits)` are `a` and `[bits, 2*bits)` are `b`, LSB-first in both cases -- the order
    `Observation.pack` writes two sources in. One output bit.
    """
    if not 1 <= bits <= 32:
        raise ValueError("bits out of range")

    b = Builder(2 * bits)
    a = [b.input_bit(i) for i in range(bits)]
    c = [b.input_bit(bits + i) for i in range(bits)]

    # The same least-significant-bit-upwards ripple as everywhere else in this file, and for the
    # same reason: a more significant bit is processed later, so it overrides the lower bits'
    # verdict, and one state bit is enough. See build_collar for what going downwards cost.
    lt = CONST0
    for i in range(bits):
        a_lt_b = b.and_(b.not_(a[i]), c[i])
        eq = b.xnor_(a[i], c[i])
        lt = b.or_(a_lt_b, b.and_(eq, lt))

    # TAP-02 section 4: the output is the last signal. The ripple's final gate already is it,
    # unless `bits` is such that nothing was emitted, which cannot happen for bits >= 1.
    assert lt == b.next - 1, "the comparator's verdict must be the last signal"
    return b.encode(), 2 * bits, 1


def build_mux(bits: int) -> tuple[bytes, int, int]:
    """`s ? a : b`, bitwise over `bits`-wide operands. Returns (netlist, nIn, nOut).

    Input 0 is the selector, `[1, 1+bits)` is `a`, `[1+bits, 1+2*bits)` is `b`.
    """
    if not 1 <= bits <= 32:
        raise ValueError("bits out of range")

    n_in = 1 + 2 * bits
    b = Builder(n_in)
    sel = b.input_bit(0)
    a = [b.input_bit(1 + i) for i in range(bits)]
    c = [b.input_bit(1 + bits + i) for i in range(bits)]

    # out_i = nand(nand(s, a_i), nand(not s, b_i)), with the precursors emitted first so the
    # output block is exactly nOut contiguous gates.
    nsel = b.not_(sel)
    p1 = [b.nand(sel, a[i]) for i in range(bits)]
    p2 = [b.nand(nsel, c[i]) for i in range(bits)]

    first_out = b.next
    for i in range(bits):
        b.nand(p1[i], p2[i])
    assert b.next - first_out == bits, "the output block must be exactly nOut gates"
    return b.encode(), n_in, bits


def build_min_composed(cpu: bytes, cid_cmp: int, cid_mux: int, bits: int) -> tuple[bytes, int, int]:
    """`min(a, b)` as **two REFs and no gates of its own**. Returns (netlist, nIn, nOut).

    This is the whole argument of ARCHITECTURE.md section 6.5 in one function. The circuit owns
    no NAND record, so taping it out burns **zero** transistors: its author pays the flat
    `TAPEOUT_FEE` and nothing else, while the gates it runs were bought once by whoever taped out
    `cmp` and `mux`. `test/fork/RefComposition.t.sol` measures that against the real contracts
    and checks the composed circuit answers identically to the monolithic one.

        signals:  0, 1 = constants
                  2 .. 1+bits        = a
                  2+bits .. 1+2bits  = b
                  REF cmp(a, b)      -> lt
                  REF mux(lt, a, b)  -> the outputs, which are the last nOut signals
    """
    b = Builder(2 * bits)
    a = [b.input_bit(i) for i in range(bits)]
    c = [b.input_bit(bits + i) for i in range(bits)]

    lt = b.ref(cpu, cid_cmp, a + c, 1)
    first_out = b.ref(cpu, cid_mux, [lt] + a + c, bits)

    assert b.local_gates == 0, "a composed circuit must own no gates, or it burns transistors"
    assert first_out + bits == b.next, "the REF's outputs must be the last nOut signals"
    return b.encode(), 2 * bits, bits


def build_collar_composed(cpu: bytes, cid_min: int, strike: int, bits: int) -> tuple[bytes, int, int]:
    """`min(x, K)` as **one REF and no gates of its own**. Returns (netlist, nIn, nOut).

    The strike is not compiled into a circuit; it is wired. TAP-02 numbers signal 0 as the
    constant 0 and signal 1 as the constant 1, so each bit of `K` is supplied by referencing one
    of those two signals. That is what keeps `min` a reusable component instead of one circuit
    per strike -- and it is why a new collar costs its author the flat tape-out fee and nothing
    more, however many strikes they publish.
    """
    if not 0 <= strike < (1 << bits):
        raise ValueError(f"strike {strike} does not fit in {bits} bits")

    b = Builder(bits)
    x = [b.input_bit(i) for i in range(bits)]
    k = [CONST1 if (strike >> i) & 1 else CONST0 for i in range(bits)]

    first_out = b.ref(cpu, cid_min, x + k, bits)
    assert b.local_gates == 0, "a composed circuit must own no gates"
    assert first_out + bits == b.next
    return b.encode(), bits, bits


def expected_cmp(bits: int) -> list[int]:
    """`a < b` for every packed input, as one bit-vector. Built from ranges, not from a ripple."""
    nb = 1 << bits
    full = (1 << nb) - 1
    out = 0
    for b in range(nb):
        below = (1 << b) - 1  # bit a set iff a < b
        out |= (below & full) << (b * nb)
    return [out]


def expected_mux(bits: int) -> list[int]:
    """`s ? a : b` for every packed input, as one integer per output bit.

    Straight from the definition of a multiplexer over bit-vectors -- `(s & a) | (~s & b)` --
    rather than from the NAND identity the circuit is built on, so the two share no reasoning.

    The selector is input 0, which is **bit 0 of the input index**, not the top bit: the
    s = 0 and s = 1 cases interleave rather than splitting the space in half. Getting that
    backwards is what the first version of this model did, and the exhaustive check caught it
    immediately.
    """
    n_in = 1 + 2 * bits
    mask = (1 << (1 << n_in)) - 1

    sel = _input_vector(0, n_in)
    out = []
    for i in range(bits):
        a_i = _input_vector(1 + i, n_in)
        b_i = _input_vector(1 + bits + i, n_in)
        out.append(((sel & a_i) | (~sel & b_i)) & mask)
    return out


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


def bitslice_eval(netlist: bytes, bits: int, n_out: int | None = None) -> list[int]:
    """Evaluate the netlist for EVERY input at once, and return one big integer per output bit.

    Each signal is held as a 2**bits-wide integer whose bit `j` is that signal's value when the
    input is `j`. A NAND over all inputs is then a single `~(a & b)` on two large integers, so
    the whole exhaustive run is one pass over the gates rather than 2**bits passes.

    `bits` is nIn; `n_out` defaults to nIn for the square circuits and is given explicitly for
    the ones that narrow (the digital returns 1 bit, `minof2` returns half).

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

    return sig[-(n_out if n_out is not None else bits):]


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


def expected_digital(strike: int, bits: int) -> list[int]:
    """`1 if j >= K else 0` for every `j`, as one bit-vector."""
    n = 1 << bits
    mask = (1 << n) - 1
    below = (1 << min(strike, n)) - 1  # bit j set iff j < K
    return [mask & ~below]


def expected_minof2(half: int) -> list[int]:
    """`min(a, b)` for every packed input, as one integer per output bit.

    Derived from `min`'s definition by ranges rather than by comparison, so it shares no
    reasoning with the circuit it checks. For each fixed `b` the inputs form a contiguous block
    of `2**half` bits, and inside that block `a < b` is the prefix `[0, b)`: below it the answer
    is `a`, at or above it the answer is the constant `b`. Assembling 2**half blocks of 2**half
    bits is fast, and -- unlike rippling a comparator over bit-vectors -- it cannot be wrong in
    the same way the compiler is.
    """
    nb = 1 << half
    full = (1 << nb) - 1
    a_pat = [_input_vector(i, half) for i in range(half)]  # bit a set iff (a >> i) & 1

    out = [0] * half
    for b in range(nb):
        below = (1 << b) - 1  # bit a set iff a < b
        at_or_above = full & ~below
        for i in range(half):
            blk = (a_pat[i] & below) | (at_or_above if (b >> i) & 1 else 0)
            out[i] |= blk << (b * nb)
    return out


# --------------------------------------------------------------------------- the registry


class Spec:
    """One instrument: how to build it, what it ought to compute, and where to pin it.

    The commands below are generic over this, so adding an instrument to the set means adding a
    `Spec` and nothing else. `expected` must be derived independently of `build` -- a model that
    reasons the way the compiler does would agree with its bugs.
    """

    def __init__(self, name, netlist, n_in, n_out, model, expected, label, probes, fixture, params):
        self.name, self.netlist, self.n_in, self.n_out = name, netlist, n_in, n_out
        self.model, self.expected, self.label = model, expected, label
        self.probes, self.fixture, self.params = probes, fixture, params


def spec(args) -> Spec:
    circuit = getattr(args, "circuit", "collar")
    if circuit == "collar":
        nl, ni, no = build_collar(args.strike, args.bits)
        n = 1 << args.bits
        return Spec(
            "collar", nl, ni, no,
            lambda x: min(x, args.strike),
            lambda: expected_bitslices(args.strike, args.bits),
            f"collar  min(x, {args.strike:,})  over {args.bits} bits",
            sorted({0, 1, 2, args.strike - 1, args.strike, args.strike + 1,
                    args.strike * 2, n - 2, n - 1} & set(range(n))),
            "collar_vectors.json", ("strike", "bits"),
        )
    if circuit == "digital":
        nl, ni, no = build_digital(args.strike, args.bits)
        n = 1 << args.bits
        return Spec(
            "digital", nl, ni, no,
            lambda x: 1 if x >= args.strike else 0,
            lambda: expected_digital(args.strike, args.bits),
            f"digital  x >= {args.strike:,}  over {args.bits} bits -> 1 bit",
            sorted({0, 1, args.strike - 1, args.strike, args.strike + 1, n - 1} & set(range(n))),
            "digital_vectors.json", ("strike", "bits"),
        )
    if circuit == "barrier":
        nl, ni, no = build_barrier(args.bits, args.points, args.barrier, args.strike)
        nb = (1 << args.bits) - 1

        def model(x, bits=args.bits, pts=args.points, B=args.barrier, K=args.strike, m=nb):
            path = [(x >> (p * bits)) & m for p in range(pts)]
            return 0 if min(path) < B else min(path[-1], K)

        probes = []
        for v in (args.barrier - 1, args.barrier, args.barrier + 1, args.strike, nb):
            if 0 <= v <= nb:
                probes.append(sum(v << (p * args.bits) for p in range(args.points)))
        return Spec(
            "barrier", nl, ni, no, model,
            lambda: expected_barrier(args.bits, args.points, args.barrier, args.strike),
            f"barrier  down-and-out collar, B={args.barrier:,} K={args.strike:,}, "
            f"over {args.points} points of {args.bits} bits",
            sorted(set(probes)),
            f"barrier_{args.bits}x{args.points}_vectors.json",
            ("bits", "points", "barrier", "strike"),
        )
    if circuit == "cmp":
        nl, ni, no = build_cmp(args.half)
        m = (1 << args.half) - 1
        return Spec(
            "cmp", nl, ni, no,
            lambda x: 1 if (x & m) < ((x >> args.half) & m) else 0,
            lambda: expected_cmp(args.half),
            f"cmp  a < b  over two {args.half}-bit operands",
            sorted({0, 1, m, m << args.half, (m << args.half) | m,
                    (1 << args.half) | 1, (5 << args.half) | 3, (3 << args.half) | 5}),
            f"cmp{args.half}_vectors.json", ("half",),
        )
    if circuit == "mux":
        nl, ni, no = build_mux(args.half)
        h = args.half
        m = (1 << h) - 1
        return Spec(
            "mux", nl, ni, no,
            lambda x: ((x >> 1) & m) if (x & 1) else ((x >> (1 + h)) & m),
            lambda: expected_mux(h),
            f"mux  s ? a : b  over two {h}-bit operands",
            sorted({0, 1, 2, 3, (m << 1), (m << 1) | 1, (m << (1 + h)), (m << (1 + h)) | 1}),
            f"mux{h}_vectors.json", ("half",),
        )
    if circuit == "minof2":
        h = args.half
        nl, ni, no = build_minof2(h)
        m = (1 << h) - 1
        return Spec(
            "minof2", nl, ni, no,
            lambda x: min(x & m, (x >> h) & m),
            lambda: expected_minof2(h),
            f"minof2  min(a, b)  over two {h}-bit observations",
            sorted({0, 1, m, m << h, (m << h) | m, (1 << h) | 1,
                    (5 << h) | 3, (3 << h) | 5, ((m - 1) << h) | m} & set(range(1 << ni))),
            "minof2_vectors.json", ("half",),
        )
    raise ValueError(f"unknown circuit {circuit}")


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
    sp = spec(args)
    sh = _shape(sp.netlist, sp.n_in, sp.n_out)
    print(sp.label)
    for k, v in sh.items():
        print(f"  {k:<10} {v}")
    gas = 47_023 + 2_303 * sh["gates"]
    print(f"  {'eval gas':<10} ~{gas:,}  ({gas / 210_000_000 * 100:.2f}% of an X Layer block)")
    print(f"  {'transistors':<10} {sh['gates']}  = {sh['gates'] * 0.00001:.5f} OKB to mint")
    print(f"  {'tape-out':<10} 0.0013 OKB")
    if args.out:
        with open(args.out, "wb") as f:
            f.write(sp.netlist)
        print(f"\nwritten to {args.out}")
    return 0


def cmd_verify(args):
    sp = spec(args)
    sh = _shape(sp.netlist, sp.n_in, sp.n_out)
    n = 1 << sp.n_in
    print(f"{sp.label} ({sh['gates']} gates, {sh['bytes']} bytes)")

    import random

    rng = random.Random(args.seed)
    circuit = ref.load(sp.netlist, sp.n_in, sp.n_out)

    # Too wide to enumerate? Then the bit-sliced evaluator cannot run at all -- it holds one
    # 2**nIn-bit integer per signal -- so verification is TAP-02's own evaluator against the
    # model, on a large sample, and the exhaustive guarantee comes from `selfcheck` at the
    # widths it can reach. Said plainly rather than quietly skipped.
    if sp.n_in > MAX_EXHAUSTIVE_BITS:
        print(f"\n1. {n:,} inputs is too many to enumerate ({sp.n_in} input bits).")
        print(f"   TAP-02 reference evaluator vs the model, on {args.wide_sample:,} random inputs.")
        print("   The construction is width-independent and IS verified exhaustively at every")
        print("   width `selfcheck` covers.")
        bad = 0
        for _ in range(args.wide_sample):
            j = rng.randrange(n)
            _, outs = ref.beat(circuit, [], [(j >> i) & 1 for i in range(sp.n_in)])
            got = sum(outs[i] << i for i in range(sp.n_out))
            if got != sp.model(j):
                bad += 1
                if bad == 1:
                    print(f"   MISMATCH at x={j}: circuit says {got}, model says {sp.model(j)}")
        if bad:
            return 1
        print(f"   [ok] {args.wide_sample:,}/{args.wide_sample:,} agree")

        print("\n2. the boundaries")
        for j in sp.probes:
            _, outs = ref.beat(circuit, [], [(j >> i) & 1 for i in range(sp.n_in)])
            got, exp = sum(outs[i] << i for i in range(sp.n_out)), sp.model(j)
            print(f"   x={j:<24} model={exp:<10} circuit={got:<10} [{'ok' if got == exp else 'FAIL'}]")
            if got != exp:
                return 1

        print("\n3. the committed fixture")
        drift = _fixture_matches(sp, _fixture_path(args, sp))
        if drift:
            print(f"   [FAIL] {drift}; re-run `fixture` and review the diff")
            return 1
        print("   [ok] the compiler still produces the committed bytes")
        print(f"\n[ok] the netlist computes {sp.name} on every input sampled")
        return 0

    def read(slices, j):
        return sum(((slices[i] >> j) & 1) << i for i in range(sp.n_out))

    # 1. the fast evaluator must agree with TAP-02's own, or it proves nothing
    print(f"\n1. bit-sliced evaluator vs TAP-02 reference.py, on {args.sample} random inputs")
    slices = bitslice_eval(sp.netlist, sp.n_in, sp.n_out)
    bad = 0
    for _ in range(args.sample):
        j = rng.randrange(n)
        _, outs = ref.beat(circuit, [], [(j >> i) & 1 for i in range(sp.n_in)])
        for i in range(sp.n_out):
            if outs[i] != ((slices[i] >> j) & 1):
                bad += 1
    if bad:
        print(f"   MISMATCH on {bad} bits")
        return 1
    print(f"   [ok] {args.sample}/{args.sample}")

    # 2. the exhaustive check, against a model derived independently of the compiler
    print(f"\n2. every input: {n:,} of them")
    t0 = time.time()
    want = sp.expected()
    mismatched = [i for i in range(sp.n_out) if slices[i] != want[i]]
    dt = time.time() - t0
    if mismatched:
        i = mismatched[0]
        diff = slices[i] ^ want[i]
        j = (diff & -diff).bit_length() - 1
        print(f"   MISMATCH at x={j}: circuit says {read(slices, j)}, model says {sp.model(j)}")
        return 1
    print(f"   [ok] {n:,}/{n:,} inputs, all {sp.n_out} output bit(s), in {dt:.1f}s")

    # 3. the boundaries, named explicitly, because they are where a comparator goes wrong
    print("\n3. the boundaries")
    for j in sp.probes:
        got, exp = read(slices, j), sp.model(j)
        print(f"   x={j:<12} model={exp:<12} circuit={got:<12} [{'ok' if got == exp else 'FAIL'}]")
        if got != exp:
            return 1

    print("\n4. the committed fixture")
    drift = _fixture_matches(sp, _fixture_path(args, sp))
    if drift:
        print(f"   [FAIL] {drift}; re-run `fixture` and review the diff")
        return 1
    print("   [ok] the compiler still produces the committed bytes")

    print(f"\n[ok] the netlist computes {sp.name} on every input it can be given")
    return 0


def _rpc(method: str, params: list):
    body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode()
    req = urllib.request.Request(RPC, data=body, headers={"content-type": "application/json", "user-agent": "stamp-verify/1"})
    return json.load(urllib.request.urlopen(req, timeout=60))


def cmd_wellform(args):
    """Ask the deployed TapeOut contract whether it would accept this netlist.

    TAP-02 section 6: a simulated `tapeout` reaches the well-formedness checks only when it
    carries the fee from an address whose balance covers it, which an `eth_call` state override
    can arrange. It then reverts with a section 3 reason for an ill-formed netlist, and at the
    transistor burn for a well-formed one when the caller holds no tokens. So "reverts with an
    ERC-1155 balance error" is the chain saying yes.
    """
    sp = spec(args)
    netlist, n_in, n_out = sp.netlist, sp.n_in, sp.n_out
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


def _fixture_path(args, sp) -> str:
    return os.path.join(_HERE, getattr(args, "fixture", None) or sp.fixture)



def cmd_fixture(args):
    """Pin the compiler's output, so a change to it shows up as a diff rather than silently."""
    sp = spec(args)

    # Probe outputs come from whichever evaluator can run this width: the bit-sliced one when
    # every input can be enumerated, TAP-02's own otherwise.
    if sp.n_in <= MAX_EXHAUSTIVE_BITS:
        slices = bitslice_eval(sp.netlist, sp.n_in, sp.n_out)

        def at(j):
            return sum(((slices[i] >> j) & 1) << i for i in range(sp.n_out))
    else:
        circuit = ref.load(sp.netlist, sp.n_in, sp.n_out)

        def at(j):
            _, outs = ref.beat(circuit, [], [(j >> i) & 1 for i in range(sp.n_in)])
            return sum(outs[i] << i for i in range(sp.n_out))

    out = {
        "format": "stamp-instrument-vectors/1",
        "note": "Generated by tools/compile_instruments.py fixture. `verify` refuses to pass if "
                "the compiler no longer produces these exact bytes, so a change to the gate "
                "construction is visible in a diff instead of silent.",
        "circuit": sp.name,
        "label": sp.label,
        # the parameters stay flat at the top level: this is a published contract that
        # test/unit/Collar.t.sol and the term-sheet tooling read by name.
        **{k: getattr(args, k) for k in sp.params},
        "shape": _shape(sp.netlist, sp.n_in, sp.n_out),
        "netlist": "0x" + sp.netlist.hex(),
        "probes": [{"x": j, "expected": sp.model(j), "circuit": at(j)} for j in sp.probes],
    }
    path = _fixture_path(args, sp)
    with open(path, "w") as f:
        json.dump(out, f, indent=2)
        f.write("\n")
    print(f"[ok] {len(sp.netlist)} bytes, {out['shape']['gates']} gates -> {path}")
    return 0


def _fixture_matches(sp, path: str) -> str:
    if not os.path.exists(path):
        return "no fixture committed"
    f = json.load(open(path))
    if f.get("circuit") != sp.name:
        return ""
    if f["netlist"] != "0x" + sp.netlist.hex():
        return "the compiler no longer produces the committed bytes"
    return ""


def cmd_selfcheck(args):
    """Exhaustive verification of every circuit in the set, over a range of parameters."""
    failures = 0

    print("collar  min(x, K)")
    for bits in range(2, args.bits + 1):
        n = 1 << bits
        for k in sorted({0, 1, n // 3, n // 2, n - 2, n - 1}):
            nl, ni, no = build_collar(k, bits)
            ref.load(nl, ni, no)
            ok = bitslice_eval(nl, ni, no) == expected_bitslices(k, bits)
            failures += not ok
            print(f"  bits={bits:<3} K={k:<12} {n:>10,} inputs  {len(nl) // 7:>4} gates  "
                  f"[{'ok' if ok else 'FAIL'}]")

    print("\ndigital  x >= K")
    for bits in range(2, args.bits + 1):
        n = 1 << bits
        for k in sorted({0, 1, n // 2, n - 1}):
            nl, ni, no = build_digital(k, bits)
            ref.load(nl, ni, no)
            ok = bitslice_eval(nl, ni, no) == expected_digital(k, bits)
            failures += not ok
            print(f"  bits={bits:<3} K={k:<12} {n:>10,} inputs  {len(nl) // 7:>4} gates  "
                  f"[{'ok' if ok else 'FAIL'}]")

    print("\nminof2  min(a, b)")
    for half in range(1, (args.bits // 2) + 1):
        nl, ni, no = build_minof2(half)
        ref.load(nl, ni, no)
        ok = bitslice_eval(nl, ni, no) == expected_minof2(half)
        failures += not ok
        print(f"  half={half:<3} {'':<14} {1 << ni:>10,} inputs  {len(nl) // 7:>4} gates  "
              f"[{'ok' if ok else 'FAIL'}]")

    print("\ncmp  a < b   (the component)")
    for half in range(1, (args.bits // 2) + 1):
        nl, ni, no = build_cmp(half)
        ref.load(nl, ni, no)
        ok = bitslice_eval(nl, ni, no) == expected_cmp(half)
        failures += not ok
        print(f"  half={half:<3} {'':<14} {1 << ni:>10,} inputs  {len(nl) // 7:>4} gates  "
              f"[{'ok' if ok else 'FAIL'}]")

    print("\nmux  s ? a : b   (the component)")
    for half in range(1, (args.bits // 2) + 1):
        nl, ni, no = build_mux(half)
        ref.load(nl, ni, no)
        ok = bitslice_eval(nl, ni, no) == expected_mux(half)
        failures += not ok
        print(f"  half={half:<3} {'':<14} {1 << ni:>10,} inputs  {len(nl) // 7:>4} gates  "
              f"[{'ok' if ok else 'FAIL'}]")

    print("\nbarrier  down-and-out collar over a declared path")
    for bits, pts, B, K in ((3, 2, 2, 5), (3, 3, 2, 5), (4, 3, 5, 11), (4, 4, 5, 11),
                            (5, 3, 7, 20), (6, 4, 10, 40)):
        nl, ni, no = build_barrier(bits, pts, B, K)
        ref.load(nl, ni, no)
        ok = bitslice_eval(nl, ni, no) == expected_barrier(bits, pts, B, K)
        failures += not ok
        print(f"  bits={bits} pts={pts} B={B:<3} K={K:<3} {1 << ni:>12,} inputs  "
              f"{len(nl) // 7:>4} gates  [{'ok' if ok else 'FAIL'}]")

    # The verifier has to be shown to fail on a circuit that is actually wrong, or passing it
    # means nothing. This is the real bug, reintroduced on purpose.
    print("\n  the verifier, checked against the mistake that was actually made:")
    nl, ni, no = build_collar(22_000, 16, mutate="msb_first")
    ref.load(nl, ni, no)  # still well-formed -- the bug is semantic, not structural
    caught = bitslice_eval(nl, ni, no) != expected_bitslices(22_000, 16)
    print(f"  msb_first comparator at bits=16  [{'caught' if caught else 'NOT CAUGHT'}]")
    failures += not caught

    import random as _r

    rng = _r.Random(1)
    sl = bitslice_eval(nl, ni, no)
    missed = sum(
        1 for _ in range(512)
        for j in [rng.randrange(1 << 16)]
        if sum(((sl[i] >> j) & 1) << i for i in range(16)) == min(j, 22_000)
    )
    print(f"  and 512 random inputs would have passed it {missed}/512 of the time")

    print(f"\n{'[ok] every circuit verified exhaustively' if not failures else f'[FAIL] {failures}'}")
    return 1 if failures else 0


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    for name in ("build", "verify", "wellform", "fixture"):
        sp = sub.add_parser(name)
        sp.add_argument("--circuit",
                        choices=("collar", "digital", "minof2", "cmp", "mux", "barrier"),
                        default="collar")
        sp.add_argument("--strike", type=int, default=22_000)
        sp.add_argument("--bits", type=int, default=24)
        sp.add_argument("--half", type=int, default=12)
        sp.add_argument("--points", type=int, default=4)
        sp.add_argument("--barrier", type=int, default=45_000)
        sp.add_argument("--fixture")
        if name == "build":
            sp.add_argument("--out")
        if name == "verify":
            sp.add_argument("--sample", type=int, default=512)
            sp.add_argument("--seed", type=int, default=7)
            sp.add_argument("--wide-sample", type=int, default=4_000)
    sc = sub.add_parser("selfcheck")
    sc.add_argument("--bits", type=int, default=12)
    args = p.parse_args()
    return {"build": cmd_build, "verify": cmd_verify, "wellform": cmd_wellform,
            "fixture": cmd_fixture, "selfcheck": cmd_selfcheck}[args.cmd](args)


if __name__ == "__main__":
    sys.exit(main())
