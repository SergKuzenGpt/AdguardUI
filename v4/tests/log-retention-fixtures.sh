#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
. ./panel/backend/cli-output.sh
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
day=$(date +%F)
now=$(date +%s)
old=$root/activity-2000-01-01.jsonl
printf '{"timestamp_ms":%s000}\n' "$((now-90000))" "$((now-500))" > "$old"
printf '{"timestamp_ms":%s000}\n' "$((now-99000))" > "$root/cli-2000-01-01.jsonl"
echo keep > "$root/activity-user-data.jsonl"
awk -v now="$now" 'BEGIN{for(i=1;i<=20000;i++)printf "{\"timestamp_ms\":%s000,\"n\":%d}\n",now,i}' > "$root/cli-$day.jsonl"
panel_prune_logs "$root"
test "$(wc -l < "$old")" -eq 1
test ! -e "$root/cli-2000-01-01.jsonl"
test "$(wc -c < "$root/cli-$day.jsonl")" -le 524288
tail -n 1 "$root/cli-$day.jsonl" | jq -e '.n==20000' >/dev/null
grep -q keep "$root/activity-user-data.jsonl"
mkdir "$root/month"
clock=1780272000
date() {
  case "$1" in
    +%s) echo "$clock";;
    +%F) printf '2026-06-%02d\n' "$i";;
    *) return 1;;
  esac
}
i=1
while [ "$i" -le 30 ]; do
  for kind in activity cli; do
    printf '{"timestamp_ms":%s000}\n' "$clock" > "$root/month/$kind-$(date +%F).jsonl"
  done
  panel_prune_logs "$root/month"
  set -- "$root/month"/*.jsonl
  test "$#" -le 4
  clock=$((clock + 86400))
  i=$((i + 1))
done
test "$#" -eq 4
echo 'Journal fixtures passed'
