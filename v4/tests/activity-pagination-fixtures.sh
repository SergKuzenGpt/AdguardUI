#!/usr/bin/env sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
API_SOURCE="$SCRIPT_DIR/../panel/cgi/adguard-vpn-api.cgi"
URL_HELPER_SOURCE="$SCRIPT_DIR/../panel/backend/exclusions-url.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/adguard-vpn-panel-activity-test.XXXXXX")"
cleanup_test() { rm -rf "$TEST_ROOT"; }
trap cleanup_test EXIT HUP INT TERM

mkdir -p "$TEST_ROOT/state" "$TEST_ROOT/bin"
API="$TEST_ROOT/adguard-vpn-api.cgi"
URL_HELPER="$TEST_ROOT/exclusions-url.sh"
sed -e '1c\#!/usr/bin/env sh' -e 's|^export HOME=.*|export HOME="$PANEL_STATE_DIR/profile"|' "$API_SOURCE" > "$API"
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
export PANEL_RECOVERY_COMMON="$SCRIPT_DIR/../panel/backend/vpn-recovery-common.sh"
export PANEL_SNAPSHOT_COMMON="$SCRIPT_DIR/../panel/backend/snapshot-refresh-common.sh"
export PANEL_EXCLUSIONS_WORKER="$TEST_ROOT/missing-worker"
export ADGUARD_VPN_CLI="$TEST_ROOT/bin/adguardvpn-cli"

request() {
  body="$1"
  CONTENT_LENGTH="${#body}" REQUEST_METHOD=POST "$API" <<EOF | awk 'BEGIN { response=0 } { sub(/\r$/, "") } response { print } /^$/ { response=1 }'
$body
EOF
}

today="$(date +%F)"
journal="$TEST_ROOT/state/activity-$today.jsonl"
payload="$(head -c 7000 /dev/zero | tr '\000' x)"
for number in $(seq 1 25); do
  jq -cn --arg payload "$payload" --argjson timestamp_ms "$number" '{kind:"cli",action:"fixture",stdout:$payload,stderr:"",exit_code:0,duration_ms:0,truncated:false,timestamp_ms:$timestamp_ms}' >> "$journal"
done
printf '%s\n' '{not valid json' >> "$journal"

first="$(request '{"action":"activity.list","offset":0}')"
printf '%s' "$first" | jq -e '.ok == true and (.data.entries | length == 10) and .data.next_offset == 10 and .data.has_more == true and .data.entries[0].timestamp_ms == 16 and .data.entries[9].timestamp_ms == 25' >/dev/null

second="$(request '{"action":"activity.list","offset":10}')"
printf '%s' "$second" | jq -e '.ok == true and (.data.entries | length == 10) and .data.next_offset == 20 and .data.has_more == true and .data.entries[0].timestamp_ms == 6 and .data.entries[9].timestamp_ms == 15' >/dev/null

last="$(request '{"action":"activity.list","offset":20}')"
printf '%s' "$last" | jq -e '.ok == true and (.data.entries | length == 5) and .data.next_offset == 25 and .data.has_more == false and .data.entries[0].timestamp_ms == 1 and .data.entries[4].timestamp_ms == 5' >/dev/null

invalid_offset="$(request '{"action":"activity.list","offset":-1}')"
printf '%s' "$invalid_offset" | jq -e '.ok == false and .error.code == "INVALID_OFFSET"' >/dev/null

download="$TEST_ROOT/download.out"
body='{"action":"activity.download"}'
CONTENT_LENGTH="${#body}" REQUEST_METHOD=POST "$API" <<EOF > "$download"
$body
EOF
grep -F 'Content-Type: application/x-ndjson; charset=utf-8' "$download" >/dev/null
grep -F '"timestamp_ms":25' "$download" >/dev/null
grep -F '{not valid json' "$download" >/dev/null

cli_journal="$TEST_ROOT/state/cli-$today.jsonl"
printf '%s\n' '{"kind":"update","event":"started","job_id":"test-update","timestamp_ms":26}' '{"kind":"cli","action":"cli.update","stdout":"complete output","stderr":"","timestamp_ms":27}' > "$cli_journal"
full_download="$TEST_ROOT/full-download.out"
export HTTP_X_PANEL_JOURNAL=1 HTTP_ORIGIN=http://router HTTP_HOST=router
logs=$PANEL_STATE_DIR/profile/.local/share/adguardvpn-cli
mkdir -p "$logs"
echo native > "$logs/app.log"
echo rotated > "$logs/tunnel.log.2"
echo sensitive > "$logs/credentials"
echo sensitive > "$logs/app.log.1.keep"
case "$(uname)" in MINGW*|MSYS*) ;; *) ln -s credentials "$logs/app.log.3";; esac
unpack() {
  offset=$(head -n 5 "$full_download" | wc -c)
  tail -c "+$((offset+1))" "$full_download" > "$TEST_ROOT/archive.tgz"
  tar -xOzf "$TEST_ROOT/archive.tgz" > "$full_download"
  grep -qx native "$full_download"
  grep -qx rotated "$full_download"
  ! grep -q sensitive "$full_download"
}
body='{"action":"journal.download"}'
CONTENT_LENGTH="${#body}" REQUEST_METHOD=POST "$API" <<EOF > "$full_download"
$body
EOF
head -n 2 "$full_download" | grep -F 'Content-Disposition: attachment; filename="adguard-vpn-full-' >/dev/null
unpack
grep -F '"timestamp_ms":25' "$full_download" >/dev/null
grep -F '"job_id":"test-update"' "$full_download" >/dev/null
grep -F '"stdout":"complete output"' "$full_download" >/dev/null
grep -F '{not valid json' "$full_download" >/dev/null

: > "$journal"
for number in $(seq 1 4); do
  jq -cn --arg label "event-$number" --argjson timestamp_ms "$number" '{kind:"event",event:"fixture",label:$label,result:"success",timestamp_ms:$timestamp_ms}' >> "$journal"
  for technical in $(seq 1 20); do
    jq -cn --argjson timestamp_ms "$((number * 100 + technical))" '{kind:"cli",action:"vpn.status.get",timestamp_ms:$timestamp_ms}' >> "$journal"
  done
done
printf '%s\n' '{not valid json' >> "$journal"
before_recent="$(wc -l < "$journal")"
for refresh in $(seq 1 5); do
  recent="$(request '{"action":"activity.recent"}')"
  printf '%s' "$recent" | jq -e '.ok == true and (.data.entries | length == 3) and [.data.entries[].label] == ["event-2","event-3","event-4"]' >/dev/null
done
[ "$(wc -l < "$journal")" -eq "$before_recent" ]
for technical in $(seq 1 40); do
  jq -cn --argjson timestamp_ms "$((500 + technical))" '{kind:"cli",action:"vpn.status.get",timestamp_ms:$timestamp_ms}' >> "$journal"
done
recent="$(request '{"action":"activity.recent"}')"
printf '%s' "$recent" | jq -e '.ok == true and [.data.entries[].label] == ["event-2","event-3","event-4"]' >/dev/null
page="$(request '{"action":"activity.list"}')"
printf '%s' "$page" | jq -e '.ok == true and (.data.entries | length == 10) and all(.data.entries[]; .kind == "cli")' >/dev/null
body='{"action":"journal.download"}'
CONTENT_LENGTH="${#body}" REQUEST_METHOD=POST "$API" <<EOF > "$full_download"
$body
EOF
unpack
grep -F '"label":"event-4"' "$full_download" >/dev/null
grep -F '"timestamp_ms":540' "$full_download" >/dev/null
grep -F '{not valid json' "$full_download" >/dev/null

rm -f "$journal"
days="$(request '{"action":"activity.days"}')"
printf '%s' "$days" | jq -e --arg today "$today" '.data.days | index($today) != null' >/dev/null
rm -f "$cli_journal"

empty="$(request '{"action":"activity.list","offset":0}')"
printf '%s' "$empty" | jq -e '.ok == true and .data.entries == [] and .data.next_offset == 0 and .data.has_more == false' >/dev/null
empty_recent="$(request '{"action":"activity.recent"}')"
printf '%s' "$empty_recent" | jq -e '.ok == true and .data.entries == []' >/dev/null

printf 'activity pagination fixtures: OK\n'
