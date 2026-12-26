#!/usr/bin/env sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
. "$SCRIPT_DIR/../panel/backend/cli-output.sh"

notice='> AdGuard VPN v1.8.2 is now available'
instruction='You can update to the latest version by running `/opt/bin/adguardvpn-cli update`'

plain="$(printf 'Current exclusion mode is SELECTIVE\n' | cli_payload)"
[ "$plain" = 'Current exclusion mode is SELECTIVE' ]

with_notice="$(printf 'Current exclusion mode is SELECTIVE\n\n%s\n%s\n' "$notice" "$instruction" | cli_payload)"
[ "$with_notice" = 'Current exclusion mode is SELECTIVE' ]

styled="$(printf '\033[1mCurrent exclusion mode is SELECTIVE\033[0m\r\n\033[33m%s\033[0m\r\n%s\r\n' "$notice" "$instruction" | cli_payload)"
[ "$styled" = 'Current exclusion mode is SELECTIVE' ]

version="$(printf '%s\n%s\n' "$notice" "$instruction" | cli_update_notice_version)"
[ "$version" = 1.8.2 ]

orphan="$(printf '%s\nunknown next line\n' "$notice" | cli_payload)"
[ "$orphan" = "$(printf '%s\nunknown next line' "$notice")" ]

near_miss="$(printf '%s\n%s\n' "$notice" 'You can update by visiting an unknown website' | cli_payload)"
[ "$near_miss" = "$(printf '%s\n%s' "$notice" 'You can update by visiting an unknown website')" ]

empty_list="$(printf 'Exclusions for GENERAL mode:\n\n%s\n%s\n' "$notice" "$instruction" | cli_payload)"
[ "$empty_list" = 'Exclusions for GENERAL mode:' ]

long_count="$(awk -v notice="$notice" -v instruction="$instruction" 'BEGIN { print "Exclusions for SELECTIVE mode:"; for (n=1;n<=1200;n++) print "entry" n ".example"; print notice; print instruction }' | cli_payload | awk '/^entry[0-9]+\.example$/ {count++} END {print count+0}')"
[ "$long_count" -eq 1200 ]

printf 'CLI output fixtures: OK\n'
