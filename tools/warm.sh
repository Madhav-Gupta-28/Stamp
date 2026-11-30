#!/usr/bin/env bash
# Warm the CDN after a deploy.
#
# Vercel serves these pages from its edge cache, and a deploy empties it. The
# first request to each route after a deploy is therefore a miss, and a miss was
# measured at **10.1 seconds** against 0.15-0.28 s for a hit -- on the document
# itself, before any JavaScript or chain read. Whoever arrives first pays it, and
# during judging that is likely to be a judge.
#
# So the cache is filled on purpose rather than by the first unlucky visitor.
# Every route, on every alias, once.
set -euo pipefail

DOMAINS=("${@:-xstamp.vercel.app stamp-xlayer.vercel.app}")
PATHS=(
  "" "app" "how" "orders" "proof"
  "orders/0x752706fF54C93C2Bd699578b31D58c459138a903"
  "orders/0x865a6a7575fA788e4C591904E694a93F605e1cC6"
  "orders/0xeB8A7e010E725026a0d5D51545e139213FAC8d70"
  "orders/0xEC10A1C759B7Ba6d292E2fa6DaBe08040f8c04ad"
  "orders/0xD1b9a66A8f8377Ad2bbcc4F5c4a5Cb01028199AD"
)

for d in ${DOMAINS[@]}; do
  for p in "${PATHS[@]}"; do
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 30 "https://$d/$p" || echo "---")
    printf '  %-3s https://%s/%s\n' "$code" "$d" "$p"
  done
done

printf '\nre-reading to confirm the cache is filled:\n'
for d in ${DOMAINS[@]}; do
  for p in "" "app" "orders" "proof"; do
    t=$(curl -s -o /dev/null -w '%{time_starttransfer}' "https://$d/$p")
    c=$(curl -sI "https://$d/$p" | grep -i '^x-vercel-cache' | tr -d '\r' | awk '{print $2}')
    printf '  %-6ss  %-5s https://%s/%s\n' "$t" "${c:-?}" "$d" "$p"
  done
done
