#!/usr/bin/env python3
"""Is a TapeOut processor still buyable on X Layer, and at what price?

ARCHITECTURE.md section 3.18 once claimed it was not, on the evidence of a transfer scan that
silently reported zero because the RPC refused the range (section 16.30). This script makes the
opposite claim checkable, and it is written so that a failure cannot look like an answer:

  * every RPC call is retried, and a call that never returns a result raises rather than
    defaulting to zero or to empty;
  * the claim is proved by *simulating the actual swap* through the router with eth_call, not by
    counting transfers -- an absence of transfers was never evidence of an absence of liquidity.

Exit 0 and print the price if 0.10 BEM (the createCPU fee) is buyable for OKB.
"""

import json
import sys
import time
import urllib.request

RPC = sys.argv[1] if len(sys.argv) > 1 else "https://xlayerrpc.okx.com"

BEM = "0x60e62efa9405d6873c5deabd4e6cc91c25363952"
WOKB = "0xe538905cf8410324e03a5a23c1c177a474d59b2b"
POOL = "0x2ccf8aa17f5df9fb5d51c9de12135a913ff29f7a"  # Uniswap v3, 1% fee
ROUTER = "0x4f0c28f5926afda16bf2506d5d9e57ea190f9bca"  # its SwapRouter02
CPU_FEE_BEM = 10_000_000  # 0.10 BEM, 8 decimals
PROBE_OKB = 17_200_000_000_000_000  # 0.0172 OKB, what the live purchase spent


def rpc(method, params):
    """Call, retried. Raises if the node never answers -- never returns a placeholder."""
    last = None
    for attempt in range(5):
        try:
            req = urllib.request.Request(
                RPC,
                data=json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode(),
                headers={"content-type": "application/json", "user-agent": "stamp-verify/1"},
            )
            with urllib.request.urlopen(req, timeout=45) as f:
                out = json.load(f)
            if "result" in out:
                return out["result"]
            last = out.get("error")
        except Exception as exc:  # noqa: BLE001 -- any transport failure is retryable
            last = exc
        time.sleep(1 + attempt)
    raise RuntimeError(f"{method} never returned a result: {last}")


def balance_of(token, who):
    data = "0x70a08231" + who[2:].rjust(64, "0")
    return int(rpc("eth_call", [{"to": token, "data": data}, "latest"]), 16)


def quote(amount_in):
    """exactInputSingle(WOKB -> BEM, 1% fee), simulated with the router's own code."""
    args = "".join(
        [
            WOKB[2:].rjust(64, "0"),
            BEM[2:].rjust(64, "0"),
            format(10000, "064x"),
            WOKB[2:].rjust(64, "0"),  # recipient is irrelevant to a simulation
            format(amount_in, "064x"),
            format(0, "064x"),
            format(0, "064x"),
        ]
    )
    out = rpc(
        "eth_call",
        [{"to": ROUTER, "data": "0x04e45aaf" + args, "value": hex(amount_in), "from": WOKB}, "latest"],
    )
    return int(out, 16)


pool_bem = balance_of(BEM, POOL)
pool_wokb = balance_of(WOKB, POOL)
out = quote(PROBE_OKB)

if out == 0:
    sys.exit("the router quoted zero BEM: the route is gone, not merely thin")
if out < CPU_FEE_BEM:
    sys.exit(f"{PROBE_OKB / 1e18:.4f} OKB now buys only {out / 1e8:.4f} BEM, under the 0.10 createCPU fee")

price = PROBE_OKB / 1e18 / (out / 1e8)
print(
    f"pool holds {pool_bem / 1e8:,.0f} BEM / {pool_wokb / 1e18:,.0f} WOKB; "
    f"{PROBE_OKB / 1e18:.4f} OKB buys {out / 1e8:.4f} BEM "
    f"({price:.4f} OKB each, so a processor costs {price * 0.10:.4f} OKB)"
)
