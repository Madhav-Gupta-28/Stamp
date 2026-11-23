#!/usr/bin/env bash
# Every selector tools/termsheet.py and tools/tapesend.py hard-code, checked against `cast sig`.
#
# Python has no keccak in its standard library, so the tool lists selectors rather than deriving
# them. A wrong one does not error -- it reads a different field, or an empty return, and the tool
# would report confidently about the wrong terms. Four of the twenty were wrong when first
# written, so this is not hypothetical.
set -euo pipefail
cd "$(dirname "$0")/.."
fail=0
while IFS= read -r line; do
  sig=$(echo "$line" | sed -n 's/.*"\(.*\)": "0x\([0-9a-f]*\)",.*/\1/p')
  want=$(echo "$line" | sed -n 's/.*"\(.*\)": "\(0x[0-9a-f]*\)",.*/\2/p')
  [ -z "$sig" ] && continue
  got=$(cast sig "$sig")
  if [ "$got" != "$want" ]; then
    echo "MISMATCH $sig  listed $want  actual $got"; fail=1
  else
    printf '[ok] %-46s %s\n' "$sig" "$want"
  fi
done < <(sed -n '/    table = {/,/^    }/p' tools/termsheet.py tools/tapesend.py)
if [ "$fail" -ne 0 ]; then echo "FAIL: selector table is stale"; exit 1; fi
echo "[ok] every selector matches cast sig"
