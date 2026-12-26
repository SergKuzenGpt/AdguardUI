#!/usr/bin/env sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
API_SOURCE="$SCRIPT_DIR/../panel/cgi/adguard-vpn-api.cgi"
URL_HELPER_SOURCE="$SCRIPT_DIR/../panel/backend/exclusions-url.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/adguard-vpn-panel-api-test.XXXXXX")"
cleanup_test() { rm -rf "$TEST_ROOT"; }
trap cleanup_test EXIT HUP INT TERM

mkdir -p "$TEST_ROOT/state/exclusions" "$TEST_ROOT/bin"
API="$TEST_ROOT/adguard-vpn-api.cgi"
URL_HELPER="$TEST_ROOT/exclusions-url.sh"
sed '1c\#!/usr/bin/env sh' "$API_SOURCE" > "$API"
sed '1c\#!/usr/bin/env sh' "$URL_HELPER_SOURCE" > "$URL_HELPER"
chmod 755 "$API"
cat > "$TEST_ROOT/bin/adguardvpn-cli" <<'EOF'
#!/usr/bin/env sh
exit 0
EOF
chmod 755 "$TEST_ROOT/bin/adguardvpn-cli"

export PANEL_STATE_DIR="$TEST_ROOT/state"
export PANEL_URL_HELPER="$URL_HELPER"
export PANEL_CLI_OUTPUT_HELPER="$SCRIPT_DIR/../panel/backend/cli-output.sh"
export PANEL_SNAPSHOT_COMMON="$SCRIPT_DIR/../panel/backend/snapshot-refresh-common.sh"
export PANEL_RECOVERY_COMMON="$SCRIPT_DIR/../panel/backend/vpn-recovery-common.sh"
export PANEL_EXCLUSIONS_WORKER="$TEST_ROOT/missing-worker"
export PANEL_SCHEDULER_FILE="$TEST_ROOT/scheduler.json"
export PANEL_SCHEDULER_EVENT_KEY_FILE="$TEST_ROOT/scheduler-event-key"
export PANEL_SCHEDULER_NOW_HM=12:00
export ADGUARD_VPN_CLI="$TEST_ROOT/bin/adguardvpn-cli"

request() {
  body="$1"
  CONTENT_LENGTH="${#body}" REQUEST_METHOD=POST "$API" <<EOF | awk 'BEGIN { body=0 } { sub(/\r$/, "") } body { print } /^$/ { body=1 }'
$body
EOF
}

today="$(date +%F)"
cat > "$TEST_ROOT/state/exclusions/state.json" <<EOF
{"general_url":"https://example.test/general.txt","selective_url":"","schedule":"03:53","last_scheduled_date":"$today"}
EOF
printf '%s\n' '{"version":1,"schedule":"03:53","decision":"already_completed"}' > "$PANEL_SCHEDULER_FILE"
printf '%s\n' old > "$PANEL_SCHEDULER_EVENT_KEY_FILE"

changed="$(request '{"action":"exclusions.sync.schedule.set","schedule":"04:00"}')"
printf '%s' "$changed" | jq -e '.ok == true and .data.changed == true and .data.previous_schedule == "03:53" and .data.decision == "schedule_changed"' >/dev/null
printf '%s' "$changed" | jq -e --arg today "$today" '.data.next_attempt_at != ($today + "T04:00:00")' >/dev/null
jq -e '.schedule == "04:00" and .last_scheduled_date == null' "$TEST_ROOT/state/exclusions/state.json" >/dev/null
[ ! -e "$PANEL_SCHEDULER_FILE" ]
[ ! -e "$PANEL_SCHEDULER_EVENT_KEY_FILE" ]

state_temp="$TEST_ROOT/state/exclusions/state.tmp"
jq --arg today "$today" '.last_scheduled_date=$today' "$TEST_ROOT/state/exclusions/state.json" > "$state_temp"
mv "$state_temp" "$TEST_ROOT/state/exclusions/state.json"
unchanged="$(request '{"action":"exclusions.sync.schedule.set","schedule":"04:00"}')"
printf '%s' "$unchanged" | jq -e '.ok == true and .data.changed == false and .data.decision == "schedule_unchanged"' >/dev/null
jq -e --arg today "$today" '.schedule == "04:00" and .last_scheduled_date == $today' "$TEST_ROOT/state/exclusions/state.json" >/dev/null
[ "$(grep -h -c '"event":"exclusions.schedule.save"' "$TEST_ROOT/state"/activity-????-??-??.jsonl)" -eq 1 ]

future="$(request '{"action":"exclusions.sync.schedule.set","schedule":"18:00"}')"
printf '%s' "$future" | jq -e --arg today "$today" '.ok == true and .data.changed == true and .data.next_attempt_at == ($today + "T18:00:00")' >/dev/null
jq -e '.schedule == "18:00" and .last_scheduled_date == null' "$TEST_ROOT/state/exclusions/state.json" >/dev/null

sync_get="$(request '{"action":"exclusions.sync.get"}')"
printf '%s' "$sync_get" | jq -e '.ok == true and .data.status.version == 2 and .data.scheduler.version == 1 and .data.scheduler.decision == "awaiting_check" and .data.scheduler.schedule == "18:00" and .data.scheduler.next_attempt_at != null' >/dev/null
grep -E '"event":"exclusions.schedule.save".*"previous_schedule":"03:53".*"daily_guard_reset":true' "$TEST_ROOT/state"/activity-????-??-??.jsonl >/dev/null

printf 'exclusions API scheduler fixtures: OK\n'
