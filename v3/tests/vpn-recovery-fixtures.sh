#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d /tmp/adguard-vpn-recovery-test.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/state" "$TMP/bin"
export PANEL_V2_STATE_DIR="$TMP/state"
export PANEL_V2_RECOVERY_DIR="$TMP/recovery"
export PANEL_V2_LOCK_DIR="$TMP/operation.lock"
export PANEL_V2_RECOVERY_COMMON="$ROOT/panel/backend/vpn-recovery-common.sh"
export PANEL_V2_CLI_OUTPUT_HELPER="$ROOT/panel/backend/cli-output.sh"
export PANEL_V2_SNAPSHOT_COMMON="$ROOT/panel/backend/snapshot-refresh-common.sh"
export PANEL_V2_URL_HELPER="$ROOT/panel/backend/exclusions-url.sh"
export ADGUARD_VPN_CLI="$TMP/bin/adguardvpn-cli"
JQ_DIR="$(dirname "$(command -v jq)")"
export PANEL_V2_EXTRA_PATH="$TMP/bin:$JQ_DIR"
export FAKE_ROOT="$TMP"
WORKER="$ROOT/panel/backend/vpn-recovery.sh"
API="$TMP/vpn.cgi"
sed '1c\#!/usr/bin/env sh' "$ROOT/panel/cgi/adguard-vpn-api.cgi" > "$API"
chmod 755 "$API"

cat > "$ADGUARD_VPN_CLI" <<'EOF'
#!/usr/bin/env sh
set -eu
mode="$(cat "$FAKE_ROOT/mode")"
case "${1:-}" in
  status)
    printf 'status\n' >> "$FAKE_ROOT/calls"
    case "$mode" in
      connected) printf 'Connected to BRATISLAVA in TUN mode, running on tun0\n' ;;
      disconnected) printf 'VPN is disconnected\n' ;;
      reconnecting) printf 'Reconnecting to BRATISLAVA in TUN mode, running on tun0\n' ;;
      error) printf 'status failed\n' >&2; exit 1 ;;
      unknown) printf 'unrecognized output\n' ;;
    esac
    ;;
  connect)
    printf 'connect %s\n' "$*" >> "$FAKE_ROOT/calls"
    if [ -e "$FAKE_ROOT/cli-running" ]; then printf 'overlap\n' >> "$FAKE_ROOT/collisions"; fi
    : > "$FAKE_ROOT/cli-running"
    if [ -f "$FAKE_ROOT/block-connect" ]; then
      while [ ! -f "$FAKE_ROOT/release-connect" ]; do /bin/sleep 0.02; done
    fi
    count="$(grep -c '^connect ' "$FAKE_ROOT/calls")"
    target="$(cat "$FAKE_ROOT/success-at")"
    if [ "$count" -ge "$target" ]; then
      printf connected > "$FAKE_ROOT/mode"
      printf 'Successfully Connected to BRATISLAVA\n'
      rm -f "$FAKE_ROOT/cli-running"
      exit 0
    fi
    printf 'mock connect failure\n' >&2
    [ ! -f "$FAKE_ROOT/recover-after-failure" ] || printf connected > "$FAKE_ROOT/mode"
    rm -f "$FAKE_ROOT/cli-running"
    exit 1
    ;;
  disconnect)
    printf 'disconnect\n' >> "$FAKE_ROOT/calls"
    [ ! -e "$FAKE_ROOT/cli-running" ] || printf 'overlap\n' >> "$FAKE_ROOT/collisions"
    printf disconnected > "$FAKE_ROOT/mode"
    if [ -f "$FAKE_ROOT/fail-disconnect" ]; then exit 1; fi
    printf 'Successfully Disconnected\n'
    ;;
  *) exit 64 ;;
esac
EOF
cat > "$TMP/bin/sleep" <<'EOF'
#!/usr/bin/env sh
printf '%s\n' "$1" >> "$FAKE_ROOT/sleeps"
if [ -f "$FAKE_ROOT/hold-retry" ]; then
  while [ ! -f "$PANEL_V2_RECOVERY_DIR/cancel" ]; do /bin/sleep 0.02; done
fi
[ ! -f "$FAKE_ROOT/block-connect" ] || /bin/sleep 0.01
EOF
chmod 755 "$ADGUARD_VPN_CLI" "$TMP/bin/sleep"

request() {
  body="$1"
  CONTENT_LENGTH="${#body}" REQUEST_METHOD=POST "$API" <<EOF | awk 'BEGIN { response=0 } { sub(/\r$/, "") } response { print } /^$/ { response=1 }'
$body
EOF
}
reset_case() {
  : > "$TMP/calls"
  : > "$TMP/sleeps"
  : > "$TMP/collisions"
  rm -f "$TMP/block-connect" "$TMP/release-connect" "$TMP/hold-retry" "$TMP/fail-disconnect" "$TMP/recover-after-failure" "$TMP/state/vpn-status-recovery.json"
  printf disconnected > "$TMP/mode"
  printf '%s' "${1:-99}" > "$TMP/success-at"
}
connect_count() { grep -c '^connect ' "$TMP/calls" || true; }
wait_for_file() {
  for i in {1..250}; do
    [ -e "$1" ] && return 0
    /bin/sleep 0.02
  done
  echo "Timed out waiting for $1" >&2
  return 1
}
wait_for_nonempty() {
  for i in {1..250}; do
    [ -s "$1" ] && return 0
    /bin/sleep 0.02
  done
  echo "Timed out waiting for content in $1" >&2
  return 1
}

reset_case
[ "$(request '{"action":"vpn.status.get"}' | jq -r '.data.connected')" = false ]
sh "$WORKER" scheduled
[ "$(connect_count)" = 0 ]
printf invalid > "$TMP/state/vpn-intent"
sh "$WORKER" scheduled
[ "$(connect_count)" = 0 ]

reset_case 1
printf '%s\n' '{"schema_version":1,"attempt_count":2,"next_attempt_at":null,"last_attempt":{"at":1800000000,"result":"unconfirmed"},"stopped":true}' > "$TMP/state/vpn-status-recovery.json"
request '{"action":"vpn.connect.last"}' | jq -e '.ok == true' >/dev/null
[ "$(cat "$TMP/state/vpn-intent")" = active ]
[ ! -e "$TMP/state/vpn-status-recovery.json" ]
sh "$WORKER" scheduled
[ "$(connect_count)" = 1 ]
[ ! -s "$TMP/sleeps" ]

reset_case 2
sh "$WORKER" scheduled
[ "$(connect_count)" = 2 ]
[ "$(wc -l < "$TMP/sleeps" | tr -d ' ')" = 15 ]
[ "$(cat "$TMP/state/vpn-intent")" = active ]
request '{"action":"vpn.disconnect"}' | jq -e '.ok == true' >/dev/null
[ "$(cat "$TMP/state/vpn-intent")" = disabled ]
reset_case 99
printf active > "$TMP/state/vpn-intent"
: > "$TMP/recover-after-failure"
sh "$WORKER" scheduled
[ "$(connect_count)" = 1 ]
[ "$(cat "$TMP/state/vpn-intent")" = active ]
printf disabled > "$TMP/state/vpn-intent"
reset_case
sh "$WORKER" scheduled
[ "$(connect_count)" = 0 ]

reset_case 99
printf '%s\n' '{"schema_version":1,"attempt_count":2,"next_attempt_at":null,"last_attempt":{"at":1800000000,"result":"unconfirmed"},"stopped":true}' > "$TMP/state/vpn-status-recovery.json"
request '{"action":"vpn.connect.fastest"}' | jq -e '.ok == false' >/dev/null
[ "$(cat "$TMP/state/vpn-intent")" = suspended ]
[ -e "$TMP/state/vpn-status-recovery.json" ]
reset_case 1
request '{"action":"vpn.connect.last"}' | jq -e '.ok == true' >/dev/null
[ "$(cat "$TMP/state/vpn-intent")" = active ]
for mode in error unknown; do
  reset_case 1
  printf %s "$mode" > "$TMP/mode"
  sh "$WORKER" scheduled
  [ "$(connect_count)" = 0 ]
done

reset_case 99
sh "$WORKER" scheduled
[ "$(connect_count)" = 3 ]
[ "$(wc -l < "$TMP/sleeps" | tr -d ' ')" = 615 ]
[ "$(cat "$TMP/state/vpn-intent")" = suspended ]
reset_case
sh "$WORKER" scheduled
[ "$(connect_count)" = 0 ]
# A new successful manual connection starts a fresh process-local cycle.
reset_case 1
request '{"action":"vpn.connect.last"}' | jq -e '.ok == true' >/dev/null
reset_case 99
: > "$TMP/hold-retry"
sh "$WORKER" scheduled & worker_pid=$!
wait_for_nonempty "$TMP/sleeps"
request '{"action":"vpn.disconnect"}' | jq -e '.ok == true' >/dev/null
wait "$worker_pid"
[ "$(connect_count)" = 1 ]
[ "$(cat "$TMP/state/vpn-intent")" = disabled ]
[ ! -s "$TMP/collisions" ]

reset_case 1
request '{"action":"vpn.connect.last"}' | jq -e '.ok == true' >/dev/null
reset_case 99
: > "$TMP/block-connect"
sh "$WORKER" scheduled & worker_pid=$!
wait_for_file "$TMP/cli-running"
request '{"action":"vpn.disconnect"}' > "$TMP/manual-response" & manual_pid=$!
wait_for_file "$TMP/recovery/cancel"
: > "$TMP/release-connect"
wait "$manual_pid"
wait "$worker_pid"
jq -e '.ok == true' "$TMP/manual-response" >/dev/null
[ "$(connect_count)" = 1 ]
[ "$(cat "$TMP/state/vpn-intent")" = disabled ]
[ ! -s "$TMP/collisions" ]

reset_case 1
request '{"action":"vpn.connect.last"}' | jq -e '.ok == true' >/dev/null
: > "$TMP/fail-disconnect"
request '{"action":"vpn.disconnect"}' | jq -e '.ok == false' >/dev/null
[ "$(cat "$TMP/state/vpn-intent")" = disabled ]

grep -q 'vpn.recovery.disconnected' "$TMP/state"/activity-????-??-??.jsonl
grep -q 'vpn.recovery.restored' "$TMP/state"/activity-????-??-??.jsonl
grep -q 'vpn.recovery.suspended' "$TMP/state"/activity-????-??-??.jsonl
grep -q 'vpn.recovery.cancelled' "$TMP/state"/activity-????-??-??.jsonl
echo 'vpn recovery fixtures: OK'
