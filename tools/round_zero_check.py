"""ARCHITECTURE.md section 3.14: a Chainlink round that does not exist answers with a zero price.

This is the trap `Observation.read` exists to close. `getRoundData` for a round past the latest
one does **not** revert on X Layer: it returns a well-formed 160-byte answer whose price and
timestamps are zero, so a settler that only checks the success flag reads a price of 0 and
settles against it. Checked rather than remembered, because the day it starts reverting instead,
our rejection logic changes meaning.

Two behaviours, and the distinction is the whole point:

  * a round **past the latest, within an existing phase** -> succeeds, `answer == 0`,
    `startedAt == 0`, `updatedAt == 0`, and `roundId`/`answeredInRound` **echoed back**. It is
    not "160 bytes of zero", which is what this section used to claim; the id words carry the
    request. `Observation` refuses it on `updatedAt == 0`, which is the field that matters.
  * a round in a **phase that does not exist** -> reverts. `Observation` reports that as
    `CallFailed`.

Both paths are refused, by different checks, and this probe asserts both still behave as the
library assumes.

A note on the round id, which cost a bug in verify.sh itself: Chainlink proxies return a
**phase-encoded** id, `(phase << 64) | aggregatorRoundId`. The live BTC/USD id is
18,446,744,073,709,567,767 = phase 1, round 16,151. It does not fit a signed 64-bit integer, so
shell arithmetic silently truncates it and the probe asks for a nonsense round. The increment
has to be applied to the low 64 bits with the phase preserved.

Stamp itself never does arithmetic on a round id -- the settler names one and `Observation`
passes it straight to `getRoundData` -- so this is a hazard for tooling, not for the vault.
"""

import json
import os
import sys
import urllib.request

RPC = os.environ.get("XLAYER_RPC", "https://rpc.xlayer.tech")
FEED = sys.argv[1] if len(sys.argv) > 1 else "0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4"
AHEAD = 5

LATEST_ROUND_DATA = "0xfeaf968c"  # latestRoundData()
GET_ROUND_DATA = "0x9a6fc8f5"  # getRoundData(uint80)


def call(data):
    body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": "eth_call",
                       "params": [{"to": FEED, "data": data}, "latest"]}).encode()
    req = urllib.request.Request(RPC, data=body, headers={"content-type": "application/json", "user-agent": "stamp-verify/1"})
    out = json.load(urllib.request.urlopen(req, timeout=40))
    return out.get("result"), (out.get("error") or {}).get("message")


res, err = call(LATEST_ROUND_DATA)
if not res:
    print(f"latestRoundData failed: {err}")
    sys.exit(1)

round_id = int(res[2:66], 16)
phase, agg = round_id >> 64, round_id & ((1 << 64) - 1)
future = (phase << 64) | (agg + AHEAD)

# 1. a round past the latest, in this phase: succeeds with a zero price
res, err = call(GET_ROUND_DATA + hex(future)[2:].rjust(64, "0"))
if res is None:
    print(f"getRoundData(phase {phase}, round {agg + AHEAD}) REVERTED ({err}); section 3.14 "
          f"says it succeeds with a zero price, and Observation's refusal depends on that")
    sys.exit(1)

body = res[2:]
if len(body) != 320:
    print(f"getRoundData returned {len(body) // 2} bytes, expected 160")
    sys.exit(1)

w = [int(body[i * 64:(i + 1) * 64], 16) for i in range(5)]
mask = (1 << 64) - 1
if w[1] != 0 or w[2] != 0 or w[3] != 0:
    print(f"a round that should not exist carried data: answer={w[1]} "
          f"startedAt={w[2]} updatedAt={w[3]}")
    sys.exit(1)
if (w[0] & mask) != agg + AHEAD:
    print(f"expected the round id to be echoed back as {agg + AHEAD}, got {w[0] & mask}")
    sys.exit(1)

# 2. a phase that does not exist: reverts, which Observation reports as CallFailed
res2, _ = call(GET_ROUND_DATA + hex((99 << 64) | 1)[2:].rjust(64, "0"))
if res2 is not None:
    print(f"a nonexistent phase answered instead of reverting: 0x{res2[2:66]}")
    sys.exit(1)

print(f"phase {phase}, latest round {agg}: round {agg + AHEAD} succeeds with "
      f"answer=0 updatedAt=0 and its id echoed; a nonexistent phase reverts")
