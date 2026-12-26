#!/usr/bin/env sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/adguard-vpn-panel-notice.XXXXXX")"
trap 'rm -rf "$TEST_ROOT"' EXIT HUP INT TERM
mkdir -p "$TEST_ROOT/state" "$TEST_ROOT/bin"
API="$TEST_ROOT/vpn.cgi"
sed '1c\#!/usr/bin/env sh' "$SCRIPT_DIR/../panel/cgi/adguard-vpn-api.cgi" > "$API"
chmod 755 "$API"
export PANEL_STATE_DIR="$TEST_ROOT/state"
export PANEL_URL_HELPER="$SCRIPT_DIR/../panel/backend/exclusions-url.sh"
export PANEL_CLI_OUTPUT_HELPER="$SCRIPT_DIR/../panel/backend/cli-output.sh"
export PANEL_SNAPSHOT_COMMON="$SCRIPT_DIR/../panel/backend/snapshot-refresh-common.sh"
export PANEL_RECOVERY_COMMON="$SCRIPT_DIR/../panel/backend/vpn-recovery-common.sh"
export ADGUARD_VPN_CLI="$TEST_ROOT/bin/adguardvpn-cli"
export FAKE_CONNECTION_FILE="$TEST_ROOT/connection"
printf connected > "$FAKE_CONNECTION_FILE"

cat > "$ADGUARD_VPN_CLI" <<'EOF'
#!/usr/bin/env sh
set -eu
emit_banner() {
  [ "${FAKE_NOTICE:-1}" = 1 ] || return 0
  if [ "${FAKE_BANNER_STREAM:-stdout}" = stderr ]; then
    printf '\n%s\n%s\n' '> AdGuard VPN v1.8.2 is now available' 'You can update to the latest version by running `/opt/bin/adguardvpn-cli update`' >&2
  else
    printf '\n%s\n%s\n' '> AdGuard VPN v1.8.2 is now available' 'You can update to the latest version by running `/opt/bin/adguardvpn-cli update`'
  fi
}
if [ "${FAKE_FAIL_COMMAND:-}" = "${1:-}" ]; then
  printf 'mock command failure\n' >&2
  emit_banner
  exit 1
fi
case "${1:-}:${2:-}" in
  status:)
    if [ "${FAKE_FAIL_STATUS:-0}" = 1 ]; then
      printf 'status failed\n' >&2
      exit_code=1
    elif [ "${FAKE_RECONNECTING:-0}" = 1 ]; then
      printf 'Reconnecting to BRATISLAVA in TUN mode, running on tun0\n'
      exit_code=0
    elif [ "$(cat "$FAKE_CONNECTION_FILE")" = disconnected ]; then
      printf 'VPN is disconnected\n'
      exit_code=0
    else
      printf 'Connected to BRATISLAVA in TUN mode, running on tun0\n'
      exit_code=0
    fi
    ;;
  site-exclusions:mode)
    printf '\033[1mCurrent exclusion mode is SELECTIVE\033[0m\n'
    exit_code=0
    ;;
  list-locations:)
    printf 'ISO   COUNTRY              CITY                           PING ESTIMATE\n'
    printf 'SK    Slovakia             Bratislava                     68\n'
    exit_code=0
    ;;
  connect:*)
    printf connected > "$FAKE_CONNECTION_FILE"
    printf 'Successfully Connected to BRATISLAVA\n'
    exit_code=0
    ;;
  disconnect:)
    printf disconnected > "$FAKE_CONNECTION_FILE"
    printf 'Successfully Disconnected\n'
    exit_code=0
    ;;
  *) exit 64 ;;
esac
emit_banner
exit "$exit_code"
EOF
chmod 755 "$ADGUARD_VPN_CLI"

request() {
  body="$1"
  CONTENT_LENGTH="${#body}" REQUEST_METHOD=POST "$API" <<EOF | awk 'BEGIN { response=0 } { sub(/\r$/, "") } response { print } /^$/ { response=1 }'
$body
EOF
}

status="$(request '{"action":"vpn.status.get"}')"
printf '%s' "$status" | jq -e '.ok == true and .data.connected == true and .data.location == "BRATISLAVA"' >/dev/null
mode="$(request '{"action":"exclusions.mode.get"}')"
printf '%s' "$mode" | jq -e '.ok == true and .data.value == "selective"' >/dev/null
locations="$(request '{"action":"locations.list"}')"
printf '%s' "$locations" | jq -e '.ok == true and (.data.locations | length == 1)' >/dev/null
locations_refresh="$(request '{"action":"panel.locations.refresh"}')"
printf '%s' "$locations_refresh" | jq -e '.ok == true and (.data.locations | length == 1)' >/dev/null
refresh="$(request '{"action":"panel.status.refresh"}')"
printf '%s' "$refresh" | jq -e '.ok == true and .data.status.connected == true and .data.mode.value == "selective"' >/dev/null
set_mode="$(request '{"action":"exclusions.mode.set","mode":"selective"}')"
printf '%s' "$set_mode" | jq -e '.ok == true and .data.value == "selective"' >/dev/null
connect="$(request '{"action":"vpn.connect.last"}')"
printf '%s' "$connect" | jq -e '.ok == true and .data.connected == true' >/dev/null
fastest="$(request '{"action":"vpn.connect.fastest"}')"
printf '%s' "$fastest" | jq -e '.ok == true and .data.connected == true' >/dev/null
location_key="$(printf '%s' "$locations" | jq -r '.data.locations[0].location_key')"
location_request="$(jq -cn --arg key "$location_key" '{action:"vpn.connect.location",location_key:$key}')"
selected="$(request "$location_request")"
printf '%s' "$selected" | jq -e '.ok == true and .data.status.connected == true' >/dev/null
disconnect="$(request '{"action":"vpn.disconnect"}')"
printf '%s' "$disconnect" | jq -e '.ok == true and .data.connected == false' >/dev/null
export FAKE_BANNER_STREAM=stderr
status="$(request '{"action":"vpn.status.get"}')"
printf '%s' "$status" | jq -e '.ok == true and .data.connected == false' >/dev/null
export FAKE_RECONNECTING=1
status="$(request '{"action":"vpn.status.get"}')"
printf '%s' "$status" | jq -e '.ok == true and .data.reconnecting == true and .data.location == "BRATISLAVA"' >/dev/null
unset FAKE_RECONNECTING
export FAKE_FAIL_STATUS=1
failure="$(request '{"action":"vpn.status.get"}')"
printf '%s' "$failure" | jq -e '.ok == false and .error.code == "CLI_ERROR"' >/dev/null
unset FAKE_FAIL_STATUS
export FAKE_FAIL_COMMAND=list-locations
failure="$(request '{"action":"locations.list"}')"
printf '%s' "$failure" | jq -e '.ok == false and .error.code == "CLI_ERROR"' >/dev/null
unset FAKE_FAIL_COMMAND
export FAKE_FAIL_COMMAND=site-exclusions
failure="$(request '{"action":"exclusions.mode.get"}')"
printf '%s' "$failure" | jq -e '.ok == false and .error.code == "CLI_ERROR"' >/dev/null
unset FAKE_FAIL_COMMAND
export FAKE_FAIL_COMMAND=connect
failure="$(request '{"action":"vpn.connect.last"}')"
printf '%s' "$failure" | jq -e '.ok == false and .error.code == "CLI_ERROR"' >/dev/null
unset FAKE_FAIL_COMMAND
export FAKE_FAIL_COMMAND=disconnect
failure="$(request '{"action":"vpn.disconnect"}')"
printf '%s' "$failure" | jq -e '.ok == false and .error.code == "CLI_ERROR"' >/dev/null
unset FAKE_FAIL_COMMAND
grep -F 'AdGuard VPN v1.8.2 is now available' "$TEST_ROOT/state"/activity-????-??-??.jsonl >/dev/null
export FAKE_NOTICE=0
plain="$(request '{"action":"vpn.status.get"}')"
printf '%s' "$plain" | jq -e '.ok == true and .data.connected == false' >/dev/null

payload="$(printf 'Exclusions for GENERAL mode:\nexample.com\n\n> AdGuard VPN v1.8.2 is now available\nYou can update to the latest version by running `/opt/bin/adguardvpn-cli update`\n' | ( . "$PANEL_CLI_OUTPUT_HELPER"; cli_payload ))"
[ "$payload" = "$(printf 'Exclusions for GENERAL mode:\nexample.com')" ]
unknown="$(printf 'Exclusions for GENERAL mode:\nexample.com\nunknown footer\n' | ( . "$PANEL_CLI_OUTPUT_HELPER"; cli_payload ))"
printf '%s' "$unknown" | grep -F 'unknown footer' >/dev/null
version="$(printf '> AdGuard VPN v1.8.2 is now available\nYou can update to the latest version by running `/opt/bin/adguardvpn-cli update`\n' | ( . "$PANEL_CLI_OUTPUT_HELPER"; cli_update_notice_version ))"
[ "$version" = 1.8.2 ]
styled="$(printf '\033[1m> AdGuard VPN v1.8.2 is now available\033[0m\nYou can update to the latest version by running `/opt/bin/adguardvpn-cli update`\n' | ( . "$PANEL_CLI_OUTPUT_HELPER"; cli_update_notice_version ))"
[ "$styled" = 1.8.2 ]
orphan="$(printf '> AdGuard VPN v1.8.2 is now available\nunknown next line\n' | ( . "$PANEL_CLI_OUTPUT_HELPER"; cli_payload ))"
printf '%s' "$orphan" | grep -F '> AdGuard VPN v1.8.2 is now available' >/dev/null
long_count="$(awk 'BEGIN { print "Exclusions for SELECTIVE mode:"; for (n=1;n<=1200;n++) print "entry" n ".example"; print "> AdGuard VPN v1.8.2 is now available"; print "You can update to the latest version by running `/opt/bin/adguardvpn-cli update`" }' | ( . "$PANEL_CLI_OUTPUT_HELPER"; cli_payload ) | awk '/^entry[0-9]+\.example$/ { count++ } END { print count+0 }')"
[ "$long_count" -eq 1200 ]
printf 'CLI update notice fixtures: OK\n'
