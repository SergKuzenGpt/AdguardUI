#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
command -v jq >/dev/null 2>&1 || { echo 'vpn status recovery fixtures require jq' >&2; exit 2; }
TMP="$(mktemp -d /tmp/adguard-vpn-status-test.XXXXXX)"
case "$TMP" in /tmp/adguard-vpn-status-test.*) ;; *) exit 2 ;; esac
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/state"
export FAKE_ROOT="$TMP" PANEL_V2_STATE_DIR="$TMP/state" PANEL_V2_RECOVERY_DIR="$TMP/recovery" PANEL_V2_LOCK_DIR="$TMP/operation.lock"
export PANEL_V2_RECOVERY_COMMON="$ROOT/panel/backend/vpn-recovery-common.sh" PANEL_V2_CLI_OUTPUT_HELPER="$ROOT/panel/backend/cli-output.sh"
export ADGUARD_VPN_CLI="$TMP/bin/adguardvpn-cli" PANEL_V2_EXTRA_PATH="$TMP/bin:$(dirname "$(command -v jq)")"
WORKER="$ROOT/panel/backend/vpn-recovery.sh"

cat > "$TMP/bin/date" <<'EOF'
#!/bin/sh
[ "$1" != +%s ] || { cat "$FAKE_ROOT/now"; exit; }
/bin/date "$@"
EOF
cat > "$ADGUARD_VPN_CLI" <<'EOF'
#!/bin/sh
case "$1" in
  status)
    echo status >> "$FAKE_ROOT/calls"
    case "$(cat "$FAKE_ROOT/mode")" in
      connected) echo 'Connected to BRATISLAVA in TUN mode, running on tun0' ;;
      unavailable) echo 'VPN active, but status unavailable'; echo 'You can disconnect by running adguardvpn-cli disconnect'; exit 10 ;;
      wrong10) echo 'Another error'; exit 10 ;;
      same0) echo 'VPN active, but status unavailable' ;;
      auth10) echo 'VPN active, but status unavailable'; echo 'Please log in'; exit 10 ;;
      auth) echo 'Please log in' >&2; exit 1 ;;
      error) echo 'CLI failed' >&2; exit 1 ;;
      disconnected) echo 'VPN is disconnected' ;;
    esac ;;
  connect)
    echo connect >> "$FAKE_ROOT/calls"
    case "$(cat "$FAKE_ROOT/outcome")" in
      success) printf connected > "$FAKE_ROOT/mode"; echo 'Successfully Connected to BRATISLAVA' ;;
      stay) echo 'Successfully Connected to BRATISLAVA' ;;
      fail) echo 'Connect failed' >&2; exit 1 ;;
      failbutconnected) printf connected > "$FAKE_ROOT/mode"; echo 'Connect failed' >&2; exit 1 ;;
      failtoerror) printf error > "$FAKE_ROOT/mode"; echo 'Connect failed' >&2; exit 1 ;;
      failfromdisconnected) printf unavailable > "$FAKE_ROOT/mode"; echo 'Connect failed' >&2; exit 1 ;;
    esac ;;
esac
EOF
cat > "$TMP/bin/sleep" <<'EOF'
#!/bin/sh
echo "$1" >> "$FAKE_ROOT/sleeps"
if [ -f "$FAKE_ROOT/transient" ]; then printf connected > "$FAKE_ROOT/mode"; rm -f "$FAKE_ROOT/transient"; fi
if [ -f "$FAKE_ROOT/hold-sleep" ]; then
  : > "$FAKE_ROOT/sleep-started"
  while [ ! -f "$FAKE_ROOT/recovery/cancel" ]; do /bin/sleep 0.02; done
fi
EOF
cat > "$TMP/bin/timeout" <<'EOF'
#!/bin/sh
case " $* " in *' status '*) [ ! -f "$FAKE_ROOT/status-timeout" ] || exit 124 ;; esac
/usr/bin/timeout "$@"
EOF
chmod +x "$TMP/bin/"*
run() { sh "$WORKER" scheduled; }
tick() { printf '%s' "$(( $(cat "$TMP/now") + $1 ))" > "$TMP/now"; }
connect_count() { grep -c '^connect$' "$TMP/calls" 2>/dev/null || true; }
check() { jq -e "$1" "$TMP/state/vpn-status-recovery.json" >/dev/null; }
reset_case() {
  rm -f "$TMP/state/vpn-status-recovery.json" "$TMP/status-timeout" "$TMP/transient" "$TMP/hold-sleep" "$TMP/sleep-started"
  : > "$TMP/calls"; : > "$TMP/sleeps"
  printf 1800000000 > "$TMP/now"
  printf active > "$TMP/state/vpn-intent"
  printf unavailable > "$TMP/mode"
  printf '%s' "${1:-stay}" > "$TMP/outcome"
}

reset_case
: > "$TMP/transient"
run
[ "$(connect_count)" = 0 ]
[ ! -e "$TMP/state/vpn-status-recovery.json" ]

reset_case
run
[ "$(connect_count)" = 1 ]
[ "$(wc -l < "$TMP/sleeps" | tr -d ' ')" = 10 ]
check '.attempt_count == 1 and .last_attempt.result == "unconfirmed" and .next_attempt_at == 1800000600 and .stopped == false'
tick 599; run; [ "$(connect_count)" = 1 ]
tick 1; run; [ "$(connect_count)" = 2 ]
check '.attempt_count == 2 and .stopped == true and .next_attempt_at == null'
tick 3600; run; [ "$(connect_count)" = 2 ]

STATE_DIR="$TMP/state"; . "$PANEL_V2_RECOVERY_COMMON"
vpn_status_recovery_reset
printf success > "$TMP/outcome"
run; [ "$(connect_count)" = 3 ]
[ ! -e "$TMP/state/vpn-status-recovery.json" ]

reset_case failbutconnected
run; [ "$(connect_count)" = 1 ]
[ ! -e "$TMP/state/vpn-status-recovery.json" ]

reset_case failtoerror
run; [ "$(connect_count)" = 1 ]
check '.attempt_count == 1 and .last_attempt.cli_status == "unknown"'
tick 600; run; [ "$(connect_count)" = 1 ]

for mode in wrong10 same0 auth10 auth error; do
  reset_case success; printf %s "$mode" > "$TMP/mode"
  run; [ "$(connect_count)" = 0 ]
done
reset_case success; : > "$TMP/status-timeout"
run; [ "$(connect_count)" = 0 ]

reset_case success
printf 'invalid json\n' > "$TMP/state/vpn-status-recovery.json"
run; [ "$(connect_count)" = 0 ]

reset_case success
: > "$TMP/hold-sleep"
run & worker_pid=$!
for i in {1..250}; do [ -f "$TMP/sleep-started" ] && break; /bin/sleep 0.02; done
[ -f "$TMP/sleep-started" ]
vpn_recovery_cancel
vpn_intent_write disabled
wait "$worker_pid"
[ "$(connect_count)" = 0 ]

reset_case success
mkdir "$TMP/operation.lock"
run & worker_pid=$!
/bin/sleep 0.1
[ "$(connect_count)" = 0 ]
vpn_intent_write disabled
rmdir "$TMP/operation.lock"
wait "$worker_pid"
[ "$(connect_count)" = 0 ]

reset_case success
mkdir "$TMP/state/cli-update.lock"
run & worker_pid=$!
/bin/sleep 0.1
[ "$(connect_count)" = 0 ]
vpn_intent_write disabled
rmdir "$TMP/state/cli-update.lock"
wait "$worker_pid"
[ "$(connect_count)" = 0 ]

reset_case stay
printf '%s\n' '{"schema_version":1,"attempt_count":1,"next_attempt_at":null,"last_attempt":{"at":1799999940,"result":"pending"},"stopped":false}' > "$TMP/state/vpn-status-recovery.json"
run; [ "$(connect_count)" = 0 ]
check '.last_attempt.result == "interrupted" and .next_attempt_at == 1800000660'
tick 660; run; [ "$(connect_count)" = 1 ]

reset_case stay
printf '%s\n' '{"schema_version":1,"attempt_count":2,"next_attempt_at":null,"last_attempt":{"at":1799999940,"result":"pending"},"stopped":false}' > "$TMP/state/vpn-status-recovery.json"
run; [ "$(connect_count)" = 0 ]
check '.attempt_count == 2 and .last_attempt.result == "interrupted" and .stopped == true'

reset_case failfromdisconnected
printf disconnected > "$TMP/mode"
run; [ "$(connect_count)" = 1 ]

echo 'vpn status recovery fixtures: OK'
