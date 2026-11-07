#!/usr/bin/env sh
set -eu
[ -n "${PANEL_V2_EXTRA_PATH:-}" ] && PATH="$PANEL_V2_EXTRA_PATH:$PATH"
export PATH

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
WORKER_SOURCE="$SCRIPT_DIR/../panel/backend/exclusions-sync.sh"
URL_HELPER_SOURCE="$SCRIPT_DIR/../panel/backend/exclusions-url.sh"
FIXTURE="$SCRIPT_DIR/fixtures/exclusions-source.txt"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/adguard-vpn-panel-v2-test.XXXXXX")"
cleanup_test() { if [ "${KEEP_TEST_ROOT:-0}" = 1 ]; then printf 'fixture state kept at %s\n' "$TEST_ROOT" >&2; else rm -rf "$TEST_ROOT"; fi; }
trap cleanup_test EXIT HUP INT TERM

mkdir -p "$TEST_ROOT/state/exclusions" "$TEST_ROOT/fake-cli"
awk '{ printf "%s\r\n", $0 } END { printf "example.com\r\n" }' "$FIXTURE" > "$TEST_ROOT/source.txt"
WORKER="$TEST_ROOT/exclusions-sync.sh"
URL_HELPER="$TEST_ROOT/exclusions-url.sh"
sed '1c\#!/usr/bin/env sh' "$WORKER_SOURCE" > "$WORKER"
sed '1c\#!/usr/bin/env sh' "$URL_HELPER_SOURCE" > "$URL_HELPER"
chmod 755 "$WORKER"

cat > "$TEST_ROOT/fake-cli/adguardvpn-cli" <<'EOF'
#!/usr/bin/env sh
set -eu
set -f
mode_file() { printf '%s/%s.txt' "$FAKE_CLI_DIR" "$1"; }
mode="${5:-general}"
[ "${FAKE_CLI_DELAY:-0}" = 0 ] || sleep "$FAKE_CLI_DELAY"
case "${1:-}:${2:-}" in
  site-exclusions:show)
    mode="${4:-general}"
    upper="$(printf '%s' "$mode" | tr 'a-z' 'A-Z')"
    printf 'Exclusions for %s mode:\n' "$upper"
    cat "$(mode_file "$mode")" 2>/dev/null || true
    [ "${FAKE_CLI_BAD_SHOW:-0}" = 0 ] || printf '%s\n' 'unexpected CLI footer'
    ;;
  site-exclusions:add)
    target="$(mode_file "$mode")"; touch "$target"
    for item in ${3:-}; do printf '%s\n' "$item"; done >> "$target"
    sort -u "$target" -o "$target"
    # Deliberately successful with empty output: worker must verify state.
    ;;
  site-exclusions:remove)
    target="$(mode_file "$mode")"; touch "$target"; temp="$target.tmp"; cp "$target" "$temp"
    for item in ${3:-}; do grep -Fvx "$item" "$temp" > "$target" || true; cp "$target" "$temp"; done
    rm -f "$temp"
    ;;
  site-exclusions:clear)
    : > "$(mode_file "$mode")"
    ;;
  *) exit 64 ;;
esac
if [ "${FAKE_CLI_UPDATE_BANNER:-0}" = 1 ]; then
  if [ "${FAKE_CLI_BANNER_STREAM:-stdout}" = stderr ]; then
    printf '\n%s\n%s\n' '> AdGuard VPN v1.8.2 is now available' 'You can update to the latest version by running `/opt/bin/adguardvpn-cli update`' >&2
  else
    printf '\n%s\n%s\n' '> AdGuard VPN v1.8.2 is now available' 'You can update to the latest version by running `/opt/bin/adguardvpn-cli update`'
  fi
fi
EOF
chmod 755 "$TEST_ROOT/fake-cli/adguardvpn-cli"

cat > "$TEST_ROOT/fake-cli/curl" <<'EOF'
#!/usr/bin/env sh
set -eu
output=''
url=''
while [ "$#" -gt 0 ]; do
  if [ "$1" = --output ]; then output="$2"; shift 2; continue; fi
  url="$1"
  shift
done
[ -n "$output" ]
[ -n "$url" ]
printf '%s\n' "$url" >> "$FAKE_CURL_LOG"
cp "$FAKE_SOURCE_FILE" "$output"
EOF
chmod 755 "$TEST_ROOT/fake-cli/curl"

source_url="file://$TEST_ROOT/source.txt"
case "$(uname -s)" in MINGW*|MSYS*) source_url="file:///$(printf '%s' "$TEST_ROOT/source.txt" | sed 's#^/\([A-Za-z]\)/#\1:/#')" ;; esac
cat > "$TEST_ROOT/state/exclusions/state.json" <<EOF
{"general_url":"$source_url","selective_url":"","schedule":"05:00","last_scheduled_date":null}
EOF

export PANEL_V2_STATE_DIR="$TEST_ROOT/state"
export ADGUARD_VPN_CLI="$TEST_ROOT/fake-cli/adguardvpn-cli"
export PANEL_V2_CURL="$TEST_ROOT/fake-cli/curl"
export PANEL_V2_URL_HELPER="$URL_HELPER"
export PANEL_V2_CLI_OUTPUT_HELPER="$SCRIPT_DIR/../panel/backend/cli-output.sh"
export PANEL_V2_RECOVERY_COMMON="$SCRIPT_DIR/../panel/backend/vpn-recovery-common.sh"
export PANEL_V2_SCHEDULER_FILE="$TEST_ROOT/scheduler.json"
export PANEL_V2_SCHEDULER_EVENT_KEY_FILE="$TEST_ROOT/scheduler-event-key"
export FAKE_CLI_DIR="$TEST_ROOT/fake-cli"
export FAKE_SOURCE_FILE="$TEST_ROOT/source.txt"
export FAKE_CURL_LOG="$TEST_ROOT/curl-urls.txt"
export PANEL_V2_EXTRA_PATH="${PANEL_V2_EXTRA_PATH:-}"
export FAKE_CLI_DELAY=1

enqueue_when_free() {
  requested_type="$1"; attempts=0
  while [ "$attempts" -lt 5 ]; do
    response="$($WORKER enqueue "$requested_type")"
    [ "$(printf '%s' "$response" | jq -r '.accepted')" = true ] && return 0
    attempts=$((attempts+1)); sleep 1
  done
  return 1
}

read_status() {
  attempt=0
  while [ "$attempt" -lt 3 ]; do
    result="$($WORKER status)" && [ -n "$result" ] && { printf '%s' "$result"; return 0; }
    attempt=$((attempt+1))
    sleep 1
  done
  return 1
}

wait_for_idle() {
  attempts=0
  while [ "$attempts" -lt 60 ]; do
    status="$(read_status)"
    [ "$(printf '%s' "$status" | jq -r '.active_job == null')" = true ] && return 0
    attempts=$((attempts+1)); sleep 1
  done
  printf 'worker did not become idle: %s\n' "$status" >&2
  return 1
}

queued="$($WORKER enqueue sync)"
printf '%s' "$queued" | jq -e '.accepted == true and .status.active_job != null' >/dev/null || { printf 'unexpected initial queue response: %s\n' "$queued" >&2; exit 1; }
duplicate="$($WORKER enqueue sync)"
printf '%s' "$duplicate" | jq -e '.accepted == false and .already_running == true and .status.active_job != null' >/dev/null || { printf 'unexpected duplicate queue response: %s\n' "$duplicate" >&2; exit 1; }

i=0
while [ "$i" -lt 60 ]; do
  status="$(read_status)"
  [ "$(printf '%s' "$status" | jq -r '.active_job == null')" = true ] && break
  i=$((i+1)); sleep 1
done
printf '%s' "$status" | jq -e '.last_job.result == "success" and .last_job.failed == 0 and .last_job.warnings > 0 and .modes.general.state == "synchronized" and .modes.general.last_attempt.source_lines == 3 and .modes.general.last_attempt.cli_lines_after == 3' >/dev/null
grep -Fx '*.example.com' "$TEST_ROOT/fake-cli/general.txt" >/dev/null
printf 'fixture: verified wildcard synchronization\n' >&2

export FAKE_CLI_UPDATE_BANNER=1
enqueue_when_free sync
wait_for_idle
status="$(read_status)"
printf '%s' "$status" | jq -e '.last_job.result == "success" and .last_job.added == 0 and .last_job.removed == 0' >/dev/null
grep -F 'AdGuard VPN v1.8.2 is now available' "$TEST_ROOT/state"/cli-????-??-??.jsonl >/dev/null
export FAKE_CLI_BANNER_STREAM=stderr
enqueue_when_free sync
wait_for_idle
status="$(read_status)"
printf '%s' "$status" | jq -e '.last_job.result == "success" and .last_job.added == 0 and .last_job.removed == 0' >/dev/null
printf '%s\n' 'stale.example' >> "$TEST_ROOT/fake-cli/general.txt"
enqueue_when_free sync
wait_for_idle
status="$(read_status)"
printf '%s' "$status" | jq -e '.last_job.result == "success" and .last_job.removed == 1' >/dev/null
! grep -Fx 'stale.example' "$TEST_ROOT/fake-cli/general.txt" >/dev/null
cp "$TEST_ROOT/fake-cli/general.txt" "$TEST_ROOT/list-before-bad-show.txt"
export FAKE_CLI_BAD_SHOW=1
enqueue_when_free sync
wait_for_idle
status="$(read_status)"
printf '%s' "$status" | jq -e '.last_job.result == "partial" and .last_job.mode_errors == 1' >/dev/null
cmp "$TEST_ROOT/list-before-bad-show.txt" "$TEST_ROOT/fake-cli/general.txt"
unset FAKE_CLI_BAD_SHOW
printf 'fixture: verified update notice in both streams and unknown footer rejection\n' >&2

first_job="$(printf '%s' "$status" | jq -r '.last_job.job_id')"
rm -f "$TEST_ROOT/state"/activity-????-??-??.jsonl
after_log_clear="$(read_status)"
[ "$(printf '%s' "$after_log_clear" | jq -r '.last_job.job_id')" = "$first_job" ]
printf 'fixture: verified status survives log cleanup\n' >&2

export FAKE_CLI_DELAY=0
enqueue_when_free sync
i=0
while [ "$i" -lt 60 ]; do
  status="$(read_status)"
  [ "$(printf '%s' "$status" | jq -r '.active_job == null')" = true ] && break
  i=$((i+1)); sleep 1
done
printf '%s' "$status" | jq -e '.last_job.result == "success" and .last_job.added == 0 and .last_job.removed == 0 and .modes.general.last_attempt.planned_add == 0 and .modes.general.last_attempt.planned_remove == 0' >/dev/null
printf 'fixture: verified empty second diff\n' >&2

today="$(date +%F)"
state_temp="$TEST_ROOT/state/exclusions/state.schedule.json"
jq '.schedule="23:59" | .last_scheduled_date=null' "$TEST_ROOT/state/exclusions/state.json" > "$state_temp"
mv "$state_temp" "$TEST_ROOT/state/exclusions/state.json"
[ -z "$(PANEL_V2_SCHEDULER_NOW_HM=12:00 "$WORKER" scheduled)" ]
jq -e --arg today "$today" '.decision == "waiting_time" and .schedule == "23:59" and .next_attempt_at == ($today + "T23:59:00")' "$PANEL_V2_SCHEDULER_FILE" >/dev/null
printf 'fixture: verified future schedule waits\n' >&2

jq '.schedule="00:00" | .last_scheduled_date=null' "$TEST_ROOT/state/exclusions/state.json" > "$state_temp"
mv "$state_temp" "$TEST_ROOT/state/exclusions/state.json"
export FAKE_CLI_DELAY=2
manual_busy="$($WORKER enqueue sync)"
printf '%s' "$manual_busy" | jq -e '.accepted == true' >/dev/null
scheduled_busy="$($WORKER scheduled)"
printf '%s' "$scheduled_busy" | jq -e '.accepted == false and .already_running == true' >/dev/null
[ "$(jq -r '.last_scheduled_date // empty' "$TEST_ROOT/state/exclusions/state.json")" = '' ]
jq -e '.decision == "deferred_busy" and .schedule == "00:00" and .next_attempt_at != null and .checked_at != null' "$PANEL_V2_SCHEDULER_FILE" >/dev/null
busy_events_before="$(grep -h -c '"decision":"deferred_busy"' "$TEST_ROOT/state"/activity-????-??-??.jsonl || true)"
scheduled_busy_repeat="$($WORKER scheduled)"
printf '%s' "$scheduled_busy_repeat" | jq -e '.accepted == false and .already_running == true' >/dev/null
busy_events_after="$(grep -h -c '"decision":"deferred_busy"' "$TEST_ROOT/state"/activity-????-??-??.jsonl || true)"
[ "$busy_events_before" = "$busy_events_after" ]
wait_for_idle

export FAKE_CLI_DELAY=0
scheduled_started="$($WORKER scheduled)"
printf '%s' "$scheduled_started" | jq -e '.accepted == true and .status.active_job.trigger == "scheduled"' >/dev/null
[ "$(jq -r '.last_scheduled_date' "$TEST_ROOT/state/exclusions/state.json")" = "$today" ]
wait_for_idle
printf '%s' "$status" | jq -e '.last_job.result == "success" and .last_job.trigger == "scheduled"' >/dev/null
scheduled_job="$(printf '%s' "$status" | jq -r '.last_job.job_id')"
[ -z "$($WORKER scheduled)" ]
jq -e '.decision == "already_completed" and .last_scheduled_date == $today and .next_attempt_at != null' --arg today "$today" "$PANEL_V2_SCHEDULER_FILE" >/dev/null
[ "$(grep -h -c '"decision":"already_completed"' "$TEST_ROOT/state"/activity-????-??-??.jsonl 2>/dev/null || true)" = 0 ]
[ -z "$($WORKER scheduled)" ]
[ "$(grep -h -c '"decision":"already_completed"' "$TEST_ROOT/state"/activity-????-??-??.jsonl 2>/dev/null || true)" = 0 ]
after_repeat="$(read_status)"
[ "$(printf '%s' "$after_repeat" | jq -r '.last_job.job_id')" = "$scheduled_job" ]
grep -E '"event":"exclusions.sync".*"trigger":"scheduled"' "$TEST_ROOT/state"/activity-????-??-??.jsonl >/dev/null
printf 'fixture: verified scheduled retry, trigger, and once-per-day guard\n' >&2

gist_sha='BD0ABAA091A14C25450D4AD9C94D7233A648259E'
gist_input="https://gist.githubusercontent.com/SergKuzenGpt/3bb2a7a239e7255e063e00ee5abcac80/raw/$gist_sha/general.txt?foo=1&_=old&bar=2#section"
state_temp="$TEST_ROOT/state/exclusions/state.gist.json"
jq --arg url "$gist_input" '.general_url=$url' "$TEST_ROOT/state/exclusions/state.json" > "$state_temp"
mv "$state_temp" "$TEST_ROOT/state/exclusions/state.json"

enqueue_when_free sync
i=0
while [ "$i" -lt 60 ]; do
  status="$(read_status)"
  [ "$(printf '%s' "$status" | jq -r '.active_job == null')" = true ] && break
  i=$((i+1)); sleep 1
done
printf '%s' "$status" | jq -e '.last_job.result == "success"' >/dev/null
first_gist_url="$(tail -n 1 "$FAKE_CURL_LOG")"
case "$first_gist_url" in
  'https://gist.githubusercontent.com/SergKuzenGpt/3bb2a7a239e7255e063e00ee5abcac80/raw/general.txt?foo=1&bar=2&_='*'#section') ;;
  *) printf 'unexpected normalized Gist download URL: %s\n' "$first_gist_url" >&2; exit 1 ;;
esac
[ "$(printf '%s' "$first_gist_url" | awk -F'_=' '{print NF-1}')" -eq 1 ]
[ "$(jq -r '.general_url' "$TEST_ROOT/state/exclusions/state.json")" = 'https://gist.githubusercontent.com/SergKuzenGpt/3bb2a7a239e7255e063e00ee5abcac80/raw/general.txt?foo=1&bar=2#section' ]

enqueue_when_free sync
i=0
while [ "$i" -lt 60 ]; do
  status="$(read_status)"
  [ "$(printf '%s' "$status" | jq -r '.active_job == null')" = true ] && break
  i=$((i+1)); sleep 1
done
printf '%s' "$status" | jq -e '.last_job.result == "success"' >/dev/null
second_gist_url="$(tail -n 1 "$FAKE_CURL_LOG")"
[ "$second_gist_url" != "$first_gist_url" ]
printf 'fixture: verified Gist normalization, migration, and unique cache busting\n' >&2

enqueue_when_free clear
i=0
while [ "$i" -lt 60 ]; do
  status="$(read_status)"
  [ "$(printf '%s' "$status" | jq -r '.active_job == null')" = true ] && break
  i=$((i+1)); sleep 1
done
printf '%s' "$status" | jq -e '.last_job.type == "clear" and .last_job.result == "success" and .modes.general.state == "cleared" and .modes.general.last_attempt.type == "clear" and .modes.general.last_sync.source_lines == 3' >/dev/null
[ ! -s "$TEST_ROOT/fake-cli/general.txt" ]
printf 'fixture: verified clear and preserved sync history\n' >&2

enqueue_when_free sync
i=0
while [ "$i" -lt 60 ]; do
  status="$(read_status)"
  [ "$(printf '%s' "$status" | jq -r '.active_job == null')" = true ] && break
  i=$((i+1)); sleep 1
done
printf '%s' "$status" | jq -e '.last_job.result == "success" and .modes.general.state == "synchronized" and .modes.general.last_attempt.cli_lines_after == 3' >/dev/null
printf 'fixture: verified restore after clear\n' >&2

printf '<!doctype html>\n<html><body>error</body></html>\n' > "$TEST_ROOT/source.txt"
enqueue_when_free sync
i=0
while [ "$i" -lt 60 ]; do
  status="$(read_status)"
  [ "$(printf '%s' "$status" | jq -r '.active_job == null')" = true ] && break
  i=$((i+1)); sleep 1
done
printf '%s' "$status" | jq -e '.last_job.result == "partial" and .last_job.mode_errors == 1 and .modes.general.state == "unverified" and .modes.general.last_sync.source_lines == 3' >/dev/null
[ "$(wc -l < "$TEST_ROOT/fake-cli/general.txt" | tr -d ' ')" -eq 3 ]

printf 'exclusions-sync fixtures: OK\n'
