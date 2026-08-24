#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HELPER="$ROOT/panel/backend/adguard-vpn-panel-crontab"
TMP="$(mktemp -d /tmp/adguard-vpn-panel-v2-crontab-test.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

BEGIN='# BEGIN adguard-vpn-panel-v2-exclusions'
END='# END adguard-vpn-panel-v2-exclusions'
JOB='* * * * * /opt/share/www/cgi-bin/exclusions-sync.sh scheduled >/dev/null 2>&1 # adguard-vpn-panel-v2-exclusions'
LEGACY="$JOB"

helper() {
  bash "$HELPER" "$@"
}

assert_managed_prefix() {
  file="$1"
  [[ "$(sed -n '1p' "$file")" == "$BEGIN" ]]
  [[ "$(sed -n '2p' "$file")" == 'SHELL=/opt/bin/sh' ]]
  [[ "$(sed -n '3p' "$file")" == "$JOB" ]]
  [[ "$(sed -n '4p' "$file")" == 'SHELL=/bin/sh' ]]
  [[ "$(sed -n '5p' "$file")" == "$END" ]]
  helper verify "$file"
}

: > "$TMP/empty"
helper build "$TMP/empty" "$TMP/from-empty"
assert_managed_prefix "$TMP/from-empty"
[[ "$(wc -l < "$TMP/from-empty" | tr -d ' ')" == 5 ]]

printf '%s\n' \
  '15 4 * * * /opt/bin/custom-before' \
  "$LEGACY" \
  'SHELL=/opt/bin/ash' \
  '30 5 * * * /opt/bin/custom-after' > "$TMP/legacy"
helper build "$TMP/legacy" "$TMP/migrated"
assert_managed_prefix "$TMP/migrated"
sed -n '6,$p' "$TMP/migrated" > "$TMP/migrated-remainder"
printf '%s\n' \
  '15 4 * * * /opt/bin/custom-before' \
  'SHELL=/opt/bin/ash' \
  '30 5 * * * /opt/bin/custom-after' > "$TMP/expected-remainder"
cmp "$TMP/expected-remainder" "$TMP/migrated-remainder"

helper build "$TMP/migrated" "$TMP/repeated"
cmp "$TMP/migrated" "$TMP/repeated"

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
