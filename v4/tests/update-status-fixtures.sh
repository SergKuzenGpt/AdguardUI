#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export PANEL_STATE_DIR="$work" PANEL_EXTRA_PATH="$work:$PATH"
export PANEL_LOCK_DIR="$work/operation.lock"
export PANEL_RECOVERY_COMMON=./panel/backend/vpn-recovery-common.sh
export PANEL_SNAPSHOT_COMMON=./panel/backend/snapshot-refresh-common.sh
export PANEL_URL_HELPER=./panel/backend/exclusions-url.sh
export PANEL_CLI_OUTPUT_HELPER=./panel/backend/cli-output.sh
export ADGUARD_VPN_CLI="$work/missing" PANEL_UPDATE_WORKER="$work/missing"
status=$work/cli-update-status.json
lock=$work/cli-update.lock
request() {
  body="{\"action\":\"cli.update.$1\"}"
  printf '%s' "$body" | REQUEST_METHOD=POST CONTENT_LENGTH=${#body} sh panel/cgi/adguard-vpn-api.cgi |
    tr -d '\r' | sed '1,/^$/d'
}
check() {
  response=$(request "$1")
  printf '%s' "$response" | jq -e "$2" >/dev/null || { echo "Failed: $2 => $response"; exit 1; }
}
check status '.data.result=="idle"'
echo '{"job_id":"123-45","result":"running","phase":"backup"}' > "$status"
check status '.data.result=="error" and .data.phase=="interrupted" and .data.job_id=="123-45"'
jq -e '.result=="running"' "$status" >/dev/null
mkdir "$lock"
echo 123-45 > "$lock/job_id"
echo $$ > "$lock/pid"
check status '.data.result=="running" and .data.phase=="backup"'
echo 234-56 > "$lock/job_id"
check status '.data.phase=="queued"'
rm "$lock/pid" "$lock/job_id"
echo 123-45 > "$lock/job_id"
date +%s > "$lock/created"
check status '.data.result=="running"'
echo 1 > "$lock/created"
check status '.data.phase=="interrupted"'
test ! -d "$lock"
echo '{"result":"success"}' > "$status"
check status '.data.result=="success"'
echo '{' > "$status"
check status '.data.phase=="invalid"'
echo '{"version":"1.9.4"}' > "$work/cli-update-notice.json"
printf '%s\n' '#!/bin/sh' 'exit 1' > "$work/missing"
printf '%s\n' '#!/bin/sh' 'echo "/dev/test 142324 141500 0 100% /storage"' > "$work/df"
chmod +x "$work/df" "$work/missing"
check start '.error.code=="UPDATE_STORAGE_UNAVAILABLE"'
test ! -d "$lock"
printf '%s\n' '#!/bin/sh' 'echo "AdGuard VPN CLI v1.9.10"' > "$work/missing"
check status 'has("update") | not'
test ! -f "$work/cli-update-notice.json"
echo '{"version":"1.10.0"}' > "$work/cli-update-notice.json"
check status '.update.version=="1.10.0"'
printf '%s\n' '#!/bin/sh' 'echo "AdGuard VPN CLI v1.11.0-beta"' > "$work/missing"
check status '.update.version=="1.10.0"'
echo "Update status fixtures passed"
