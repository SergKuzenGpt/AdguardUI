#!/usr/bin/env sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
API_SOURCE="$SCRIPT_DIR/../panel/cgi/adguard-vpn-api.cgi"
URL_HELPER_SOURCE="$SCRIPT_DIR/../panel/backend/exclusions-url.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/adguard-vpn-panel-login-test.XXXXXX")"
cleanup_test() { rm -rf "$TEST_ROOT"; }
trap cleanup_test EXIT HUP INT TERM

mkdir -p "$TEST_ROOT/state" "$TEST_ROOT/bin"
API="$TEST_ROOT/adguard-vpn-api.cgi"
URL_HELPER="$TEST_ROOT/exclusions-url.sh"
sed '1c\#!/usr/bin/env sh' "$API_SOURCE" > "$API"
sed '1c\#!/usr/bin/env sh' "$URL_HELPER_SOURCE" > "$URL_HELPER"
chmod 755 "$API"

cat > "$TEST_ROOT/bin/adguardvpn-cli" <<'EOF'
#!/usr/bin/env sh
set -eu
case "${1:-}" in
  login)
    printf '%s\n' 'You need to authorize in your browser. The following link will be available for 1799 seconds: https://example.test/device_code?user_code=TEST-CODE'
    printf '%s\n' 'Next check in 19s'
    IFS= read -r command
    [ "$command" = s ]
    printf '%s\n' 'Successfully Logged in'
    printf '%s\n' 'You are now logged in.'
    printf '\n%s\n%s\n' '> AdGuard VPN v1.8.2 is now available' 'You can update to the latest version by running `/opt/bin/adguardvpn-cli update`' >&2
    ;;
  *) exit 64 ;;
esac
EOF
chmod 755 "$TEST_ROOT/bin/adguardvpn-cli"

export PANEL_STATE_DIR="$TEST_ROOT/state"
export PANEL_URL_HELPER="$URL_HELPER"
export PANEL_CLI_OUTPUT_HELPER="$SCRIPT_DIR/../panel/backend/cli-output.sh"
export PANEL_SNAPSHOT_COMMON="$SCRIPT_DIR/../panel/backend/snapshot-refresh-common.sh"
export PANEL_RECOVERY_COMMON="$SCRIPT_DIR/../panel/backend/vpn-recovery-common.sh"
export PANEL_EXCLUSIONS_WORKER="$TEST_ROOT/missing-worker"
export ADGUARD_VPN_CLI="$TEST_ROOT/bin/adguardvpn-cli"

request() {
  body="$1"
  CONTENT_LENGTH="${#body}" REQUEST_METHOD=POST "$API" <<EOF | awk 'BEGIN { response=0 } { sub(/\r$/, "") } response { print } /^$/ { response=1 }'
$body
EOF
}

started="$(request '{"action":"auth.login.start"}')"
printf '%s' "$started" | jq -e '.ok == true and .data.running == true and .data.exit_code == null and .data.outcome == "pending"' >/dev/null

attempt=0
status=''
while [ "$attempt" -lt 20 ]; do
  status="$(request '{"action":"auth.login.status"}')"
  printf '%s' "$status" | jq -e '.ok == true and .data.login_url != null and .data.speed_up_available == true and .data.expires_at_ms != null and .data.next_check_at_ms != null' >/dev/null 2>&1 && break
  attempt=$((attempt + 1))
  sleep 0.1
done
[ "$attempt" -lt 20 ]

speed="$(request '{"action":"auth.login.speed"}')"
printf '%s' "$speed" | jq -e '.ok == true and (.data.outcome == "pending" or .data.outcome == "authenticated")' >/dev/null
attempt=0
while [ "$attempt" -lt 20 ]; do
  completed="$(request '{"action":"auth.login.status"}')"
  printf '%s' "$completed" | jq -e '.ok == true and .data.outcome == "authenticated" and .data.exit_code == 0' >/dev/null 2>&1 && break
  attempt=$((attempt + 1))
  sleep 0.1
done
[ "$attempt" -lt 20 ]

inactive="$(request '{"action":"auth.login.speed"}')"
printf '%s' "$inactive" | jq -e '.ok == false and .error.code == "LOGIN_NOT_ACTIVE"' >/dev/null

printf 'login API fixtures: OK\n'
