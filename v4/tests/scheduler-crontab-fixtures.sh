#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HELPER="$ROOT/panel/backend/adguard-vpn-panel-crontab"
TMP="$(mktemp -d /tmp/adguard-vpn-panel-crontab-test.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

BEGIN='# BEGIN adguard-vpn-panel-exclusions'
END='# END adguard-vpn-panel-exclusions'
JOB='* * * * * /opt/share/www/cgi-bin/exclusions-sync.sh scheduled >/dev/null 2>&1 # adguard-vpn-panel-exclusions'
RECOVERY_JOB='* * * * * /opt/share/www/cgi-bin/vpn-recovery.sh scheduled >/dev/null 2>&1 # adguard-vpn-panel-recovery'
SNAPSHOT_JOB='* * * * * /opt/share/www/cgi-bin/snapshot-refresh.sh scheduled >/dev/null 2>&1 # adguard-vpn-panel-snapshot'
LEGACY="$JOB"

helper() {
  bash "$HELPER" "$@"
}

assert_managed_prefix() {
  file="$1"
  [[ "$(sed -n '1p' "$file")" == "$BEGIN" ]]
  [[ "$(sed -n '2p' "$file")" == 'SHELL=/opt/bin/sh' ]]
  [[ "$(sed -n '3p' "$file")" == "$JOB" ]]
  [[ "$(sed -n '4p' "$file")" == "$RECOVERY_JOB" ]]
  [[ "$(sed -n '5p' "$file")" == "$SNAPSHOT_JOB" ]]
  [[ "$(sed -n '6p' "$file")" == 'SHELL=/bin/sh' ]]
  [[ "$(sed -n '7p' "$file")" == "$END" ]]
  helper verify "$file"
}

: > "$TMP/empty"
helper build "$TMP/empty" "$TMP/from-empty"
assert_managed_prefix "$TMP/from-empty"
[[ "$(wc -l < "$TMP/from-empty" | tr -d ' ')" == 7 ]]

printf '%s\n' \
  '15 4 * * * /opt/bin/custom-before' \
  "$LEGACY" \
  'SHELL=/opt/bin/ash' \
  '30 5 * * * /opt/bin/custom-after' > "$TMP/legacy"
helper build "$TMP/legacy" "$TMP/migrated"
assert_managed_prefix "$TMP/migrated"
sed -n '8,$p' "$TMP/migrated" > "$TMP/migrated-remainder"
printf '%s\n' \
  '15 4 * * * /opt/bin/custom-before' \
  'SHELL=/opt/bin/ash' \
  '30 5 * * * /opt/bin/custom-after' > "$TMP/expected-remainder"
cmp "$TMP/expected-remainder" "$TMP/migrated-remainder"

printf '%s\n' "$BEGIN" 'SHELL=/opt/bin/sh' "$JOB" 'SHELL=/bin/sh' "$END" '5 1 * * * /opt/bin/custom' > "$TMP/old-block"
helper build "$TMP/old-block" "$TMP/old-upgraded"
assert_managed_prefix "$TMP/old-upgraded"
[[ "$(sed -n '8p' "$TMP/old-upgraded")" == '5 1 * * * /opt/bin/custom' ]]

printf '%s\n' "$BEGIN" 'SHELL=/opt/bin/sh' "$JOB" "$RECOVERY_JOB" 'SHELL=/bin/sh' "$END" > "$TMP/current-block"
helper build "$TMP/current-block" "$TMP/current-upgraded"
assert_managed_prefix "$TMP/current-upgraded"

helper build "$TMP/migrated" "$TMP/repeated"
cmp "$TMP/migrated" "$TMP/repeated"
sed 's/adguard-vpn-panel-/adguard-vpn-panel-v2-/g' "$TMP/migrated" > "$TMP/v2"
helper build "$TMP/v2" "$TMP/upgraded"
cmp "$TMP/migrated" "$TMP/upgraded"

printf '%s\n' "$BEGIN" 'SHELL=/opt/bin/sh' "$JOB" > "$TMP/missing-end"
if helper build "$TMP/missing-end" "$TMP/should-not-install" 2>/dev/null; then
  echo 'Expected a missing block end to fail' >&2
  exit 1
fi

{
  cat "$TMP/migrated"
  cat "$TMP/migrated"
} > "$TMP/duplicated"
if helper build "$TMP/duplicated" "$TMP/should-not-install" 2>/dev/null; then
  echo 'Expected a duplicated managed block to fail' >&2
  exit 1
fi

printf '%s\n' "$BEGIN" 'SHELL=/bin/sh' "$JOB" 'SHELL=/bin/sh' "$END" > "$TMP/damaged-shell"
if helper verify "$TMP/damaged-shell"; then
  echo 'Expected a damaged shell block to fail verification' >&2
  exit 1
fi

echo 'scheduler crontab fixtures: OK'
