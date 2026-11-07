#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d /tmp/adguard-vpn-snapshot-schedule-test.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
export PANEL_V2_STATE_DIR="$TMP/state"
export PANEL_V2_SNAPSHOT_SCHEDULE_LOCK="$TMP/schedule.lock"
. "$ROOT/panel/backend/snapshot-refresh-common.sh"

[[ -z "$(snapshot_refresh_next 2>/dev/null || true)" ]]
snapshot_refresh_schedule 600
initial="$(snapshot_refresh_next)"
[[ "$initial" -gt "$(( $(date +%s) + 590 ))" ]]
snapshot_refresh_schedule 601
after_page_open="$(snapshot_refresh_next)"
if snapshot_refresh_schedule 60 "$initial"; then
  echo 'Stale worker replaced the page deadline' >&2
  exit 1
fi
[[ "$(snapshot_refresh_next)" == "$after_page_open" ]]
snapshot_refresh_schedule 60 "$after_page_open"
[[ "$(snapshot_refresh_next)" -gt "$(date +%s)" ]]
echo 'Snapshot refresh schedule fixtures passed'
