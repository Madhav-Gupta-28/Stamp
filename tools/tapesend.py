#!/usr/bin/env python3
"""Stamp settlement receipts over TapeSend (TAP-10 Part III).

When an instrument settles, the person who wrote the circuit has no way of knowing. They are
paid the author fee by the vault, with no agreement and no invoice -- which is the point -- but
the payment arrives silently. TapeSend is the ecosystem's own answer: a circuit's ERC-6551
container is a messaging endpoint, so a settlement can be posted to the author's inbox on chain,
by anyone, with no server in between.

    check                         is the hub acceptable to a conformant client? (TAP-10 section 13.8)
    endpoint <processor> <id>     resolve a circuit to its endpoint ID        (section 12.1)
    notify --series <address>     build the receipt and print the command to send it

Read-only. `notify` never signs: it prints a `cast send` for a human to run, exactly as
`termsheet.py publish` does.

    THE RESULT TODAY IS A REFUSAL, AND IT IS THE CORRECT ONE.

TAP-10 section 13.8 says a client accepts the hub only when its ERC-1967 implementation slot holds
the address the TAP lists as Current for that chain, and that if the hub is not accepted the
client MUST NOT send. On X Layer the slot holds 0xf6b86f44...9261; TAP-10 lists
0xdCC57797...F9C6. Read back from three independent endpoints on 2026-11-23. So this tool
implements the whole path -- endpoint IDs, the payload header, the content object, the
authorisation preconditions -- and then stops at the gate the specification puts there, reporting
`hub-changed`.

That divergence is the same shape as the one in ARCHITECTURE.md section 3.8, where TapeOut's own
DeWEB hub hard-coded a processor code hash that a recompile invalidated: a documented constant
and a deployed reality drifting apart. See section 16.34.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import urllib.request

RPC = os.environ.get("XLAYER_RPC", "https://rpc.xlayer.tech")
CHAIN_ID = 196

# TAP-10, Deployments. Verified live; see ARCHITECTURE.md section 3.23.
HUB = "0xe61A9C7213a6Aa616C246a2B569e555B417b25ee"
HUB_IMPL_SLOT = "0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc"
HUB_CURRENT_XLAYER = "0xdcc57797089ebd9f26e686379a4323f353a3f9c6"  # what TAP-10 lists
HUB_BOOT = "0xc0d28ca8689248b0bed26cc0aa328cf16aa4401e"
HUB_OWNER = "0x571d447f4f24688ec35ccf07f1d6993655f6af15"
CONTAINER_OPENER = "0x536adD8F30f03b69f6fbF29d425A816A0dC50106"
TAPEOUT_FACTORY = "0x1f09DAeFA827f02CBb40967cc91b259763760761"

# TAP-10 section 13.5
MAX_PAYLOAD = 16_000

# TAP-10 section 15.1
MAGIC = b"TS"
VERSION = 0x02
KIND_PUBLIC = 0x00


# --------------------------------------------------------------------------- chain access


def rpc(method: str, params: list) -> object:
    body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode()
    req = urllib.request.Request(
        RPC, data=body, headers={"content-type": "application/json", "user-agent": "stamp-verify/1"}
    )
    out = json.load(urllib.request.urlopen(req, timeout=40))
    if "error" in out:
        raise RuntimeError(f"{method} failed: {out['error']}")
    return out["result"]


def selector(signature: str) -> str:
    """keccak256 of a signature, truncated to 4 bytes.

    Python has no keccak in the standard library and X Layer's public nodes answer `web3_sha3`
    with HTTP 403, so the selectors are listed rather than derived. Each is checked against
    `cast sig` by tools/selectors.sh, which fails on any divergence -- a wrong selector does not
    error, it silently reads a different field.
    """
    table = {
        "isSealed()": "0x631f9852",
        "owner()": "0x8da5cb5b",
        "accountOf(address,uint256)": "0x0c1905e5",
        "isOpened(address,uint256)": "0x8b508494",
        "ownerOf(uint256)": "0x6352211e",
        "processor()": "0xce1b1d43",
        "circuitId()": "0x030c9d5c",
        "w()": "0x205c9cc7",
        "phase()": "0xb1c9fe6e",
        "authorFeeBps()": "0x0581555f",
        "FEE()": "0xc57981b5",
        "send(address,uint256,bytes32,bytes32,bytes)": "0xa181b579",
    }
    if signature not in table:
        raise KeyError(signature)
    return table[signature]


def eth_call(to: str, data: str) -> bytes:
    return bytes.fromhex(rpc("eth_call", [{"to": to, "data": data}, "latest"])[2:])


def get_storage(addr: str, slot: str) -> str:
    return rpc("eth_getStorageAt", [addr, slot, "latest"])


def word_addr(b: bytes, i: int = 0) -> str:
    return "0x" + b[i * 32 + 12 : (i + 1) * 32].hex()


# --------------------------------------------------------------------------- TAP-10 pieces


def endpoint_id(chain_id: int, container: str) -> str:
    """TAP-10 section 12.1:  uint32(0) || uint64(chainId) || container   (32 bytes)."""
    c = container.lower().replace("0x", "")
    if len(c) != 40 or int(c, 16) == 0:
        raise ValueError("the container address must be a non-zero 20-byte address")
    if chain_id == 0 or chain_id > (2**53 - 1):
        raise ValueError("chainId must be non-zero and below 2**53")
    return "0x" + (0).to_bytes(4, "big").hex() + chain_id.to_bytes(8, "big").hex() + c


def payload_public(content: dict) -> bytes:
    """TAP-10 sections 15.1 and 15.2: the 4-byte header, then the content object in the clear."""
    body = json.dumps(content, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
    out = MAGIC + bytes([VERSION, KIND_PUBLIC]) + body
    if len(out) > MAX_PAYLOAD:
        raise ValueError(f"payload is {len(out)} bytes, over TAP-10's {MAX_PAYLOAD}")
    return out


def container_of(processor: str, circuit_id: int) -> str:
    data = selector("accountOf(address,uint256)") + processor[2:].lower().rjust(64, "0") + f"{circuit_id:064x}"
    return word_addr(eth_call(CONTAINER_OPENER, data))


def is_opened(processor: str, circuit_id: int) -> bool:
    data = selector("isOpened(address,uint256)") + processor[2:].lower().rjust(64, "0") + f"{circuit_id:064x}"
    return int.from_bytes(eth_call(CONTAINER_OPENER, data), "big") != 0


def owner_of(processor: str, circuit_id: int) -> str:
    return word_addr(eth_call(processor, selector("ownerOf(uint256)") + f"{circuit_id:064x}"))


# --------------------------------------------------------------------------- section 13.8


def hub_status() -> dict:
    """TAP-10 section 13.8, in full. Fail-closed: anything unexpected is a refusal."""
    impl = "0x" + get_storage(HUB, HUB_IMPL_SLOT)[-40:]
    sealed = int.from_bytes(eth_call(HUB, selector("isSealed()")), "big") != 0
    owner = word_addr(eth_call(HUB, selector("owner()")))

    if impl == HUB_CURRENT_XLAYER:
        accepted, code = True, "ok"
    elif impl == HUB_BOOT:
        accepted, code = False, "hub-boot"
    else:
        accepted, code = False, "hub-changed"

    return {
        "implementation": impl,
        "tap10_current": HUB_CURRENT_XLAYER,
        "accepted": accepted,
        "status": code,
        "isSealed": sealed,
        "owner": owner,
        "ownerIsTapExpected": owner == HUB_OWNER,
        # The seal is "in effect" only when both hold -- section 13.8.
        "sealInEffect": sealed and int(owner, 16) == 0,
    }


def cmd_check(_args) -> int:
    h = hub_status()
    print(f"hub            {HUB}")
    print(f"implementation {h['implementation']}")
    print(f"TAP-10 Current {h['tap10_current']}")
    print(f"isSealed()     {str(h['isSealed']).lower()}")
    print(f"owner()        {h['owner']}" + ("" if h["ownerIsTapExpected"] else "   <- not the owner TAP-10 lists"))
    print(f"seal in effect {str(h['sealInEffect']).lower()}")
    print()
    if h["accepted"]:
        print("[ok] the hub is accepted; a conformant client may send")
        return 0
    print(f"[refuse] status `{h['status']}` -- TAP-10 section 13.8: a client MUST NOT send")
    print()
    print("  The proxy points at an implementation the TAP does not list for X Layer. Either the")
    print("  hub was upgraded after the TAP's 2026-09-27 reads and the Deployments table is")
    print("  behind, or it was changed by someone else. From outside, those are the same reading,")
    print("  which is exactly why the rule is fail-closed. ARCHITECTURE.md section 16.34.")
    return 0  # reporting a refusal correctly is a success for this tool


def cmd_endpoint(args) -> int:
    container = container_of(args.processor, args.circuit)
    print(f"processor   {args.processor}")
    print(f"circuit     #{args.circuit}")
    print(f"holder      {owner_of(args.processor, args.circuit)}")
    print(f"container   {container}")
    print(f"opened      {str(is_opened(args.processor, args.circuit)).lower()}")
    print(f"endpoint    {endpoint_id(CHAIN_ID, container)}")
    return 0


def cmd_notify(args) -> int:
    series = args.series
    processor = word_addr(eth_call(series, selector("processor()")))
    circuit_id = int.from_bytes(eth_call(series, selector("circuitId()")), "big")
    w = int.from_bytes(eth_call(series, selector("w()")), "big")
    settled = int.from_bytes(eth_call(series, selector("phase()")), "big") == 1
    fee_bps = int.from_bytes(eth_call(series, selector("authorFeeBps()")), "big")

    # A settlement receipt for an instrument that has not settled is a false statement, and the
    # hub would carry it to a stranger's inbox verbatim. Nothing downstream would catch it: the
    # payload is opaque bytes to the hub, `w()` reads 0 on an open series, and the body would
    # assert a settlement that did not happen. Refuse before the content object is built, so the
    # tool cannot emit one even for display.
    if not settled:
        print(f"series        {series}")
        print(f"circuit       #{circuit_id} on {processor}")
        print()
        print("[refuse] this series has not settled, so there is no settlement to report.")
        print()
        print("  `phase()` reads 0 (Open). A receipt built now would say \"An instrument settled")
        print("  against your circuit\" with a weight of zero, to somebody who never agreed to")
        print("  hear from us. No payload is printed, because a payload that says that should")
        print("  not exist. Run this against a settled series -- series 1 or 2 in EVIDENCE.md.")
        return 0

    author = owner_of(processor, circuit_id)
    to_container = container_of(processor, circuit_id)
    to_endpoint = endpoint_id(CHAIN_ID, to_container)

    # The sender is a circuit WE hold. Its container must be opened -- the hub enforces it,
    # TAP-10 section 12.2: "Only the sender must be opened".
    from_processor = args.from_processor
    from_circuit = args.from_circuit
    from_container = container_of(from_processor, from_circuit)
    from_opened = is_opened(from_processor, from_circuit)

    content = {
        "v": 1,
        "kind": "message",
        "subject": f"Stamp settlement · circuit #{circuit_id}",
        "body": (
            f"An instrument settled against your circuit.\n\n"
            f"series      {series}\n"
            f"processor   {processor}\n"
            f"circuit     #{circuit_id}\n"
            f"weight w    {w / 10**18:.18f}\n"
            f"author fee  {fee_bps} bp of each deposit, paid to whoever holds the circuit\n\n"
            f"You were not asked and did not have to agree. The vault pins your circuit's netlist "
            f"at registration and refuses to settle if it changes, so nothing about your circuit "
            f"was trusted and nothing about it can be altered by us.\n\n"
            f"https://stamp-xlayer.vercel.app"
        ),
    }
    pl = payload_public(content)
    # TAP-10 leaves `ref` to the sender; it threads replies. The series address is the thread,
    # and left-padded it is legible in a log rather than being an opaque hash.
    ref = "0x" + series[2:].lower().rjust(64, "0")

    print(f"series        {series}  ({'settled' if settled else 'open'})")
    print(f"circuit       #{circuit_id} on {processor}")
    print(f"author        {author}")
    print(f"recipient     {to_container}")
    print(f"  endpoint    {to_endpoint}")
    print(f"sender        circuit #{from_circuit} on {from_processor}")
    print(f"  container   {from_container}")
    print(f"  opened      {str(from_opened).lower()}")
    print(f"payload       {len(pl)} bytes, kind 0x00 (public), version 0x02")
    print()

    h = hub_status()
    problems = []
    if not h["accepted"]:
        problems.append(f"the hub is `{h['status']}`: slot holds {h['implementation']}, "
                        f"TAP-10 lists {h['tap10_current']} (section 13.8 -- MUST NOT send)")
    if not from_opened:
        problems.append(f"the sender's container is not opened; `open()` costs "
                        f"{int.from_bytes(eth_call(CONTAINER_OPENER, selector('FEE()')), 'big')} wei, once")

    if problems:
        print("[refuse] this message will not be sent:")
        for p in problems:
            print(f"  - {p}")
        print()
        print("Nothing above is a reason to fake it. The command the send would be, for the record:")
        print()

    print(f'cast send {HUB} \\')
    print(f'  "send(address,uint256,bytes32,bytes32,bytes)" \\')
    print(f"  {from_processor} {from_circuit} \\")
    print(f"  {to_endpoint} \\")
    print(f"  {ref} \\")
    print(f"  0x{pl.hex()} \\")
    print("  --rpc-url $XLAYER_RPC --account <your-account>")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)

    sub.add_parser("check", help="is the hub acceptable? (TAP-10 section 13.8)")

    e = sub.add_parser("endpoint", help="resolve a circuit to its endpoint ID")
    e.add_argument("processor")
    e.add_argument("circuit", type=int)

    n = sub.add_parser("notify", help="build a settlement receipt for the circuit's author")
    n.add_argument("--series", required=True)
    n.add_argument("--from-processor", default="0xCc42b53B967F341534F285010F4ffF67107B958a",
                   help="a processor whose circuit we hold, used as the sending endpoint")
    n.add_argument("--from-circuit", type=int, default=2)

    args = ap.parse_args()
    return {"check": cmd_check, "endpoint": cmd_endpoint, "notify": cmd_notify}[args.cmd](args)


if __name__ == "__main__":
    sys.exit(main())
