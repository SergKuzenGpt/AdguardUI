#!/opt/bin/sh
# Minute cron tick; CLI reads happen only after the saved ten-minute deadline.
PATH=/opt/bin:/opt/sbin:/opt/usr/bin:/opt/usr/sbin:/bin:/sbin:/usr/bin:/usr/sbin
[ -n "${PANEL_V2_EXTRA_PATH:-}" ] && PATH="$PANEL_V2_EXTRA_PATH:$PATH"
export PATH
COMMON="${PANEL_V2_SNAPSHOT_COMMON:-/opt/share/www/cgi-bin/snapshot-refresh-common.sh}"
API="${PANEL_V2_SNAPSHOT_API:-/opt/share/www/cgi-bin/vpn.cgi}"
WORKER_LOCK="${PANEL_V2_SNAPSHOT_WORKER_LOCK:-/tmp/adguard-vpn-panel-v2-snapshot-worker.lock}"
[ "${1:-}" = scheduled ] && [ -r "$COMMON" ] && [ -x "$API" ] && command -v jq >/dev/null 2>&1 || exit 1
. "$COMMON"
mkdir "$WORKER_LOCK" 2>/dev/null || exit 0
trap 'rmdir "$WORKER_LOCK" 2>/dev/null || true' EXIT HUP INT TERM
deadline="$(snapshot_refresh_next 2>/dev/null || true)"
if [ -z "$deadline" ]; then snapshot_refresh_schedule 600 || exit 1; exit 0; fi
[ "$(date +%s)" -ge "$deadline" ] || exit 0

request_snapshot_category() {
  body="$(printf '{"action":"%s","background":true}' "$1")"
  response="$(printf '%s' "$body" | CONTENT_LENGTH="${#body}" REQUEST_METHOD=POST "$API" | awk 'BEGIN { body=0 } { sub(/\r$/, "") } body { print } /^$/ { body=1 }')"
  printf '%s' "$response" | jq -e '.ok == true' >/dev/null 2>&1 && return 0
  printf '%s' "$response" | jq -e '.error.code == "OPERATION_IN_PROGRESS"' >/dev/null 2>&1 && return 2
  return 1
}

request_snapshot_category exclusions.mode.get || true
request_snapshot_category locations.list || true
# A busy or failing CLI never causes another request at every cron minute.
snapshot_refresh_schedule 600 "$deadline" || [ "$?" -eq 2 ]
