#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d /tmp/adguard-vpn-startup-test.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/state" "$TMP/bin"
export PANEL_V2_STATE_DIR="$TMP/state"
export PANEL_V2_LOCK_DIR="$TMP/operation.lock"
export PANEL_V2_STATUS_CHECKED_FILE="$TMP/status-checked"
export PANEL_V2_RECOVERY_COMMON="$ROOT/panel/backend/vpn-recovery-common.sh"
export PANEL_V2_SNAPSHOT_COMMON="$ROOT/panel/backend/snapshot-refresh-common.sh"
export PANEL_V2_SNAPSHOT_NEXT_FILE="$TMP/state/snapshot-refresh-next"
export PANEL_V2_SNAPSHOT_SCHEDULE_LOCK="$TMP/snapshot-schedule.lock"
export PANEL_V2_SNAPSHOT_WORKER_LOCK="$TMP/snapshot-worker.lock"
export PANEL_V2_CLI_OUTPUT_HELPER="$ROOT/panel/backend/cli-output.sh"
export PANEL_V2_URL_HELPER="$ROOT/panel/backend/exclusions-url.sh"
export ADGUARD_VPN_CLI="$TMP/bin/adguardvpn-cli"
export PANEL_V2_EXTRA_PATH="$TMP/bin:$(dirname "$(command -v jq)")"
export FAKE_ROOT="$TMP"
sed '1c\#!/usr/bin/env sh' "$ROOT/panel/cgi/adguard-vpn-api.cgi" > "$TMP/vpn.cgi"
chmod 755 "$TMP/vpn.cgi"
export PANEL_V2_SNAPSHOT_API="$TMP/vpn.cgi"

cat > "$ADGUARD_VPN_CLI" <<'EOF'
#!/usr/bin/env sh
printf '%s\n' "$*" >> "$FAKE_ROOT/calls"
case "$*" in
  status)
    if [ -f "$FAKE_ROOT/hold-status" ]; then
      : > "$FAKE_ROOT/status-entered"
      while [ -f "$FAKE_ROOT/hold-status" ]; do /bin/sleep 0.02; done
    fi
    [ ! -f "$FAKE_ROOT/fail-status" ] || exit 1
    printf 'Connected to BRATISLAVA in TUN mode, running on tun0\n'
    ;;
  list-locations)
    printf 'ISO   COUNTRY              CITY                           PING ESTIMATE\n'
    printf 'LV    Latvia               %-30s 41        \n' "$(cat "$FAKE_ROOT/city")"
    ;;
  'site-exclusions mode')
    printf 'Current exclusion mode is %s\n' "$(cat "$FAKE_ROOT/mode")"
    ;;
  *) exit 64 ;;
esac
EOF
chmod 755 "$ADGUARD_VPN_CLI"
printf general > "$TMP/mode"
printf Riga > "$TMP/city"
: > "$TMP/calls"

request() {
  body="$1"
  CONTENT_LENGTH="${#body}" REQUEST_METHOD=POST "$TMP/vpn.cgi" <<EOF | awk 'BEGIN { response=0 } { sub(/\r$/, "") } response { print } /^$/ { response=1 }'
$body
EOF
}
call_count() { grep -c "^$1\$" "$TMP/calls" || true; }

request '{"action":"panel.snapshot.get"}' | jq -e '.ok and .data.status == null and .data.mode == null and .data.locations == null' >/dev/null
[ ! -e "$PANEL_V2_SNAPSHOT_NEXT_FILE" ]
request '{"action":"vpn.status.get","background":true}' | jq -e '.data.connected == true' >/dev/null
[ "$(cat "$PANEL_V2_SNAPSHOT_NEXT_FILE")" -gt "$(( $(date +%s) + 590 ))" ]
request '{"action":"locations.list","background":true}' | jq -e '.data.locations | length == 1' >/dev/null
request '{"action":"exclusions.mode.get","background":true}' | jq -e '.data.value == "general"' >/dev/null
request '{"action":"panel.snapshot.get"}' | jq -e '.data.status.connected and .data.mode.value == "general" and (.data.locations.locations | length == 1)' >/dev/null
printf Daugavpils > "$TMP/city"
request '{"action":"locations.list","background":true}' | jq -e '.data.locations[0].city == "Daugavpils"' >/dev/null
request '{"action":"panel.snapshot.get"}' | jq -e '.data.locations.locations[0].city == "Daugavpils"' >/dev/null
request '{"action":"exclusions.mode.get","background":true}' | jq -e '.ok' >/dev/null
[ "$(call_count list-locations)" = 2 ]
[ "$(call_count 'site-exclusions mode')" = 2 ]
request '{"action":"panel.locations.refresh"}' | jq -e '.ok' >/dev/null
[ "$(call_count list-locations)" = 3 ]

printf selective > "$TMP/mode"
request '{"action":"panel.snapshot.get"}' | jq -e '.data.mode.value == "general"' >/dev/null
request '{"action":"exclusions.mode.get","background":true}' | jq -e '.data.value == "selective"' >/dev/null
[ "$(call_count 'site-exclusions mode')" = 3 ]
request '{"action":"panel.snapshot.get"}' | jq -e '.data.mode.value == "selective"' >/dev/null

worker="$ROOT/panel/backend/snapshot-refresh.sh"
before_mode="$(call_count 'site-exclusions mode')"
before_locations="$(call_count list-locations)"
before_status="$(call_count status)"
/bin/sh "$worker" scheduled
[ "$(call_count 'site-exclusions mode')" = "$before_mode" ]
[ "$(call_count list-locations)" = "$before_locations" ]
printf general > "$TMP/mode"
printf Riga > "$TMP/city"
printf '%s\n' "$(( $(date +%s) - 1 ))" > "$PANEL_V2_SNAPSHOT_NEXT_FILE"
/bin/sh "$worker" scheduled
[ "$(request '{"action":"panel.snapshot.get"}' | jq -r '.data.mode.value')" = general ]
request '{"action":"panel.snapshot.get"}' | jq -e '.data.locations.locations[0].city == "Riga"' >/dev/null
[ "$(call_count 'site-exclusions mode')" = "$((before_mode + 1))" ]
[ "$(call_count list-locations)" = "$((before_locations + 1))" ]
[ "$(call_count status)" = "$before_status" ]
[ "$(cat "$PANEL_V2_SNAPSHOT_NEXT_FILE")" -gt "$(date +%s)" ]
request '{"action":"panel.locations.refresh"}' | jq -e '.ok' >/dev/null
[ "$(cat "$PANEL_V2_SNAPSHOT_NEXT_FILE")" -gt "$(( $(date +%s) + 590 ))" ]
printf '%s\n' "$(( $(date +%s) - 1 ))" > "$PANEL_V2_SNAPSHOT_NEXT_FILE"
mkdir "$PANEL_V2_LOCK_DIR"
/bin/sh "$worker" scheduled
rmdir "$PANEL_V2_LOCK_DIR"
[ "$(cat "$PANEL_V2_SNAPSHOT_NEXT_FILE")" -gt "$(date +%s)" ]
[ "$(cat "$PANEL_V2_SNAPSHOT_NEXT_FILE")" -gt "$(( $(date +%s) + 590 ))" ]

: > "$TMP/hold-status"
request '{"action":"vpn.status.get","background":true}' > "$TMP/first-status.json" & first_pid=$!
for i in {1..250}; do [ ! -f "$TMP/status-entered" ] || break; /bin/sleep 0.02; done
[ -f "$TMP/status-entered" ]
request '{"action":"vpn.status.get","background":true}' > "$TMP/busy.json"
jq -e '.error.code == "OPERATION_IN_PROGRESS"' "$TMP/busy.json" >/dev/null
since="$(jq -r '.error.details' "$TMP/busy.json")"
rm "$TMP/hold-status"
wait "$first_pid"
request "{\"action\":\"vpn.status.get\",\"background\":true,\"coalesce_since\":$since}" | jq -e '.data.connected == true' >/dev/null
[ "$(call_count status)" = 2 ]

: > "$TMP/hold-status"
rm -f "$TMP/status-entered"
request '{"action":"vpn.status.get","background":true}' > "$TMP/second-status.json" & second_pid=$!
for i in {1..250}; do [ ! -f "$TMP/status-entered" ] || break; /bin/sleep 0.02; done
[ -f "$TMP/status-entered" ]
request '{"action":"panel.locations.refresh"}' > "$TMP/manual-locations.json" & manual_pid=$!
/bin/sleep 0.1
[ ! -s "$TMP/manual-locations.json" ]
rm "$TMP/hold-status"
wait "$second_pid"
wait "$manual_pid"
jq -e '.ok and (.data.locations | length == 1)' "$TMP/manual-locations.json" >/dev/null

: > "$TMP/fail-status"
request '{"action":"vpn.status.get","background":true}' | jq -e '.error.code == "CLI_ERROR"' >/dev/null
request '{"action":"panel.snapshot.get"}' | jq -e '.data.status.connected == true' >/dev/null
mv "$ADGUARD_VPN_CLI" "$TMP/bin/cli-disabled"
request '{"action":"panel.snapshot.get"}' | jq -e '.ok and .data.status.connected == true' >/dev/null
request '{"action":"vpn.status.get","background":true}' | jq -e '.error.code == "CLI_NOT_FOUND"' >/dev/null
printf '%s\n' "$(( $(date +%s) - 1 ))" > "$PANEL_V2_SNAPSHOT_NEXT_FILE"
/bin/sh "$worker" scheduled
[ "$(cat "$PANEL_V2_SNAPSHOT_NEXT_FILE")" -gt "$(( $(date +%s) + 590 ))" ]

echo 'Startup cache fixtures passed'
