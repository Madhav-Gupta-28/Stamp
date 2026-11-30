#!/usr/bin/env python3
"""Stamp term sheets: render one, publish it to DeWEB, or verify a published one.

The terms of an instrument are canonical on chain, in the series' own immutables. That is the
truth of what will settle, but nobody can read a struct, and the gap between "the terms are on
chain" and "a person can see the terms" is where mis-selling lives.

This tool closes it. The rendering is a pure, deterministic function of the on-chain terms, so a
published page can be checked against the chain byte for byte: an author can publish the true
terms, or a page that is visibly not the true terms, and nothing else.

    render   <series>            write the canonical page to a file
    digest   <series>            print the canonical encoding and its SHA-256
    vectors                      regenerate tools/termsheet_vectors.json (the differential
                                 fixture the Solidity suite checks StampTerms against)
    publish  <series>            print the exact, ready-to-sign cast commands
    verify   <series>            check the published page really is the on-chain terms

Read-only by default. `publish` never touches a key: it prints commands for a human to run.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import urllib.request

RPC = os.environ.get("XLAYER_RPC", "https://rpc.xlayer.tech")

# TAP-10, X Layer. Verified live; see ARCHITECTURE.md section 3.13.
SITE_REGISTRY = "0xd6EFb7adCc9c83dC4924Ad56f6a8E4e969b9ADB6"
DOMAIN_BINDING = "0x68809Fd2fb343aA57D0aeB7f33Defe477c9666f9"
CONTAINER_OPENER = "0x536adD8F30f03b69f6fbF29d425A816A0dC50106"
TAPEOUT_FACTORY = "0x1f09DAeFA827f02CBb40967cc91b259763760761"
XLAYER_AREA_CODE = 2

# No leading slash. TAP-10 section 7.2 step 3 appends `index.html` to an empty path and
# then *removes* the leading `/` before lookup, so a file stored at "/index.html" is never
# found for a request to "/". Confirmed against a live DeWEB site before it mattered: every
# one of the 21 paths in Sworn's container reads "assets/..." and "index.html", never
# "/assets/...". This was "/index.html" and would have published a page nobody could open.
TERM_SHEET_PATH = "index.html"
VERSION = b"stamp/2\x00"  # bytes8, right-padded exactly as Solidity pads a string literal
ONE = 10**18

SOURCE_KIND = {0: "Chainlink Data Streams", 1: "Chainlink price feed (AggregatorV3)"}
DENOM_KIND = {0: "a constant fixed by the author", 1: "one of the instrument's own observations"}


# --------------------------------------------------------------------------- chain access


def rpc(method: str, params: list) -> object:
    body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode()
    req = urllib.request.Request(RPC, data=body, headers={"content-type": "application/json", "user-agent": "stamp-verify/1"})
    out = json.load(urllib.request.urlopen(req, timeout=40))
    if "error" in out:
        raise RuntimeError(f"{method} failed: {out['error']}")
    return out["result"]


def selector(signature: str) -> str:
    """keccak256 of a signature, truncated to 4 bytes.

    Python has no keccak in the standard library, so the selectors this tool needs are listed
    rather than computed. Each is checked by tools/selectors_check.sh against `cast sig`.
    """
    table = {
        # Verified against `cast sig` by tools/selectors.sh, which fails the build on any
        # divergence. They are listed rather than computed because Python has no keccak in
        # the standard library, and a wrong selector here reads the wrong field silently.
        "termsDigest()": "0xab286afd",
        "container()": "0x90e534a7",
        "collateral()": "0xd8dfeb45",
        "processor()": "0xce1b1d43",
        "circuitId()": "0x030c9d5c",
        "observeAt()": "0xd8edce78",
        "window()": "0x461645bf",
        "fallbackDelay()": "0x802c24a5",
        "fallbackW()": "0x6a2cc461",
        "authorFeeBps()": "0x0581555f",
        "denomKind()": "0xbd0a27d1",
        "denomConst()": "0x685b6776",
        "denomSource()": "0xe6f01f9a",
        "sourceCount()": "0xc6076280",
        "sourceAt(uint256)": "0xabc4bccf",
        "thePin()": "0x1876bc4f",
        "monthlyFee()": "0x8cfd3e40",
        "FEE()": "0xc57981b5",
        "fileInfo(address,string)": "0x6c609107",
        "read(address,string)": "0xccaa7afb",
        "putFile(address,string,string,bytes32,bytes)": "0xfab2ed82",
        "open(address,uint256)": "0x0a0e5c9d",
    }
    if signature not in table:
        raise KeyError(signature)
    return table[signature]


def eth_call(to: str, data: str, block: str = "latest") -> bytes:
    if not data.startswith("0x"):
        data = "0x" + data
    return bytes.fromhex(rpc("eth_call", [{"to": to, "data": data}, block])[2:])


# --------------------------------------------------------------------------- the canonical form


def canonical(terms: dict) -> bytes:
    """The byte-for-byte equivalent of StampTerms.canonical in src/StampTerms.sol.

    A fixed field order with no free text and nothing the author can colour. Any divergence from
    the Solidity is caught by test/unit/Terms.t.sol, which checks this function's output through
    tools/termsheet_vectors.json.
    """
    out = bytearray()
    out += VERSION
    out += bytes.fromhex(terms["collateral"][2:])
    out += bytes.fromhex(terms["processor"][2:])
    out += terms["circuitId"].to_bytes(32, "big")
    out += bytes.fromhex(terms["netlistHash"][2:])
    out += len(terms["sources"]).to_bytes(1, "big")
    for s in terms["sources"]:
        out += s["kind"].to_bytes(1, "big")
        out += bytes.fromhex(s["feedId"][2:])
        out += bytes.fromhex(s["feed"][2:])
        out += s["bits"].to_bytes(1, "big")
        out += s["expo"].to_bytes(1, "big", signed=True)  # int8, two's complement
        out += s["cap"].to_bytes(32, "big")
        out += s["offset"].to_bytes(4, "big", signed=True)  # int32, two's complement
    out += terms["denomKind"].to_bytes(1, "big")
    out += terms["denomConst"].to_bytes(8, "big")
    out += terms["denomSource"].to_bytes(1, "big")
    out += terms["observeAt"].to_bytes(8, "big")
    out += terms["window"].to_bytes(4, "big")
    out += terms["fallbackDelay"].to_bytes(4, "big")
    out += terms["fallbackW"].to_bytes(32, "big")
    out += terms["authorFeeBps"].to_bytes(2, "big")
    return bytes(out)


def digest(terms: dict) -> str:
    return "0x" + hashlib.sha256(canonical(terms)).hexdigest()


# --------------------------------------------------------------------------- reading a series


def read_terms(series: str) -> dict:
    def word(sig: str) -> int:
        return int.from_bytes(eth_call(series, selector(sig)), "big")

    def addr(sig: str) -> str:
        return "0x" + eth_call(series, selector(sig))[12:].hex()

    n = word("sourceCount()")
    sources = []
    for i in range(n):
        data = selector("sourceAt(uint256)") + hex(i)[2:].rjust(64, "0")
        raw = eth_call(series, data)
        sources.append(
            {
                "kind": int.from_bytes(raw[0:32], "big"),
                "feedId": "0x" + raw[32:64].hex(),
                "feed": "0x" + raw[64:96][12:].hex(),
                "bits": int.from_bytes(raw[96:128], "big"),
                "expo": int.from_bytes(raw[128:160], "big", signed=True),
                "cap": int.from_bytes(raw[160:192], "big"),
                "offset": int.from_bytes(raw[192:196], "big", signed=True),
            }
        )

    pin = eth_call(series, selector("thePin()"))
    return {
        "series": series,
        "collateral": addr("collateral()"),
        "processor": addr("processor()"),
        "circuitId": word("circuitId()"),
        "netlistHash": "0x" + pin[32:64].hex(),
        "sources": sources,
        "denomKind": word("denomKind()"),
        "denomConst": word("denomConst()"),
        "denomSource": word("denomSource()"),
        "observeAt": word("observeAt()"),
        "window": word("window()"),
        "fallbackDelay": word("fallbackDelay()"),
        "fallbackW": word("fallbackW()"),
        "authorFeeBps": word("authorFeeBps()"),
        "container": addr("container()"),
        "termsDigest": "0x" + eth_call(series, selector("termsDigest()")).hex(),
    }


# --------------------------------------------------------------------------- rendering


def _esc(s: str) -> str:
    return (
        str(s)
        .replace("&", "&amp;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
        .replace('"', "&quot;")
    )


def render(terms: dict) -> bytes:
    """A deterministic page: the same terms always produce the same bytes.

    No timestamp, no randomness, no external stylesheet, font or script -- DeWEB serves this from
    the chain and a shell isolates it, so anything fetched from elsewhere would be unverifiable
    and would break the one property the page exists to have.
    """
    d = digest(terms)
    rows = [
        ("Collateral", terms["collateral"]),
        ("Processor", terms["processor"]),
        ("Circuit", f"#{terms['circuitId']}"),
        ("Netlist hash", terms["netlistHash"]),
        ("Observes at", f"{terms['observeAt']} (unix seconds)"),
        ("Window", f"&plusmn;{terms['window']} s around that instant"),
        ("Fallback opens", f"{terms['observeAt'] + terms['fallbackDelay']} (unix seconds)"),
        ("Fallback weight", f"{terms['fallbackW'] / ONE:.6f} to the floor claim"),
        ("Denominator", DENOM_KIND.get(terms["denomKind"], "?")
            + (f" = {terms['denomConst']}" if terms["denomKind"] == 0
               else f" = observation #{terms['denomSource']}")),
        ("Author fee", f"{terms['authorFeeBps'] / 100:.2f}% of each deposit"),
    ]
    src_rows = []
    for i, s in enumerate(terms["sources"]):
        src_rows.append(
            f"<tr><td>#{i}</td><td>{_esc(SOURCE_KIND.get(s['kind'], '?'))}</td>"
            f"<td class=m>{_esc(s['feed'] if s['kind'] == 1 else s['feedId'])}</td>"
            f"<td>{s['bits']} bits</td><td>10<sup>{s['expo']}</sup></td>"
            f"<td class=m>{s['cap']}</td></tr>"
        )

    body = "".join(f"<tr><th>{_esc(k)}</th><td class=m>{v}</td></tr>" for k, v in rows)
    return (
        "<!doctype html>\n"
        '<html lang="en"><head><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width,initial-scale=1">'
        f"<title>Stamp term sheet &middot; circuit #{terms['circuitId']}</title>"
        "<style>"
        ":root{--fg:#111;--bg:#fff;--mut:#666;--line:#ddd}"
        "@media(prefers-color-scheme:dark){:root{--fg:#eee;--bg:#111;--mut:#999;--line:#333}}"
        "body{background:var(--bg);color:var(--fg);font:16px/1.6 system-ui,sans-serif;"
        "margin:0;padding:24px 16px}main{max-width:52rem;margin:0 auto}"
        "h1{font-size:1.5rem;margin:0 0 .25rem}p.sub{color:var(--mut);margin:0 0 2rem}"
        "table{border-collapse:collapse;width:100%;margin:0 0 2rem}"
        "th,td{text-align:left;padding:.5rem .75rem;border-bottom:1px solid var(--line);"
        "vertical-align:top}th{white-space:nowrap;font-weight:600;width:12rem}"
        ".m{font-family:ui-monospace,SFMono-Regular,Menlo,monospace;font-size:.875rem;"
        "word-break:break-all}"
        "code{font-family:ui-monospace,Menlo,monospace;font-size:.8125rem}"
        "pre{background:var(--line);padding:.75rem;overflow-x:auto;font-size:.8125rem}"
        "h2{font-size:1.125rem;margin:2rem 0 .5rem}"
        "</style></head><body><main>"
        f"<h1>Stamp term sheet</h1>"
        f'<p class="sub">Circuit #{terms["circuitId"]} on processor '
        f'<span class=m>{_esc(terms["processor"])}</span></p>'
        "<h2>What settles</h2>"
        "<p>At the instant below, this series reads its declared observations, hands the bits to "
        "the circuit named above, and divides the collateral by the number the circuit returns. "
        "The floor claim receives <code>min(num, den) / den</code> of the collateral and the "
        "upside claim receives the remainder. The two always sum to the deposit, so there is no "
        "debt, no liquidation price and no keeper.</p>"
        f"<table>{body}</table>"
        "<h2>Observations</h2>"
        "<table><tr><th>#</th><th>Kind</th><th>Feed</th><th>Width</th><th>Scale</th>"
        f"<th>Cap</th></tr>{''.join(src_rows)}</table>"
        "<h2>Terms digest</h2>"
        f'<p class="m">{_esc(d)}</p>'
        "<p>This is the SHA-256 of the canonical encoding of every term above. The series "
        "recorded it on chain when it was created, from the same terms, and it cannot change. "
        "So this page can be checked rather than trusted:</p>"
        "<pre>python3 tools/termsheet.py verify --series "
        f"{_esc(terms['series'])}</pre>"
        "<p>That re-reads the terms from the chain, re-renders this page from them, and compares "
        "the bytes. If this page were not the canonical rendering of what will settle, the "
        "comparison would fail.</p>"
        "</main></body></html>\n"
    ).encode()


# --------------------------------------------------------------------------- commands


def cmd_digest(args):
    terms = read_terms(args.series)
    enc = canonical(terms)
    print(f"canonical  {len(enc)} bytes")
    print(f"  {enc.hex()}")
    print(f"sha256     {digest(terms)}")
    print(f"on chain   {terms['termsDigest']}")
    if digest(terms) != terms["termsDigest"]:
        print("MISMATCH: this tool and the chain disagree about the terms", file=sys.stderr)
        return 1
    print("[ok] the tool and the chain agree")
    return 0


def cmd_render(args):
    terms = read_terms(args.series)
    page = render(terms)
    with open(args.out, "wb") as f:
        f.write(page)
    print(f"[ok] {len(page)} bytes -> {args.out}")
    print(f"     sha256 {hashlib.sha256(page).hexdigest()}")
    return 0


def cmd_vectors(args):
    """Regenerate the differential fixture the Solidity suite checks StampTerms against."""
    vectors = []
    for name, terms in _FIXTURES.items():
        enc = canonical(terms)
        enriched = dict(terms)
        enriched["sourceCount"] = len(terms["sources"])
        vectors.append(
            {
                "name": name,
                "terms": enriched,
                "canonical": "0x" + enc.hex(),
                "length": len(enc),
                "digest": digest(terms),
            }
        )
    out = {
        "format": "stamp-termsheet-vectors/1",
        "count": len(vectors),
        "note": "Generated by tools/termsheet.py vectors. test/unit/Terms.t.sol asserts that "
        "StampTerms.canonical and StampTerms.digest reproduce every entry, which is what keeps "
        "the Python renderer and the on-chain digest from drifting apart.",
        "vectors": vectors,
    }
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "termsheet_vectors.json")
    with open(path, "w") as f:
        json.dump(out, f, indent=2)
        f.write("\n")
    print(f"[ok] {len(vectors)} vectors -> {path}")
    for v in vectors:
        print(f"     {v['name']:<22} {v['length']:>4} bytes  {v['digest']}")
    return 0


def cmd_publish(args):
    terms = read_terms(args.series)
    page = render(terms)
    path = args.out or "termsheet.html"
    with open(path, "wb") as f:
        f.write(page)
    sha = hashlib.sha256(page).hexdigest()

    opener_fee = int.from_bytes(eth_call(CONTAINER_OPENER, selector("FEE()")), "big")
    monthly = int.from_bytes(eth_call(DOMAIN_BINDING, selector("monthlyFee()")), "big")

    print(f"page       {len(page)} bytes -> {path}")
    print(f"sha256     0x{sha}")
    print(f"container  {terms['container']}")
    print()
    print("Three transactions, in order. Nothing here signs anything: run them yourself.")
    print()
    print(f"# 1. open the circuit's container, once. FEE() reads {opener_fee} wei")
    print(
        f'cast send {CONTAINER_OPENER} "open(address,uint256)" '
        f"{terms['processor']} {terms['circuitId']} --value {opener_fee} \\"
    )
    print("     --rpc-url $XLAYER_RPC --account <your-account>")
    print()
    print("# 2. publish the page. The store keeps the SHA-256 you give it")
    print(
        f'cast send {SITE_REGISTRY} "putFile(address,string,string,bytes32,bytes)" \\'
    )
    print(
        f"     {terms['container']} {TERM_SHEET_PATH} \"text/html; charset=utf-8\" 0x{sha} "
        f"0x{page.hex()} \\"
    )
    print("     --rpc-url $XLAYER_RPC --account <your-account>")
    print()
    print(f"# 3. activate the on-chain name. monthlyFee() reads {monthly} wei, so 12 months "
          f"costs {monthly * 12} wei")
    print(
        f'cast send {DOMAIN_BINDING} "bind(string,address,uint256)" '
        f"<id>.{XLAYER_AREA_CODE}.<cpu>.tape {terms['container']} 12 "
        f"--value {monthly * 12} \\"
    )
    print("     --rpc-url $XLAYER_RPC --account <your-account>")
    print()
    if len(page) > 24_000:
        print(
            f"NOTE: {len(page)} bytes exceeds the 24,000-byte first chunk. Split it with "
            "appendChunk; see TAP-10 Appendix A."
        )
    return 0


def _read_published(container: str, path: str) -> tuple[bytes, bytes, int]:
    """(bytes, declared sha256, chunkCount) from the site store."""
    enc_path = path.encode()
    pad = (-len(enc_path)) % 32
    args = (
        bytes(12).hex()
        + container[2:]
        + (64).to_bytes(32, "big").hex()
        + len(enc_path).to_bytes(32, "big").hex()
        + enc_path.hex()
        + "00" * pad
    )
    info = eth_call(SITE_REGISTRY, selector("fileInfo(address,string)") + args)
    chunk_count = int.from_bytes(info[128:160], "big")
    declared = info[64:96]
    if chunk_count == 0:
        return b"", declared, 0
    raw = eth_call(SITE_REGISTRY, selector("read(address,string)") + args)
    length = int.from_bytes(raw[32:64], "big")
    return raw[64 : 64 + length], declared, chunk_count


def cmd_verify(args):
    terms = read_terms(args.series)
    ok = True

    print(f"series     {args.series}")
    print(f"container  {terms['container']}")

    local = digest(terms)
    print(f"\n1. the tool agrees with the chain about the terms")
    print(f"   recomputed {local}")
    print(f"   on chain   {terms['termsDigest']}")
    if local != terms["termsDigest"]:
        print("   [FAIL] the canonical encoding has drifted")
        ok = False
    else:
        print("   [ok]")

    page = render(terms)
    published, declared, chunks = _read_published(terms["container"], args.path)
    print(f"\n2. a page is published at {args.path}")
    if chunks == 0:
        print("   [none] the container has no term sheet at this path")
        return 0 if not args.strict else 1
    print(f"   [ok] {len(published)} bytes in {chunks} chunk(s)")

    actual = hashlib.sha256(published).digest()
    print(f"\n3. the store's declared SHA-256 matches its own bytes")
    print(f"   declared 0x{declared.hex()}")
    print(f"   actual   0x{actual.hex()}")
    if declared != actual:
        print("   [FAIL] the store's hash does not describe the stored bytes")
        ok = False
    else:
        print("   [ok]")

    print(f"\n4. the published page IS the canonical rendering of the on-chain terms")
    if published != page:
        print(f"   [FAIL] {len(published)} published bytes vs {len(page)} rendered")
        print("          the page is not what these terms render to; do not trust it")
        ok = False
    else:
        print("   [ok] byte for byte")

    print("\n[ok] the page is the terms" if ok else "\n[FAIL] see above")
    return 0 if ok else 1


# --------------------------------------------------------------------------- fixtures

_A = "0x" + "11" * 20
_B = "0x" + "22" * 20
_F = "0x" + "33" * 20
_H = "0x" + "44" * 32
_ID = "0x" + "55" * 32

_FIXTURES = {
    "collar-one-source": {
        "collateral": _A,
        "processor": _B,
        "circuitId": 16,
        "netlistHash": _H,
        "sources": [{"kind": 1, "feedId": "0x" + "00" * 32, "feed": _F, "bits": 24, "expo": -2,
                     "cap": (1 << 24) - 1, "offset": 0}],
        "denomKind": 1,
        "denomConst": 0,
        "denomSource": 0,
        "observeAt": 1_800_000_000,
        "window": 3600,
        "fallbackDelay": 10800,
        "fallbackW": ONE,
        "authorFeeBps": 25,
    },
    "constant-denominator": {
        "collateral": _A,
        "processor": _B,
        "circuitId": 1,
        "netlistHash": _H,
        "sources": [{"kind": 1, "feedId": "0x" + "00" * 32, "feed": _F, "bits": 8, "expo": 0,
                     "cap": 255, "offset": 0}],
        "denomKind": 0,
        "denomConst": 255,
        "denomSource": 0,
        "observeAt": 1,
        "window": 60,
        "fallbackDelay": 3660,
        "fallbackW": 0,
        "authorFeeBps": 0,
    },
    "two-sources-negative-expo": {
        "collateral": _A,
        "processor": _B,
        "circuitId": 2**64 - 1,
        "netlistHash": _H,
        "sources": [
            {"kind": 0, "feedId": _ID, "feed": "0x" + "00" * 20, "bits": 32, "expo": -18,
             "cap": (1 << 32) - 1, "offset": 0},
            {"kind": 1, "feedId": "0x" + "00" * 32, "feed": _F, "bits": 32, "expo": -8,
             "cap": (1 << 32) - 1, "offset": 0},
        ],
        "denomKind": 1,
        "denomConst": 0,
        "denomSource": 1,
        "observeAt": 2**64 - 1,
        "window": 86400,
        "fallbackDelay": 90000,
        "fallbackW": ONE // 3,
        "authorFeeBps": 50,
    },
    "four-sources-max-fields": {
        "collateral": _A,
        "processor": _B,
        "circuitId": 2**256 - 1,
        "netlistHash": _H,
        "sources": [
            {"kind": 1, "feedId": "0x" + "00" * 32, "feed": _F, "bits": 64, "expo": -1,
             "cap": 2**64 - 1, "offset": 0}
            for _ in range(4)
        ],
        "denomKind": 0,
        "denomConst": 2**64 - 1,
        "denomSource": 3,
        "observeAt": 1_900_000_000,
        "window": 86400,
        "fallbackDelay": 4_294_967_295,
        "fallbackW": ONE,
        "authorFeeBps": 50,
    },
}


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)

    for name in ("digest", "render", "publish", "verify"):
        sp = sub.add_parser(name)
        sp.add_argument("--series", required=True)
        if name in ("render", "publish"):
            sp.add_argument("--out", default="termsheet.html" if name == "publish" else "termsheet.html")
        if name == "verify":
            sp.add_argument("--path", default=TERM_SHEET_PATH)
            sp.add_argument("--strict", action="store_true", help="fail if no page is published")
    sub.add_parser("vectors")

    args = p.parse_args()
    return {
        "digest": cmd_digest,
        "render": cmd_render,
        "vectors": cmd_vectors,
        "publish": cmd_publish,
        "verify": cmd_verify,
    }[args.cmd](args)


if __name__ == "__main__":
    sys.exit(main())
