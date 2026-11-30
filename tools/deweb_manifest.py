#!/usr/bin/env python3
"""Write the manifest of what is published to DeWEB.

`web/out/` is a build artifact and is not committed, so without this there is no way
for `./verify.sh` to tell whether the copy on chain is the copy this repository
builds. The manifest is the join: every published path with the SHA-256 of its bytes,
which is exactly what `SiteRegistry.fileInfo` returns for each one.

    python3 tools/deweb_manifest.py            # write deweb.json from web/out/
    python3 tools/deweb_manifest.py --check    # rebuild and diff, exit 1 on drift
    python3 tools/deweb_manifest.py --chain    # compare the manifest to X Layer
"""
import hashlib, json, os, sys, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "web", "out")
MANIFEST = os.path.join(ROOT, "deweb.json")

CONTAINER = "0x2F1af447a9F74d8D1948B06a3f93b0625bd3925D"
NAME = "2.2.436.tape"


def build():
    if not os.path.isdir(OUT):
        sys.exit("web/out/ not found -- run `DEWEB=1 npx next build` in web/ first")
    files = {}
    for root, _, names in os.walk(OUT):
        for n in names:
            p = os.path.join(root, n)
            rel = os.path.relpath(p, OUT)
            b = open(p, "rb").read()
            files[rel] = {"bytes": len(b), "sha256": "0x" + hashlib.sha256(b).hexdigest()}
    return {
        "name": NAME,
        "container": CONTAINER,
        "files": dict(sorted(files.items())),
        "totalFiles": len(files),
        "totalBytes": sum(f["bytes"] for f in files.values()),
    }


SR = "0xd6EFb7adCc9c83dC4924Ad56f6a8E4e969b9ADB6"
RPC = os.environ.get("XLAYER_RPC", "https://rpc.xlayer.tech")


def _call(to, data):
    req = urllib.request.Request(
        RPC,
        data=json.dumps({"jsonrpc": "2.0", "id": 1, "method": "eth_call",
                         "params": [{"to": to, "data": data}, "latest"]}).encode(),
        headers={"content-type": "application/json", "user-agent": "stamp-verify/1"},
    )
    return json.load(urllib.request.urlopen(req, timeout=40)).get("result")


def file_info(path):
    """`fileInfo(address,string)` -> (sha256, chunks). Hand-encoded so this needs no
    toolchain beyond the standard library, which is the same reason tools/census.py
    speaks JSON-RPC directly."""
    pb = path.encode()
    data = ("0x6c609107" + "0" * 24 + CONTAINER[2:].lower()
            + (2 * 32).to_bytes(32, "big").hex()
            + len(pb).to_bytes(32, "big").hex()
            + pb.hex() + "00" * ((32 - len(pb) % 32) % 32))
    r = _call(SR, data)
    if not r or len(r) < 2 + 320:
        return None, 0
    hx = r[2:]
    return "0x" + hx[128:192], int(hx[256:320], 16)


def check_chain():
    """Every path in the manifest, compared with what the chain declares for it."""
    m = json.load(open(MANIFEST))
    bad = []
    for path, want in sorted(m["files"].items()):
        got, _ = file_info(path)
        if got != want["sha256"]:
            bad.append((path, want["sha256"], got))
    for path, w, g in bad:
        print(f"  {path}\n    manifest {w}\n    chain    {g}")
    if bad:
        sys.exit(f"{len(bad)} of {len(m['files'])} published files do not match the manifest")
    print(f"all {len(m['files'])} files on chain match deweb.json "
          f"({m['totalBytes']:,} bytes at {m['name']})")


if __name__ == "__main__":
    if "--chain" in sys.argv:
        check_chain()
        raise SystemExit(0)
    m = build()
    if "--check" in sys.argv:
        old = json.load(open(MANIFEST))
        if old.get("files") != m["files"]:
            a, b = set(old.get("files", {})), set(m["files"])
            for p in sorted(a - b):
                print(f"  only in manifest: {p}")
            for p in sorted(b - a):
                print(f"  only in build:    {p}")
            for p in sorted(a & b):
                if old["files"][p] != m["files"][p]:
                    print(f"  differs:          {p}")
            sys.exit("deweb.json does not match web/out/")
        print(f"deweb.json matches the build: {m['totalFiles']} files, {m['totalBytes']:,} bytes")
    else:
        json.dump(m, open(MANIFEST, "w"), indent=1)
        print(f"wrote deweb.json: {m['totalFiles']} files, {m['totalBytes']:,} bytes")
