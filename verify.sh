#!/usr/bin/env bash
#
# Re-check every claim this project makes, and exit non-zero on any divergence.
#
# ARCHITECTURE.md section 12.4: "A specification whose facts cannot be re-checked by its reader
# is a story. This one can be, in one command." This is that command.
#
#   ./verify.sh              local proofs + every pinned chain fact        (~2 min)
#   ./verify.sh --offline    local proofs only, no RPC                     (~90 s)
#   ./verify.sh --full       adds the every-processor census and TAP-02 conformance (~8 min)
#
# Two kinds of check live here and the difference matters:
#
#   LOCAL    things this repository proves about itself -- that the contracts fit the EVM, that
#            the suite passes, that every circuit computes what it claims on *every* input, and
#            that the committed netlists are the bytes the compiler still produces.
#
#   CHAIN    things the specification asserts about X Layer mainnet. These are the claims a
#            reader cannot check by reading, and the ones that would quietly rot: an address
#            that changes, a beacon that regains an owner, a feed that stops answering.
#
# Requires: foundry (forge, cast), python3. RPC override: XLAYER_RPC.

set -uo pipefail
cd "$(dirname "$0")"

RPC="${XLAYER_RPC:-https://xlayerrpc.okx.com}"
# The python tools read XLAYER_RPC themselves, so export it: otherwise the census and the
# conformance suite silently talk to a different endpoint than every check above them.
export XLAYER_RPC="$RPC"
MODE="${1:-}"
FAIL=0
CHECKS=0

bold() { printf '\033[1m%s\033[0m\n' "$1"; }
ok()   { CHECKS=$((CHECKS+1)); printf '  \033[32m[ok]\033[0m %s\n' "$1"; }
bad()  { CHECKS=$((CHECKS+1)); FAIL=$((FAIL+1)); printf '  \033[31m[FAIL]\033[0m %s\n' "$1"; }
note() { printf '       %s\n' "$1"; }

# assert <description> <expected> <actual>
assert() {
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 -- expected '$2', got '$3'"; fi
}

# A dropped packet is not a divergence. A checker that reports a transient RPC failure as a
# broken claim is a checker people stop running -- and this one did exactly that twice while it
# was being written, once on `chainId` and once on USDC's code size, both of which were fine.
# Every chain read now gets three attempts before it counts as a disagreement.
rpc_retry() {
  local i out
  for i in 1 2 3; do
    out=$("$@" 2>/dev/null)
    if [ -n "$out" ]; then
      printf '%s' "$out"
      return 0
    fi
    sleep 2
  done
  return 1
}

# call <address> <signature> [args...]
call() {
  local to="$1" sig="$2"
  shift 2
  rpc_retry cast call "$to" "$sig" "$@" --rpc-url "$RPC" | tr -d '\n'
}
codesize() { rpc_retry cast codesize "$1" --rpc-url "$RPC" | tr -d '\n'; }

# =============================================================================== local

bold "LOCAL -- what this repository proves about itself"

if out=$(forge build --force 2>&1); then
  warns=$(printf '%s' "$out" | grep -cE '^(Warning|Error)' || true)
  assert "forge build reports no compiler warnings" "0" "$warns"
  # This counted only capitalised `Warning`/`Error`, so it said "no warnings" while forge's own
  # linter was reporting dozens. The lints are style and typecast advisories rather than
  # divergences from this document, so they are reported rather than enforced -- but they are
  # reported, because a check that overstates what it checked is the problem this script exists
  # to avoid.
  lints=$(printf '%s' "$out" | grep -c '^warning\[' || true)
  note "forge lint: $lints advisories (not enforced; $(printf '%s' "$out" | grep -oE '^ *--> src/[^:]+' | wc -l | tr -d ' ') in src/)"
else
  bad "forge build failed"; printf '%s\n' "$out" | tail -5
fi

# EIP-170 (24,576 runtime) and EIP-3860 (49,152 initcode), for every contract we deploy
if sizes=$(forge build --sizes --json 2>/dev/null); then
  read -r over < <(printf '%s' "$sizes" | python3 -I tools/sizes_check.py)
  tight=$(printf '%s' "$sizes" | python3 -I tools/sizes_check.py | tail -1)
  if [ -z "$over" ]; then
    ok "every contract is inside EIP-170 (24,576) and EIP-3860 (49,152)"
    note "tightest margin: ${tight%%|*}, ${tight##*|} bytes -- it embeds StampSeries' creation code"
  else
    bad "a contract exceeds an EVM size limit: ${over//|/, }"
  fi
else
  bad "forge build --sizes failed"
fi

if out=$(forge test 2>&1); then
  n=$(printf '%s' "$out" | grep -oE '[0-9]+ tests passed' | tail -1)
  ok "the whole suite passes (${n:-unknown})"
else
  bad "forge test failed"
  printf '%s\n' "$out" | grep -E '^\[FAIL' | head -5
fi

# Every circuit, on every input it can be given. This is the step that replaces an audit.
if out=$(python3 -I tools/compile_instruments.py selfcheck --bits 12 2>&1); then
  if printf '%s' "$out" | grep -q '^\[ok\] every circuit verified exhaustively'; then
    caught=$(printf '%s' "$out" | grep -c 'caught' || true)
    ok "every circuit verified exhaustively over a range of widths and parameters"
    [ "$caught" -ge 1 ] && note "and the verifier still catches the msb_first comparator bug it was fooled by once"
  else
    bad "compiler selfcheck reported a failure"; printf '%s\n' "$out" | tail -4
  fi
else
  bad "compiler selfcheck did not run"
fi

# The committed netlists must still be what the compiler produces, byte for byte.
verify_circuit() {
  if out=$(python3 -I tools/compile_instruments.py verify "$@" 2>&1); then
    if printf '%s' "$out" | grep -q '^\[ok\] the netlist computes'; then
      n=$(printf '%s' "$out" | grep -oE '[0-9,]+/[0-9,]+ inputs' | head -1)
      # A circuit too wide to enumerate reports a sample instead; say which it was.
      [ -z "$n" ] && n="$(printf '%s' "$out" | grep -oE '[0-9,]+/[0-9,]+ agree' | head -1) sampled through TAP-02's evaluator"
      ok "$* -- $n, and the committed bytes are unchanged"
    else
      bad "$* diverged"; printf '%s\n' "$out" | tail -4
    fi
  else
    bad "$* did not run"
  fi
}
verify_circuit --circuit collar  --strike 22000   --bits 24
verify_circuit --circuit collar  --strike 5000000 --bits 24 --fixture collar_btc_vectors.json
verify_circuit --circuit digital --strike 5000000 --bits 24
verify_circuit --circuit digital --strike 10000000 --bits 24 --fixture digital_otm_vectors.json
verify_circuit --circuit minof2  --half 12
verify_circuit --circuit cmp     --half 12
verify_circuit --circuit mux     --half 12
verify_circuit --circuit barrier --bits 17 --points 4 --barrier 45000  --strike 50000 --fixture barrier_alive_vectors.json
verify_circuit --circuit barrier --bits 17 --points 4 --barrier 62700  --strike 50000 --fixture barrier_ko_vectors.json

# The specification's own cross-references.
read -r total broken rest < <(python3 -I tools/links_check.py ARCHITECTURE.md)
assert "all $total internal links in ARCHITECTURE.md resolve" "0" "$broken"

if out=$(bash tools/selectors.sh 2>&1); then
  ok "every selector tools/termsheet.py hard-codes matches cast sig"
else
  bad "a hard-coded selector is wrong"; printf '%s\n' "$out" | tail -4
fi

if [ "$MODE" = "--offline" ]; then
  bold "SKIPPED -- chain checks (--offline)"
  printf '\n%s\n' "$CHECKS checks, $FAIL failed."
  exit $(( FAIL > 0 ))
fi

# =============================================================================== chain

bold "CHAIN -- every fact ARCHITECTURE.md section 3 and section 17 assert about X Layer"

assert "chain id is 196" "196" "$(rpc_retry cast chain-id --rpc-url "$RPC")"
assert "block gas limit is 210,000,000" "210000000" "$(rpc_retry cast block latest --field gasLimit --rpc-url "$RPC")"

# Section 3.2: the interpreter is immutable, because both beacons renounced ownership.
assert "circuit beacon has no owner" \
  "0x0000000000000000000000000000000000000000" \
  "$(call 0xf70d1ed4f62CF3780157B0b421b7E2F45bD0991C 'owner()(address)')"
assert "circuit beacon still points at the frozen interpreter" \
  "0x977f217887E085D298Cb3819cDAD5A0ee35F29B2" \
  "$(call 0xf70d1ed4f62CF3780157B0b421b7E2F45bD0991C 'implementation()(address)')"
assert "transistor beacon has no owner" \
  "0x0000000000000000000000000000000000000000" \
  "$(call 0x1059ad62cabb6a6925bb65aa617300556c60a51b 'owner()(address)')"
assert "transistor beacon still points at its frozen implementation" \
  "0x265bf10faB9ddEC0eE0A649C6B9DB845f1b9a06b" \
  "$(call 0x1059ad62cabb6a6925bb65aa617300556c60a51b 'implementation()(address)')"

# Section 14 item 6: the factory is unsealed, which is why pinning is per instrument.
assert "the TapeOut factory is still unsealed (so pinning is per instrument)" \
  "false" "$(call 0x1f09DAeFA827f02CBb40967cc91b259763760761 'isSealed()(bool)')"

cpus=$(call 0x1f09DAeFA827f02CBb40967cc91b259763760761 'cpuCount()(uint256)')
cpus=${cpus%% *}
if [ "${cpus:-0}" -ge 430 ] 2>/dev/null; then
  ok "the factory reports $cpus processors (section 3.3 enumerated 430 at block 76,251,727)"
  note "one of them, #436, is Stamp's own (section 3.19)"
else
  bad "cpuCount() is ${cpus:-unreadable}, below the 430 section 3.3 enumerated"
fi

# Section 17: every address in the table is still a live contract.
for pair in \
  "TapeOut factory:0x1f09DAeFA827f02CBb40967cc91b259763760761" \
  "circuit beacon:0xf70d1ed4f62CF3780157B0b421b7E2F45bD0991C" \
  "circuit implementation:0x977f217887E085D298Cb3819cDAD5A0ee35F29B2" \
  "transistor beacon:0x1059ad62cabb6a6925bb65aa617300556c60a51b" \
  "circuit market:0xd89f358c48a7B632c9845af2a02A32eB90DD75DB" \
  "container opener:0x536adD8F30f03b69f6fbF29d425A816A0dC50106" \
  "ERC-6551 registry:0x000000006551c19487814612e58FE06813775758" \
  "DeWEB hub:0xe61A9C7213a6Aa616C246a2B569e555B417b25ee" \
  "Cerebr processor:0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF" \
  "Data Streams verifier proxy:0xcE73c8ad08CBDEaCa6078BF0627C8fe0a9a536E7" \
  "BTC/USD push feed:0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4" \
  "NVDAx:0xc845b2894dBddd03858fd2D643B4eF725fE0849d" \
  "USDC:0x74b7F16337b8972027F6196A17a631aC6dE26d22" \
  "WBTC:0xEA034fb02eB1808C2cc3adbC15f447B93CbE08e1" \
  "BEM:0x60e62Efa9405d6873C5deaBD4E6CC91c25363952" \
  "Uniswap v4 PoolManager:0x360E68faCcca8cA495c1B759Fd9EEe466db9FB32" ; do
  name="${pair%%:*}"; addr="${pair##*:}"
  size=$(codesize "$addr")
  if [ "${size:-0}" -gt 0 ] 2>/dev/null; then ok "$name is live ($size bytes)"; else bad "$name has no code at $addr"; fi
done

# Section 3.9: the Data Streams verifier is free and permissionless.
assert "the Data Streams verifier has no access controller (it is open to anyone)" \
  "0x0000000000000000000000000000000000000000" \
  "$(call 0xcE73c8ad08CBDEaCa6078BF0627C8fe0a9a536E7 's_accessController()(address)')"

# Section 3.10 / the reference instrument's collateral.
assert "WBTC reports 8 decimals (the non-18 path the rehearsal uses)" \
  "8" "$(call 0xEA034fb02eB1808C2cc3adbC15f447B93CbE08e1 'decimals()(uint8)')"

feed=0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4
assert "the BTC/USD feed still describes itself as BTC / USD" \
  '"BTC / USD"' "$(call $feed 'description()(string)')"
assert "the BTC/USD feed reports 8 decimals" "8" "$(call $feed 'decimals()(uint8)')"

# Section 3.14: a round that does not exist answers with a zero price instead of reverting, and
# a round in a nonexistent phase reverts. Observation refuses both, by different checks, so both
# are probed rather than remembered. The round id is phase-encoded and does not fit a signed
# 64-bit integer, which is why this is python and not shell arithmetic.
if out=$(python3 -I tools/round_zero_check.py "$feed" 2>&1); then
  ok "a nonexistent Chainlink round answers with a zero price and does not revert (section 3.14)"
  note "$out"
else
  bad "section 3.14 no longer holds: $out"
fi

# Section 3.18 / 16.30: a processor is still buyable for OKB. Proved by simulating the swap
# through the router, because counting transfers is what got this wrong the first time.
if out=$(python3 -I tools/bem_route_check.py "$RPC" 2>&1); then
  ok "a TapeOut processor is still buyable for OKB on X Layer (section 3.18)"
  note "$out"
else
  bad "the BEM route no longer holds: $out"
fi

# Section 3.19: our own processor, and our own circuit on it. The claim is not that the
# processor exists -- it is that X Layer's frozen interpreter computes min(x, 22,000) from the
# netlist tools/compile_instruments.py emitted. So the probes are asked of the chain, not
# remembered from the fork suite.
stamp_cpu=0xCc42b53B967F341534F285010F4ffF67107B958a
assert "the Stamp processor is registered as a CPU by TapeOut's own factory (section 3.19)" \
  "true" "$(call 0x1f09DAeFA827f02CBb40967cc91b259763760761 'isCPU(address)(bool)' $stamp_cpu)"
assert "its transistor token charges nothing per unit (mintPrice is ours, and is zero)" \
  "0" "$(call 0x168B2f9Bd80444b85783202455EFb54C7D80feD6 'mintPrice()(uint256)')"
# `call` strips newlines, which would run the four fields together, so this one reads the
# tuple itself and spaces the fields.
assert "circuit 1 is combinational with the 112 gates the compiler emitted" \
  "24 24 0 112" \
  "$(rpc_retry cast call $stamp_cpu 'circuitInfo(uint256)(uint256,uint256,uint256,uint256)' 1 --rpc-url "$RPC" | tr '\n' ' ' | sed 's/  *$//')"

# Section 3.21: the component library. The claim is economic, so the numbers that matter are
# the gate counts -- 385 reported for a circuit with no gates of its own is what stops
# composition being used to understate the size of a payoff.
assert "cmp24 is circuit 3 (48 in, 1 out, 312 gates)" "48 1 0 312" \
  "$(rpc_retry cast call $stamp_cpu 'circuitInfo(uint256)(uint256,uint256,uint256,uint256)' 3 --rpc-url "$RPC" | tr '\n' ' ' | sed 's/  *$//')"
assert "mux24 is circuit 4 (49 in, 24 out, 73 gates)" "49 24 0 73" \
  "$(rpc_retry cast call $stamp_cpu 'circuitInfo(uint256)(uint256,uint256,uint256,uint256)' 4 --rpc-url "$RPC" | tr '\n' ' ' | sed 's/  *$//')"
assert "circuit 5 is composed from them and reports the RESOLVED 385 gates, not 0" "48 24 0 385" \
  "$(rpc_retry cast call $stamp_cpu 'circuitInfo(uint256)(uint256,uint256,uint256,uint256)' 5 --rpc-url "$RPC" | tr '\n' ' ' | sed 's/  *$//')"

stamp_probes_ok=1
for probe in 0:0 1:1 21999:21999 22000:22000 22001:22000 19000:19000 16777215:22000 ; do
  x="${probe%%:*}"; want="${probe##*:}"
  inp=$(python3 -I -c "import sys;x=int(sys.argv[1]);print('0x'+bytes([x&255,(x>>8)&255,(x>>16)&255]).hex())" "$x")
  outb=$(call "$stamp_cpu" 'eval(uint256,bytes)(bytes)' 1 "$inp")
  got=$(python3 -I -c "import sys;print(int.from_bytes(bytes.fromhex(sys.argv[1][2:])[:3],'little'))" "$outb" 2>/dev/null)
  if [ "$got" != "$want" ]; then
    bad "X Layer's interpreter disagrees with the compiler: eval($x) = $got, expected $want"
    stamp_probes_ok=0
  fi
done
[ "$stamp_probes_ok" = 1 ] && ok "X Layer's own interpreter computes min(x, 22,000) at every probe (section 3.19)"

# =============================================================================== live

bold "LIVE -- the Stamp deployed on X Layer mainnet, and the series running on it"

FACTORY=0x162942242A8DFED144fD7a756AA8c6c6849f999C
SDEPLOYER=0x58a446b2D88eD67ac4151C50756E80E64D5D8fE4
SERIES=0x752706fF54C93C2Bd699578b31D58c459138a903
LENS=0xeC6dD80879aC41aDbC2e3c9d7a6f5DE4Fa669De7
SCOLL=0x9eF22a0cFfBB29766a5AC634B724916afa10eea3   # series 1's stand-in collateral
SERIES2=0x865a6a7575fA788e4C591904E694a93F605e1cC6  # the collar on our own processor
SERIES3=0xeB8A7e010E725026a0d5D51545e139213FAC8d70  # the standing offer, open until Feb 2027
MAKER=0x3Db269371064CE030856778340E2053a2d77e5fa    # rests the offer on series 3
STAMP_CPU=0xCc42b53B967F341534F285010F4ffF67107B958a

fsize=$(codesize $FACTORY)
if [ "${fsize:-0}" -gt 0 ] 2>/dev/null; then
  ok "the factory is live at $FACTORY ($fsize bytes)"
else
  bad "no code at the factory address"
fi

assert "the deployer is bound to that factory, and only to it" \
  "$FACTORY" "$(call $SDEPLOYER 'factory()(address)')"
assert "the factory points back at that deployer" \
  "$SDEPLOYER" "$(call $FACTORY 'deployer()(address)')"
assert "and at the real TapeOut factory" \
  "0x1f09DAeFA827f02CBb40967cc91b259763760761" "$(call $FACTORY 'tapeOut()(address)')"

count=$(call $FACTORY 'seriesCount()(uint256)'); count=${count%% *}
if [ "${count:-0}" -ge 1 ] 2>/dev/null; then
  ok "the factory has registered $count series"
else
  bad "seriesCount() is ${count:-unreadable}"
fi

# The live series settles against a circuit written by somebody else. Both of these are the
# properties that make accepting it safe, so both are re-checked rather than remembered.
assert "series 1 still pins an ownerless interpreter" "true" "$(call $SERIES 'interpreterFrozen()(bool)')"
assert "series 1's circuit pin is still intact" "true" "$(call $SERIES 'pinIntact()(bool)')"
assert "series 1 settles against a processor we do not control" \
  "0xB04EB79D1A5EECaabAAfF7B77d7c27578EE693FF" "$(call $SERIES 'processor()(address)')"

# The lens is the "no wallet needed" claim, so it is checked by actually using it.
lsize=$(codesize $LENS)
if [ "${lsize:-0}" -gt 0 ] 2>/dev/null; then
  ok "the lens is live at $LENS ($lsize bytes)"
else
  bad "no code at the lens address"
fi
# Series 1 ran its lifecycle to completion, so conservation can be checked against a finished
# vault rather than a hypothetical: both claim supplies are zero and exactly one unit is left.
sen=$(call $SERIES 'senior()(address)'); jun=$(call $SERIES 'junior()(address)')
ssup=$(call "$sen" 'totalSupply()(uint256)'); ssup=${ssup%% *}
jsup=$(call "$jun" 'totalSupply()(uint256)'); jsup=${jsup%% *}
assert "series 1's floor claims are all burned" "0" "${ssup:-?}"
assert "series 1's upside claims are all burned" "0" "${jsup:-?}"
held=$(call $SCOLL "balanceOf(address)(uint256)" $SERIES | awk '{print $1}')
assert "and exactly one unit of rounding dust is left in it" "1" "${held:-?}"

# Series 2 is the other half of the live claim: the same vault, the same lens, settling against
# a circuit we compiled and own on a processor we bought (section 3.19). The chain of custody is
# what gets checked -- that the bytes on chain are the bytes in this repository, and that owning
# the processor did not buy us the ability to change the interpreter.
assert "series 2 settles against OUR processor" "$STAMP_CPU" "$(call $SERIES2 'processor()(address)')"
assert "series 2's interpreter is ownerless too (owning the CPU does not own the beacon)" \
  "true" "$(call $SERIES2 'interpreterFrozen()(bool)')"
assert "series 2's circuit pin is still intact" "true" "$(call $SERIES2 'pinIntact()(bool)')"
# The curve is arithmetic once the circuit is known, so it is asserted rather than eyeballed:
# flat at ONE at or below the $50,000 floor, and exactly 50,000/price above it. Series 1's curve
# is jagged because circuit 16 is jagged; this one is smooth because the circuit really is a
# collar. The lens flatters neither -- that is the whole claim of section 5.9.
c2=$(rpc_retry cast call $LENS 'payoffCurve(address,uint256,uint256,uint256)(uint256[],uint256[],uint8[])' \
  $SERIES2 5000000 8000000 4 --rpc-url "$RPC")
# `cast` annotates big integers as `123 [1.2e2]`, so strip the annotations before comparing.
w_at=$(printf '%s' "$c2" | sed -n 2p | sed 's/ \[[^]]*\]//g')
f_at=$(printf '%s' "$c2" | sed -n 3p | sed 's/ \[[^]]*\]//g')
assert "series 2's curve is a collar: ONE at the floor, then 50,000/price" \
  "[1000000000000000000, 833333333333333333, 714285714285714285, 625000000000000000]" "${w_at:-unreadable}"
assert "and the lens reports no fault at any point of it" "[0, 0, 0, 0]" "${f_at:-unreadable}"

# Series 2 also ran to completion, so its conservation is checked against a finished vault too.
# Both legs were burned from different wallets at different times, which is exactly why a single
# unit of dust is the bound rather than zero (section 8.3, corrected in section 16.27).
sen2=$(call $SERIES2 'senior()(address)'); jun2=$(call $SERIES2 'junior()(address)')
ssup2=$(call "$sen2" 'totalSupply()(uint256)'); ssup2=${ssup2%% *}
jsup2=$(call "$jun2" 'totalSupply()(uint256)'); jsup2=${jsup2%% *}
assert "series 2's floor claims are all burned" "0" "${ssup2:-?}"
assert "series 2's upside claims are all burned" "0" "${jsup2:-?}"
assert "series 2 settled on a real observation, not the fallback" \
  "false" "$(call $SERIES2 'settledByFallback()(bool)')"
held2=$(call $SCOLL "balanceOf(address)(uint256)" $SERIES2 | awk '{print $1}')
assert "and series 2 kept exactly one unit of rounding dust too" "1" "${held2:-?}"
assert "series 2's weight is the one in this document" \
  "841392754060224873" "$(call $SERIES2 'w()(uint256)' | awk '{print $1}')"

onchain=$(rpc_retry cast call $LENS 'netlist(address)(bytes)' $SERIES2 --rpc-url "$RPC" | tr -d '\n')
committed=$(python3 -I -c "import json;print(json.load(open('tools/collar_btc_vectors.json'))['netlist'])")
assert "the netlist on chain is byte-identical to the committed fixture" \
  "$(printf '%s' "$committed" | tr 'A-F' 'a-f')" "$(printf '%s' "$onchain" | tr 'A-F' 'a-f')"

# The site is a claim in the README, so it is checked like any other: reachable, serving the
# application in web/ rather than an older deploy, and sending the headers a page with a Take
# button ought to send.
#
# This used to compare the response byte for byte against site/index.html, which was exactly
# right while the deployed site WAS that one file. It is not any more -- web/ replaced it -- and
# a byte comparison against a Next.js build would be a check that can only ever fail. What is
# checked instead is what the deployment actually has to be true for: that it answers, that it
# is the app and not a stale static deploy, and that it cannot be framed.
#
# site/index.html is still in this repository and still driven against live X Layer by
# tools/site_check.mjs below. It is the legacy single-file page, kept because its 52 checks are
# a real test of the money path and because section 16.36 is about it.
if command -v curl >/dev/null 2>&1; then
  hdrs=$(curl -s -D - -o /tmp/stamp-site.$$ --max-time 20 https://stamp-xlayer.vercel.app 2>/dev/null || true)
  code=$(printf '%s' "$hdrs" | awk 'NR==1{print $2}')
  # The marker is structural, not editorial. It used to be the phrase "taped-out logic
  # circuits", which was in the page's own metadata -- until the re-headline removed it and
  # this check failed on a site that was deployed perfectly. A check pinned to prose breaks
  # every time the prose improves. `/_next/static` is emitted by any Next build and appears
  # nowhere in site/index.html, which is the single-file page this is meant to distinguish
  # the app from, so it tests the thing the message actually claims.
  if [ "$code" = "200" ] && grep -q '/_next/static' /tmp/stamp-site.$$; then
    ok "the site is live and serving the application in web/"
  elif [ "$code" = "200" ]; then
    bad "the site is live but is not serving web/ -- redeploy, and check the alias moved"
  else
    bad "the site did not answer 200 (got ${code:-000})"
  fi
  if printf '%s' "$hdrs" | grep -qi "frame-ancestors 'none'" &&
     printf '%s' "$hdrs" | grep -qi '^x-frame-options: *DENY'; then
    ok "the site refuses to be framed, which a page with a Take button must"
  else
    bad "the site is missing its framing headers -- a signature can be taken from inside an iframe"
  fi
  rm -f /tmp/stamp-site.$$
fi

# ...and the legacy single-file page's own JavaScript is driven against the live chain in Node,
# because a page that parses is not a page that works. tools/site_check.mjs exists for the four
# bugs a syntax check could not see -- section 3.22. web/ carries all four fixes forward and
# pins them in web/test/format.test.ts.
if command -v node >/dev/null 2>&1; then
  if node tools/site_check.mjs >/tmp/stamp-sitejs.$$ 2>&1; then
    ok "the site's own script answers correctly against live X Layer ($(grep -c '^  ok' /tmp/stamp-sitejs.$$) checks)"
  else
    bad "tools/site_check.mjs failed: $(grep -m3 'FAIL' /tmp/stamp-sitejs.$$ | tr '\n' ' ')"
  fi
  rm -f /tmp/stamp-sitejs.$$
fi

# Section 3.23 / 16.34: TapeSend's hub on X Layer does not hold the implementation TAP-10 lists,
# so a conformant client must not send. If that ever stops being true the section is stale, and
# a stale finding is as bad as a wrong one -- so this fails either way round.
hub_impl=$(rpc_retry cast storage 0xe61A9C7213a6Aa616C246a2B569e555B417b25ee \
  0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc --rpc-url "$RPC")
assert "the DeWEB hub still points at the implementation section 16.34 recorded" \
  "0x000000000000000000000000f6b86f44bd039bacc8d3670971d556202d579261" "$hub_impl"
if python3 -I tools/tapesend.py check 2>/dev/null | grep -q 'refuse.*hub-changed'; then
  ok "tools/tapesend.py refuses to send, per TAP-10 section 13.8"
else
  bad "tools/tapesend.py no longer reports hub-changed -- re-read section 16.34"
fi

# Series 3 exists so that reading is not the only thing a stranger can do. If the offer is empty
# or the series has closed, the README's central invitation is dead and that is a failure here.
s3_phase=$(rpc_retry cast call $SERIES3 'phase()(uint8)' --rpc-url "$RPC")
assert "series 3 is still Open for trading" "0" "$s3_phase"
s3_offer=$(rpc_retry cast call $LENS 'offer(address,address,uint256)(uint256,uint256,address,uint256,bool)' \
  $SERIES3 $MAKER 1000000 --rpc-url "$RPC" | sed 's/ \[[^]]*\]//g')
s3_escrowed=$(printf '%s' "$s3_offer" | sed -n 1p)
s3_takeable=$(printf '%s' "$s3_offer" | sed -n 5p)
assert "series 3's offer is takeable by anyone" "true" "$s3_takeable"
if [ "${s3_escrowed:-0}" -ge 1000000 ] 2>/dev/null; then
  ok "series 3 has $((s3_escrowed / 1000000)) legs still on offer"
else
  bad "series 3's offer is exhausted (escrowed=${s3_escrowed}) -- run PHASE=refill"
fi

curve=$(rpc_retry cast call $LENS "payoffCurve(address,uint256,uint256,uint256)(uint256[],uint256[],uint8[])" \
  $SERIES 50000 74000 7 --rpc-url "$RPC" | tail -1)
if [ "$curve" = "[0, 0, 0, 0, 0, 0, 0]" ]; then
  ok "the lens evaluates series 1's payoff curve with no faults at any point"
else
  bad "the payoff curve reported faults: ${curve:-unreadable}"
fi

# =============================================================================== full

if [ "$MODE" = "--full" ]; then
  bold "CHAIN (full) -- the exhaustive scans"

  if out=$(python3 -I tools/census.py 2>&1); then
    res=$(printf '%s' "$out" | grep -oE 'resolved [0-9]+ / [0-9]+' | head -1)
    prefixes=$(printf '%s' "$out" | grep -oE 'distinct executable prefixes: [0-9]+' | grep -oE '[0-9]+$')
    anomalies=$(printf '%s' "$out" | grep -oE 'anomalies: \[.*\]' | head -1)
    assert "section 3.3: exactly one distinct executable prefix across every processor" "1" "${prefixes:-?}"
    assert "section 3.3: no anomalies in the processor census" "anomalies: []" "${anomalies:-missing}"
    note "$res"
  else
    bad "the processor census did not complete (public RPC rate limits are the usual cause)"
  fi

  if out=$(python3 -I tools/conform.py 2>&1); then
    if printf '%s' "$out" | grep -qiE 'fail|mismatch'; then
      bad "TAP-02 conformance reported a divergence"; printf '%s\n' "$out" | tail -6
    else
      ok "section 3.4: TAP-02 conformance holds on X Layer"
      printf '%s\n' "$out" | tail -4 | sed 's/^/       /'
    fi
  else
    bad "the TAP-02 conformance run did not complete"
  fi
else
  note ""
  note "run with --full to add the every-processor census and the TAP-02 conformance suite"
fi



note ""
note "keeping the floor -- the half the page used to refuse to do"

s3_senior=$(call $SERIES3 'senior()(address)' | awk '{print $1}')
maker_floor=$(call "$s3_senior" 'balanceOf(address)(uint256)' $MAKER | awk '{print $1}')

if [ "${maker_floor:-0}" -gt 0 ] 2>/dev/null; then
  ok "the maker holds $((maker_floor / 1000000)) floor claims on series 3, from open()"
else
  bad "the maker holds no floor claims, so open() has never been exercised"
fi

# open() mints the two legs in equal amounts, keeps the senior and escrows the junior. So
# while the maker has neither claimed nor cancelled, those two numbers are the same number
# -- which is the whole "keep the floor, sell the upside" shape, stated as an equality.
assert "and exactly that many upside legs are escrowed against them" \
  "$maker_floor" "$s3_escrowed"

# =============================================================================== series #4
#
# The real tokenised equity, and the oracle it declares. These exist because series #4 is
# the only instrument here whose price source is one WE operate, and a claim like that is
# worth more as a check somebody else can run than as a paragraph we wrote.

SERIES4=0xEC10A1C759B7Ba6d292E2fa6DaBe08040f8c04ad  # the $156.00 NVIDIA collar
ATTESTOR=0xeC6799ADF9779Ca3709c372bba507aFaeDAeC4E8
WNVDAX=0xa8ddb5Cd96b5222AFe198316E9A57CAA642850D5

note ""
note "series #4 -- real wrapped NVIDIA, and the oracle it names"

assert "the attestor calls itself a first-party attestation, not a decentralised oracle" \
  '"NVDA / USD (Stamp first-party attestation, NOT a decentralised oracle)"' \
  "$(call $ATTESTOR 'description()(string)')"

assert "the attestor's publisher is the maker" \
  "0x3Db269371064CE030856778340E2053a2d77e5fa" \
  "$(call $ATTESTOR 'publisher()(address)')"

# A contract with no owner cannot answer owner(). A revert here is the pass.
if call $ATTESTOR 'owner()(address)' >/dev/null 2>&1; then
  bad "the attestor has an owner() -- it is supposed to have none"
else
  ok "the attestor has no owner(), so the publisher cannot be handed to anyone"
fi

assert "the attestor reports 8 decimals, the scale Stamp already reads" \
  "8" "$(call $ATTESTOR 'decimals()(uint8)')"

assert "circuit #6 clamps 20,000 cents to the 15,600 strike on X Layer's own interpreter" \
  "0xf03c00" "$(call $STAMP_CPU 'eval(uint256,bytes)(bytes)' 6 0x204e00)"

assert "circuit #6 passes a price below the strike straight through" \
  "0x623c00" "$(call $STAMP_CPU 'eval(uint256,bytes)(bytes)' 6 0x623c00)"

assert "series #4's collateral is wNVDAx, a real tokenised equity and not a stand-in" \
  '"wNVDAx"' "$(call $WNVDAX 'symbol()(string)')"

held4=$(call $WNVDAX 'balanceOf(address)(uint256)' $SERIES4 | awk '{print $1}')
if [ "${held4:-0}" -gt 0 ] 2>/dev/null; then
  ok "series #4 escrows real wNVDAx ($held4 units)"
else
  bad "series #4 holds no wNVDAx"
fi

# ---------------------------------------------------------------- DeWEB (TAP-10)
#
# The application in web/ is published into circuit #2's ERC-6551 container and
# served at tape://2.2.436.tape -- the same site as the Vercel deployment, built
# with `DEWEB=1 next build`, not a second simplified page.
#
# A published artifact is the one kind of claim that can rot in silence: edit the
# app here, leave the copy on chain behind, and every other check in this file
# still passes. web/out/ is a build artifact and is not committed, so deweb.json
# is the join -- every published path with the SHA-256 of its bytes -- and the
# last check compares all of it against what SiteRegistry declares.

SR_DEWEB=0xd6EFb7adCc9c83dC4924Ad56f6a8E4e969b9ADB6
DB_DEWEB=0x68809Fd2fb343aA57D0aeB7f33Defe477c9666f9
OPENER=0x536adD8F30f03b69f6fbF29d425A816A0dC50106
CONTAINER=0x2F1af447a9F74d8D1948B06a3f93b0625bd3925D

assert "circuit #2's DeWEB container is open" \
  "true" "$(call $OPENER 'isOpened(address,uint256)(bool)' $STAMP_CPU 2)"

assert "the container the name resolves to is the one we published to" \
  "$(printf '%s' $CONTAINER | tr 'A-Z' 'a-z')" \
  "$(printf '%s' "$(call $OPENER 'accountOf(address,uint256)(address)' $STAMP_CPU 2)" | tr 'A-Z' 'a-z')"

assert "the on-chain name 2.2.436.tape is paid and live" \
  "true" "$(call $DB_DEWEB 'isLive(string,address)(bool)' '2.2.436.tape' $CONTAINER)"

# TAP-10 7.2 step 3 strips the leading slash before lookup, so a file stored as
# "/index.html" is unreachable from "/". Pinned because it is invisible until
# somebody opens the site, and tools/termsheet.py shipped with exactly that bug.
assert "the entry point is stored as 'index.html', with no leading slash" \
  "$(python3 -c "import json;print(1 if 'index.html' in json.load(open('deweb.json'))['files'] else 0)")" "1"

assert "the container serves every file the manifest lists" \
  "$(python3 -c "import json;print(json.load(open('deweb.json'))['totalFiles'])")" \
  "$(call $SR_DEWEB 'pathCount(address)(uint256)' $CONTAINER)"

# The check that matters: all of it, hashed, against what the chain declares.
if out=$(python3 tools/deweb_manifest.py --chain 2>&1); then
  ok "every published file's SHA-256 matches deweb.json ($(printf '%s' "$out" | head -1))"
else
  bad "the copy on chain has drifted from deweb.json: $(printf '%s' "$out" | tail -1)"
fi

# And deweb.json itself must describe the build this repository produces, when there
# is one to compare against. Skipped rather than failed on a clean checkout, because
# `DEWEB=1 next build` is not something every reader of this script will have run.
if [ -d web/out ]; then
  if out=$(python3 tools/deweb_manifest.py --check 2>&1); then
    ok "deweb.json describes the build in web/out ($(printf '%s' "$out" | tail -1))"
  else
    bad "deweb.json does not match web/out: $(printf '%s' "$out" | tail -1)"
  fi
else
  note "web/out/ not built, so deweb.json was not compared against it (run DEWEB=1 npx next build in web/)"
fi

# =============================================================================== verdict

printf '\n'
if [ "$FAIL" -eq 0 ]; then
  printf '\033[32m[ok]\033[0m %s checks, none failed.\n' "$CHECKS"
else
  printf '\033[31m[FAIL]\033[0m %s checks, %s failed.\n' "$CHECKS" "$FAIL"
fi
exit $(( FAIL > 0 ))
