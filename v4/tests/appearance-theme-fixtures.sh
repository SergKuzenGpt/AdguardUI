#!/usr/bin/env sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
API_SOURCE="$SCRIPT_DIR/../panel/cgi/adguard-vpn-api.cgi"
URL_HELPER_SOURCE="$SCRIPT_DIR/../panel/backend/exclusions-url.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/adguard-vpn-panel-theme-test.XXXXXX")"
cleanup_test() { rm -rf "$TEST_ROOT"; }
trap cleanup_test EXIT HUP INT TERM

mkdir -p "$TEST_ROOT/state" "$TEST_ROOT/bin"
API="$TEST_ROOT/adguard-vpn-api.cgi"
URL_HELPER="$TEST_ROOT/exclusions-url.sh"
sed '1c\#!/usr/bin/env sh' "$API_SOURCE" > "$API"
sed '1c\#!/usr/bin/env sh' "$URL_HELPER_SOURCE" > "$URL_HELPER"
mkdir -p "$TEST_ROOT/web/assets"
sed -i "s|/opt/share/www/vpn-panel|$TEST_ROOT/web|g" "$API"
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
export ADGUARD_VPN_CLI="$TEST_ROOT/bin/adguardvpn-cli"

request() {
  body="$1"
  CONTENT_LENGTH="${#body}" REQUEST_METHOD=POST "$API" <<EOF | awk 'BEGIN { body=0 } { sub(/\r$/, "") } body { print } /^$/ { body=1 }'
$body
EOF
}

cat > "$TEST_ROOT/state/settings.json" <<'EOF'
{"desktop":{"panelOpacity":"0.21","bgSize":"151","bgPosX":"72","bgPosY":"33"},"mobile":{"panelOpacity":"0.17","bgSize":"166","bgPosX":"81","bgPosY":"16"},"assets":{"backgroundPath":"kept","faviconPath":null},"futureField":{"kept":true}}
EOF

legacy="$(request '{"action":"appearance.get"}')"
printf '%s' "$legacy" | jq -e '.ok == true and .data.settings.theme == "evening" and .data.settings.desktop.panelOpacity == "0.21" and .data.settings.assets.backgroundPath == "kept" and .data.settings.futureField.kept == true' >/dev/null

jq -c '.theme="night"' "$TEST_ROOT/state/settings.json" > "$TEST_ROOT/state/settings.next"
mv "$TEST_ROOT/state/settings.next" "$TEST_ROOT/state/settings.json"
existing_night="$(request '{"action":"appearance.get"}')"
printf '%s' "$existing_night" | jq -e '.ok == true and .data.settings.theme == "night" and .data.settings.desktop.panelOpacity == "0.21" and .data.settings.mobile.panelOpacity == "0.17" and .data.settings.futureField.kept == true' >/dev/null

jq -c '.theme="day"' "$TEST_ROOT/state/settings.json" > "$TEST_ROOT/state/settings.next"
mv "$TEST_ROOT/state/settings.next" "$TEST_ROOT/state/settings.json"
existing_day="$(request '{"action":"appearance.get"}')"
printf '%s' "$existing_day" | jq -e '.ok == true and .data.settings.theme == "day" and .data.settings.desktop.bgPosX == "72" and .data.settings.mobile.bgPosX == "81" and .data.settings.futureField.kept == true' >/dev/null

jq -c '.theme="sunset"' "$TEST_ROOT/state/settings.json" > "$TEST_ROOT/state/settings.next"
mv "$TEST_ROOT/state/settings.next" "$TEST_ROOT/state/settings.json"
existing_invalid="$(request '{"action":"appearance.get"}')"
printf '%s' "$existing_invalid" | jq -e '.ok == true and .data.settings.theme == "evening" and .data.settings.assets.backgroundPath == "kept" and .data.settings.futureField.kept == true' >/dev/null

night="$(request '{"action":"appearance.theme.set","theme":"night"}')"
printf '%s' "$night" | jq -e '.ok == true and .data.settings.theme == "night" and .data.settings.mobile.bgSize == "166" and .data.settings.futureField.kept == true' >/dev/null
jq -e '.theme == "night" and .desktop.bgPosX == "72" and .assets.backgroundPath == "kept" and .futureField.kept == true' "$TEST_ROOT/state/settings.json" >/dev/null
night_get="$(request '{"action":"appearance.get"}')"
printf '%s' "$night_get" | jq -e '.ok == true and .data.settings.theme == "night" and .data.settings.desktop.panelOpacity == "0.21" and .data.settings.mobile.panelOpacity == "0.17"' >/dev/null

day="$(request '{"action":"appearance.theme.set","theme":"day"}')"
printf '%s' "$day" | jq -e '.ok == true and .data.settings.theme == "day" and .data.settings.desktop.panelOpacity == "0.21" and .data.settings.futureField.kept == true' >/dev/null
jq -e '.theme == "day" and .mobile.bgSize == "166" and .assets.backgroundPath == "kept" and .futureField.kept == true' "$TEST_ROOT/state/settings.json" >/dev/null
day_get="$(request '{"action":"appearance.get"}')"
printf '%s' "$day_get" | jq -e '.ok == true and .data.settings.theme == "day" and .data.settings.desktop.bgPosX == "72" and .data.settings.mobile.bgPosX == "81" and .data.settings.futureField.kept == true' >/dev/null

invalid="$(request '{"action":"appearance.theme.set","theme":"sunset"}')"
printf '%s' "$invalid" | jq -e '.ok == false and .error.code == "INVALID_APPEARANCE"' >/dev/null
jq -e '.theme == "day"' "$TEST_ROOT/state/settings.json" >/dev/null

appearance="$(request '{"action":"appearance.set","device":"desktop","settings":{"panelOpacity":"0.31","bgSize":"177","bgPosX":"61","bgPosY":"29"}}')"
printf '%s' "$appearance" | jq -e '.ok == true and .data.settings.theme == "day" and .data.settings.desktop.bgSize == "177" and .data.settings.mobile.bgSize == "166"' >/dev/null
appearance_get="$(request '{"action":"appearance.get"}')"
printf '%s' "$appearance_get" | jq -e '.ok == true and .data.settings.theme == "day" and .data.settings.desktop.panelOpacity == "0.31" and .data.settings.mobile.panelOpacity == "0.17" and .data.settings.futureField.kept == true' >/dev/null

upload="$(request '{"action":"appearance.upload","type":"background","data":"data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbhAAAAABJRU5ErkJggg=="}')"
printf '%s' "$upload" | jq -e '.ok == true and .data.uploaded == true and .data.settings.theme == "day" and .data.settings.desktop.bgSize == "177"' >/dev/null
[ -s "$TEST_ROOT/web/assets/anime-poster.webp" ]

evening="$(request '{"action":"appearance.theme.set","theme":"evening"}')"
printf '%s' "$evening" | jq -e '.ok == true and .data.settings.theme == "evening"' >/dev/null
evening_get="$(request '{"action":"appearance.get"}')"
printf '%s' "$evening_get" | jq -e '.ok == true and .data.settings.theme == "evening" and .data.settings.desktop.bgSize == "177" and .data.settings.mobile.bgSize == "166"' >/dev/null

printf 'appearance theme fixtures: OK\n'
