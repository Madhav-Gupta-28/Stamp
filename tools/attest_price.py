#!/usr/bin/env python3
"""Fetch an equity price from two independent public sources and emit the attestation.

This is the off-chain half of StampPriceAttestor. It deliberately does NOT send a
transaction and never touches a key: it prints the exact `cast send` for a human to run,
so the only thing that can move money is a command somebody typed.

WHY TWO SOURCES. One source is a single point of both failure and dishonesty. Two
independent ones that must agree within a band turn "the publisher said so" into "the
publisher said so and here are two public endpoints that said the same thing, hashed on
chain so you can check later". It does not make the oracle trustless. It makes lying leave
evidence.

WHY THE BAND IS WIDE. Measured on NVDA on 2026-11-25: Yahoo said 155.38 and Nasdaq said
153.88 at the same moment -- 97 bps apart -- because one quotes the regular-session close
and the other an after-hours print. A 50 bp band would have rejected a perfectly honest
pair. The band is a disagreement detector, not a precision claim.

Usage:
    python3 -I tools/attest_price.py NVDA --attestor 0x... [--max-bps 300]
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
import urllib.request
from dataclasses import dataclass

TIMEOUT = 20
UA = {"User-Agent": "Mozilla/5.0 (compatible; stamp-attestor/1)"}


@dataclass(frozen=True)
class Quote:
    source: str
    price: float
    at: int
    raw: bytes


def _get(url: str) -> bytes:
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=TIMEOUT) as r:  # noqa: S310 - fixed https hosts
        return r.read()


def yahoo(symbol: str) -> Quote:
    raw = _get(f"https://query1.finance.yahoo.com/v8/finance/chart/{symbol}?interval=1d&range=1d")
    m = json.loads(raw)["chart"]["result"][0]["meta"]
    return Quote("yahoo", float(m["regularMarketPrice"]), int(m["regularMarketTime"]), raw)


def nasdaq(symbol: str) -> Quote:
    raw = _get(f"https://api.nasdaq.com/api/quote/{symbol}/info?assetclass=stocks")
    d = json.loads(raw)["data"]["primaryData"]
    price = float(d["lastSalePrice"].replace("$", "").replace(",", ""))
    # Nasdaq gives a human string, not an epoch. The on-chain timestamp must be an instant we
    # can defend, so Yahoo's epoch is used and Nasdaq is a corroborator only. Stated rather
    # than quietly papered over with time.time().
    return Quote("nasdaq", price, 0, raw)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("symbol")
    ap.add_argument("--attestor", required=True, help="deployed StampPriceAttestor address")
    ap.add_argument("--max-bps", type=int, default=300, help="largest tolerated source disagreement")
    ap.add_argument("--rpc", default="https://xlayerrpc.okx.com")
    a = ap.parse_args()

    quotes = []
    for fn in (yahoo, nasdaq):
        try:
            quotes.append(fn(a.symbol))
        except Exception as e:  # a dead source is a reason to stop, not to guess
            print(f"  {fn.__name__:<8} FAILED: {e}", file=sys.stderr)

    if len(quotes) < 2:
        print("\nrefusing: both sources must answer. Nothing is published on one opinion.", file=sys.stderr)
        return 1

    for q in quotes:
        print(f"  {q.source:<8} ${q.price:,.2f}")

    lo, hi = min(q.price for q in quotes), max(q.price for q in quotes)
    mid = (lo + hi) / 2
    spread_bps = (hi - lo) / mid * 10_000
    print(f"  spread   {spread_bps:.1f} bps (tolerance {a.max_bps})")

    if spread_bps > a.max_bps:
        print("\nrefusing: the sources disagree by more than the tolerance.", file=sys.stderr)
        print("Publishing the average here would hide a real disagreement.", file=sys.stderr)
        return 1

    # The published price is the midpoint. Not a cherry-picked side, and recorded as such.
    answer = round(mid * 1e8)
    observed_at = max(q.at for q in quotes)
    # keccak via foundry's `cast`, which this repo already requires, rather than adding a
    # Python crypto dependency to a script whose whole job is to be easy to audit.
    blob = b"".join(q.raw for q in sorted(quotes, key=lambda x: x.source))
    source_hash = subprocess.run(
        ["cast", "keccak", "0x" + blob.hex()], capture_output=True, text=True, check=True
    ).stdout.strip()

    print(f"\n  answer     {answer}  (= ${mid:,.2f} at 1e8)")
    print(f"  observedAt {observed_at}")
    print(f"  sourceHash {source_hash}")
    print("\nRun this yourself. This script holds no key and sends nothing:\n")
    print(
        f'  cast send {a.attestor} "push(int256,uint64,bytes32)" \\\n'
        f"    {answer} {observed_at} {source_hash} \\\n"
        f"    --rpc-url {a.rpc} --account stamp-publisher"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
