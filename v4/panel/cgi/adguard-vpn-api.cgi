#!/opt/bin/sh
# AdGuard VPN Panel v4 API. Requires jq and GNU timeout from Entware.

PATH=/opt/bin:/opt/sbin:/opt/usr/bin:/opt/usr/sbin:/bin:/sbin:/usr/bin:/usr/sbin
[ -n "${PANEL_EXTRA_PATH:-}" ] && PATH="$PANEL_EXTRA_PATH:$PATH"
export PATH
export HOME=/opt/home/admin
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_CACHE_HOME="$HOME/.cache"

case "${QUERY_STRING:-}" in
  panel-status|panel-install|panel-rollback|panel-check|panel-storage|panel-clean|panel-drop-previous)
    exec /opt/bin/sh /opt/var/adguard-vpn-panel/panel-update.sh "$QUERY_STRING" ;;
esac
[ "${QUERY_STRING:-}" = panel-health ] || [ ! -f /opt/var/adguard-vpn-panel/self-update/pending ] || { printf 'Status: 503 Service Unavailable\r\n\r\n'; exit 0; }

CLI="${ADGUARD_VPN_CLI:-$(command -v adguardvpn-cli 2>/dev/null)}"
PANEL_RUNTIME_CLI="$CLI"
export PANEL_RUNTIME_CLI
STATE_DIR="${PANEL_STATE_DIR:-/opt/var/adguard-vpn-panel}"
FAVORITES_FILE="$STATE_DIR/favorites.json"
SETTINGS_FILE="$STATE_DIR/settings.json"
LAST_LOCATION_FILE="$STATE_DIR/last-location.json"
LOCATIONS_CACHE_FILE="$STATE_DIR/locations-cache.json"
STATUS_CACHE_FILE="$STATE_DIR/status-cache.json"
MODE_CACHE_FILE="$STATE_DIR/mode-cache.json"
STATUS_CHECKED_FILE="${PANEL_STATUS_CHECKED_FILE:-/tmp/adguard-vpn-panel-status-checked}"
UPDATE_NOTICE_FILE="$STATE_DIR/cli-update-notice.json"
UPDATE_STATUS_FILE="$STATE_DIR/cli-update-status.json"
UPDATE_LOCK_DIR="$STATE_DIR/cli-update.lock"
UPDATE_WORKER="${PANEL_UPDATE_WORKER:-/opt/share/www/cgi-bin/cli-update.sh}"
LOGIN_OUTPUT_FILE="$STATE_DIR/login.stdout"
LOGIN_ERROR_FILE="$STATE_DIR/login.stderr"
LOGIN_EXIT_FILE="$STATE_DIR/login.exit"
LOGIN_PID_FILE="$STATE_DIR/login.pid"
LOGIN_STARTED_FILE="$STATE_DIR/login.started"
LOGIN_RECORDED_FILE="$STATE_DIR/login.recorded"
LOGIN_INPUT_FIFO="$STATE_DIR/login.input"
LOGIN_NEXT_CHECK_FILE="$STATE_DIR/login.next-check"
WEB_DIR=/opt/share/www/vpn-panel
ASSETS_DIR="$WEB_DIR/assets"
ACTIVITY_LOCK_DIR=/tmp/adguard-vpn-panel.activity.lock
LOCK_DIR="${PANEL_LOCK_DIR:-/tmp/adguard-vpn-panel.lock}"
RECOVERY_COMMON="${PANEL_RECOVERY_COMMON:-/opt/share/www/cgi-bin/vpn-recovery-common.sh}"
SNAPSHOT_REFRESH_COMMON="${PANEL_SNAPSHOT_COMMON:-/opt/share/www/cgi-bin/snapshot-refresh-common.sh}"
MAX_BODY_BYTES=3145728
MAX_CAPTURE_BYTES=8192
ACTIVITY_PAGE_SIZE=10
CLI_TIMEOUT_SECONDS=35
EXCLUSIONS_DIR="$STATE_DIR/exclusions"
EXCLUSIONS_STATE_FILE="$EXCLUSIONS_DIR/state.json"
EXCLUSIONS_STATUS_FILE="$EXCLUSIONS_DIR/status.json"
EXCLUSIONS_WORKER="${PANEL_EXCLUSIONS_WORKER:-/opt/share/www/cgi-bin/exclusions-sync.sh}"
EXCLUSIONS_URL_HELPER="${PANEL_URL_HELPER:-/opt/share/www/cgi-bin/exclusions-url.sh}"
CLI_OUTPUT_HELPER="${PANEL_CLI_OUTPUT_HELPER:-/opt/share/www/cgi-bin/cli-output.sh}"
EXCLUSIONS_SCHEDULER_FILE="${PANEL_SCHEDULER_FILE:-/tmp/adguard-vpn-panel-scheduler.json}"
EXCLUSIONS_SCHEDULER_EVENT_KEY_FILE="${PANEL_SCHEDULER_EVENT_KEY_FILE:-/tmp/adguard-vpn-panel-scheduler-event-key}"
DEFAULT_GENERAL_URL='https://gist.githubusercontent.com/SergKuzenGpt/3bb2a7a239e7255e063e00ee5abcac80/raw/general.txt'
DEFAULT_SELECTIVE_URL='https://gist.githubusercontent.com/SergKuzenGpt/0c1e0d1c765698b38b5539d7da973e78/raw/selective.txt'

[ -r "$EXCLUSIONS_URL_HELPER" ] || { printf 'Status: 500 Internal Server Error\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nRequired URL helper is unavailable.\n'; exit 2; }
. "$EXCLUSIONS_URL_HELPER"
[ -r "$CLI_OUTPUT_HELPER" ] || { printf 'Status: 500 Internal Server Error\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nRequired CLI output helper is unavailable.\n'; exit 2; }
. "$CLI_OUTPUT_HELPER"
[ -r "$RECOVERY_COMMON" ] || { printf 'Status: 500 Internal Server Error\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nRequired recovery helper is unavailable.\n'; exit 2; }
. "$RECOVERY_COMMON"
[ -r "$SNAPSHOT_REFRESH_COMMON" ] || { printf 'Status: 500 Internal Server Error\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nRequired snapshot scheduler helper is unavailable.\n'; exit 2; }
. "$SNAPSHOT_REFRESH_COMMON"
if [ "${QUERY_STRING:-}" = panel-health ]; then
  exec /opt/bin/sh /opt/var/adguard-vpn-panel/panel-update.sh panel-health
fi

RUN_OUT=''
RUN_ERR=''
RUN_DETAILS=''
RUN_RC=0
RUN_NOT_LOGGED_IN=false
RUN_DURATION_MS=0
RUN_TRUNCATED=false
LOCK_HELD=false
DATA_FILE=''
DATA_CODE=''
DATA_MESSAGE=''
DATA_DETAILS=''

cleanup() {
  rm -f "$RUN_OUT" "$RUN_ERR" "$RUN_DETAILS"
  rm -f "$DATA_FILE"
  [ "$LOCK_HELD" = true ] && rmdir "$LOCK_DIR" 2>/dev/null || true
}

trap cleanup EXIT HUP INT TERM

send_json() {
  response="$1"
  if [ -s "$UPDATE_NOTICE_FILE" ] && jq -e '.version | type == "string"' "$UPDATE_NOTICE_FILE" >/dev/null 2>&1; then
    response="$(printf '%s' "$response" | jq -c --slurpfile update "$UPDATE_NOTICE_FILE" '. + {update:$update[0]}')"
  fi
  printf 'Content-Type: application/json\r\n'
  printf 'Cache-Control: no-store\r\n'
  printf 'X-Content-Type-Options: nosniff\r\n\r\n'
  printf '%s\n' "$response"
}

error_json() {
  action="$1"
  code="$2"
  message="$3"
  details="$4"
  exit_code="$5"
  duration_ms="$6"
  truncated="$7"

  send_json "$(jq -cn \
    --arg action "$action" \
    --arg code "$code" \
    --arg message "$message" \
    --arg details "$details" \
    --argjson exit_code "$exit_code" \
    --argjson duration_ms "$duration_ms" \
    --argjson truncated "$truncated" \
    '{ok:false,action:$action,error:{code:$code,message:$message,details:$details,exit_code:$exit_code,duration_ms:$duration_ms,truncated:$truncated}}')"
  exit 0
}

ok_json() {
  action="$1"
  data="$2"
  send_json "$(jq -cn --arg action "$action" --argjson data "$data" '{ok:true,action:$action,data:$data}')"
  exit 0
}

ok_json_file() {
  action="$1"
  file="$2"
  response="$(jq -cn --arg action "$action" --slurpfile data "$file" '{ok:true,action:$action,data:$data[0]}')" || error_json "$action" INTERNAL_ERROR 'Could not prepare API response' 'The API response could not be serialized.' null 0 false
  send_json "$response"
  exit 0
}

require_prerequisites() {
  [ -x "$CLI" ] || error_json unknown CLI_NOT_FOUND 'AdGuard VPN CLI is unavailable' "$CLI is not executable" null 0 false
  command -v jq >/dev/null 2>&1 || error_json unknown DEPENDENCY_MISSING 'jq is unavailable' 'Install jq before starting Panel v4.' null 0 false
  command -v timeout >/dev/null 2>&1 || error_json unknown DEPENDENCY_MISSING 'timeout is unavailable' 'Install coreutils-timeout before starting Panel v4.' null 0 false
}

read_request() {
  [ "$REQUEST_METHOD" = POST ] || error_json unknown METHOD_NOT_ALLOWED 'POST required' 'Panel v4 accepts JSON requests only.' null 0 false
  case "$CONTENT_LENGTH" in
    ''|*[!0-9]*) error_json unknown INVALID_REQUEST 'Invalid request size' 'Content-Length must be a positive integer.' null 0 false ;;
  esac
  [ "$CONTENT_LENGTH" -le "$MAX_BODY_BYTES" ] || error_json unknown REQUEST_TOO_LARGE 'Request is too large' 'The JSON request exceeds the configured limit.' null 0 false

  REQUEST_BODY="$(dd bs=1 count="$CONTENT_LENGTH" 2>/dev/null)"
  printf '%s' "$REQUEST_BODY" | jq -e 'type == "object"' >/dev/null 2>&1 || error_json unknown INVALID_JSON 'Invalid JSON request' 'Expected a JSON object.' null 0 false
  ACTION="$(printf '%s' "$REQUEST_BODY" | jq -r '.action // empty')"
  [ -n "$ACTION" ] || error_json unknown INVALID_ACTION 'Action is required' 'Pass a supported action in the JSON request.' null 0 false
}

now_ms() {
  # BusyBox date on Keenetic may print a literal %3N while still returning 0.
  # A whole-second clock is sufficient for API diagnostics and is portable.
  seconds="$(date +%s 2>/dev/null)"
  case "$seconds" in
    ''|*[!0-9]*) seconds=0 ;;
  esac
  printf '%s000\n' "$seconds"
}

strip_ansi() {
  cli_payload
}

run_cli() {
  run_lock_owned=false
  if [ "$LOCK_HELD" != true ]; then acquire_lock; run_lock_owned=true; fi
  RUN_OUT="$(mktemp /tmp/adguard-vpn-panel.out.XXXXXX)" || return 125
  RUN_ERR="$(mktemp /tmp/adguard-vpn-panel.err.XXXXXX)" || return 125
  RUN_DETAILS="$(mktemp /tmp/adguard-vpn-panel.details.XXXXXX)" || return 125
  started="$(now_ms)"

  # Do not use ulimit -f here: the CLI inherits it and also writes its own
  # state/DNS files. Limit the JSON diagnostic capture below instead.
  timeout --signal=TERM --kill-after=2s "$CLI_TIMEOUT_SECONDS" "$CLI" "$@" >"$RUN_OUT" 2>"$RUN_ERR"
  RUN_RC=$?
  RUN_NOT_LOGGED_IN=false
  if cat "$RUN_OUT" "$RUN_ERR" 2>/dev/null | grep -qiE 'not logged in|please log in'; then RUN_NOT_LOGGED_IN=true; fi
  finished="$(now_ms)"
  RUN_DURATION_MS=$((finished - started))

  out_size="$(wc -c < "$RUN_OUT" 2>/dev/null || printf 0)"
  err_size="$(wc -c < "$RUN_ERR" 2>/dev/null || printf 0)"
  RUN_TRUNCATED=false
  [ "$out_size" -gt "$MAX_CAPTURE_BYTES" ] && RUN_TRUNCATED=true
  [ "$err_size" -gt "$MAX_CAPTURE_BYTES" ] && RUN_TRUNCATED=true

  {
    printf 'stdout:\n'
    head -c "$MAX_CAPTURE_BYTES" "$RUN_OUT" 2>/dev/null
    printf '\nstderr:\n'
    head -c "$MAX_CAPTURE_BYTES" "$RUN_ERR" 2>/dev/null
  } > "$RUN_DETAILS"
  cli_notice_record "$UPDATE_NOTICE_FILE" "$RUN_OUT" "$RUN_ERR" || true
  record_cli_run "$@"
  [ "$run_lock_owned" = false ] || release_lock
  return 0
}

run_error() {
  action="$1"
  if [ "$RUN_NOT_LOGGED_IN" = true ]; then
    record_operation_error "$action" 'Требуется вход в AdGuard VPN'
    error_json "$action" NOT_LOGGED_IN 'AdGuard VPN login is required' "$(cat "$RUN_DETAILS")" "$RUN_RC" "$RUN_DURATION_MS" "$RUN_TRUNCATED"
  fi
  [ "$RUN_RC" -eq 124 ] && { record_operation_error "$action" 'Команда VPN превысила время ожидания'; error_json "$action" CLI_TIMEOUT 'AdGuard VPN command timed out' "$(cat "$RUN_DETAILS")" "$RUN_RC" "$RUN_DURATION_MS" "$RUN_TRUNCATED"; }
  record_operation_error "$action" 'Команда AdGuard VPN завершилась с ошибкой'
  error_json "$action" CLI_ERROR 'AdGuard VPN command failed' "$(cat "$RUN_DETAILS")" "$RUN_RC" "$RUN_DURATION_MS" "$RUN_TRUNCATED"
}

activity_file_for_day() { printf '%s/activity-%s.jsonl\n' "$STATE_DIR" "$1"; }

prune_activity() { panel_prune_logs "$STATE_DIR"; }

record_cli_run() {
  mkdir -p "$STATE_DIR" || return 0
  day="$(date +%F 2>/dev/null)"
  case "$day" in ????-??-??) ;; *) return 0 ;; esac
  file="$(activity_file_for_day "$day")"
  command="$CLI"
  for argument in "$@"; do command="$command $argument"; done
  origin=system
  case "$ACTION:$command" in
    panel.status.refresh:*|panel.locations.refresh:*) origin=user ;;
    exclusions.mode.set:*'site-exclusions mode general'|exclusions.mode.set:*'site-exclusions mode selective') origin=user ;;
    vpn.connect.last:*' connect'|vpn.connect.fastest:*' connect --fastest'|vpn.connect.location:*' connect --location '|vpn.disconnect:*' disconnect') origin=user ;;
  esac
  entry="$(jq -cn --arg kind cli --arg origin "$origin" --arg action "$ACTION" --arg command "$command" --rawfile stdout "$RUN_OUT" --rawfile stderr "$RUN_ERR" --argjson exit_code "$RUN_RC" --argjson duration_ms "$RUN_DURATION_MS" --argjson truncated "$RUN_TRUNCATED" --argjson timestamp_ms "$(now_ms)" '{kind:$kind,origin:$origin,action:$action,command:$command,stdout:(if $exit_code==0 and ($command|endswith(" list-locations")) then "" else $stdout[0:2048] end),stderr:$stderr[0:1024],exit_code:$exit_code,duration_ms:$duration_ms,truncated:($truncated or ($stdout|length)>2048 or ($stderr|length)>1024 or ($command|endswith(" list-locations"))),timestamp_ms:$timestamp_ms}')" || return 0
  printf '%s\n' "$entry" >> "$file" || return 0
  chmod 600 "$file" 2>/dev/null || true
  prune_activity
}

record_user_event() {
  event="$1"
  label="$2"
  result="${3:-success}"
  location="${4:-}"
  extra="${5-}"
  [ -n "$extra" ] || extra='{}'
  mkdir -p "$STATE_DIR" || return 0
  day="$(date +%F 2>/dev/null)"
  case "$day" in ????-??-??) ;; *) return 0 ;; esac
  entry="$(jq -cn --arg kind event --arg origin user --arg event "$event" --arg label "$label" --arg result "$result" --arg location "$location" --argjson timestamp_ms "$(now_ms)" --argjson extra "$extra" '{kind:$kind,origin:$origin,event:$event,label:$label,result:$result,location:(if $location == "" then null else $location end),timestamp_ms:$timestamp_ms} + $extra')" || return 0
  printf '%s\n' "$entry" >> "$(activity_file_for_day "$day")" || return 0
  chmod 600 "$(activity_file_for_day "$day")" 2>/dev/null || true
  prune_activity
}

record_operation_error() {
  action="$1"
  message="$2"
  if [ "$message" = 'Требуется вход в AdGuard VPN' ]; then
    case "$action" in
      vpn.connect.last|vpn.connect.fastest|vpn.connect.location|vpn.disconnect|exclusions.mode.set|panel.status.refresh|panel.locations.refresh)
        record_user_event 'auth.required' 'Требуется вход в AdGuard VPN' error
        ;;
    esac
    return
  fi
  case "$action" in
    vpn.connect.last|vpn.connect.fastest|vpn.connect.location) record_user_event 'vpn.connect' 'Ошибка подключения' error ;;
    vpn.disconnect) record_user_event 'vpn.disconnect' 'Ошибка отключения VPN' error ;;
    exclusions.mode.set) record_user_event 'mode.set' 'Ошибка смены режима' error ;;
    panel.status.refresh) record_user_event 'status.refresh' 'Ошибка обновления статуса' error ;;
    panel.locations.refresh) record_user_event 'locations.refresh' 'Ошибка обновления списка локаций' error ;;
  esac
}

login_is_running() {
  [ -f "$LOGIN_PID_FILE" ] || return 1
  pid="$(cat "$LOGIN_PID_FILE" 2>/dev/null)"
  case "$pid" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$pid" 2>/dev/null
}

login_url_from_output() {
  [ -f "$LOGIN_OUTPUT_FILE" ] || return 0
  sed -n 's/.*\(https:\/\/[^[:space:]]*\).*/\1/p' "$LOGIN_OUTPUT_FILE" | sed -n '1p'
}

login_next_check_at() {
  value="$(sed -n 's/.*Next check in \([0-9][0-9]*\)s.*/\1/p' "$LOGIN_OUTPUT_FILE" 2>/dev/null | tail -n 1)"
  case "$value" in ''|*[!0-9]*) return 0 ;; esac
  size="$(wc -c < "$LOGIN_OUTPUT_FILE" 2>/dev/null || printf 0)"
  case "$size" in ''|*[!0-9]*) size=0 ;; esac
  now="$(now_ms)"
  previous=''
  [ -f "$LOGIN_NEXT_CHECK_FILE" ] && previous="$(cat "$LOGIN_NEXT_CHECK_FILE" 2>/dev/null)"
  case "$previous" in "$value $size "*) printf '%s\n' "${previous#* * }"; return 0 ;; esac
  deadline=$((now + value * 1000))
  printf '%s %s %s\n' "$value" "$size" "$deadline" > "$LOGIN_NEXT_CHECK_FILE" 2>/dev/null || true
  printf '%s\n' "$deadline"
}

login_outcome() {
  exit_code="$1"
  [ "$exit_code" = null ] && { printf '%s' pending; return; }
  output="$(cat "$LOGIN_OUTPUT_FILE" "$LOGIN_ERROR_FILE" 2>/dev/null)"
  if printf '%s' "$output" | grep -qi 'already logged in'; then printf '%s' already_authenticated
  elif [ "$exit_code" -eq 0 ] && printf '%s' "$output" | grep -qi 'successfully logged in\|you are now logged in'; then printf '%s' authenticated
  else printf '%s' failed
  fi
}

record_completed_login() {
  [ -f "$LOGIN_EXIT_FILE" ] || return 0
  [ -f "$LOGIN_RECORDED_FILE" ] && return 0
  cli_notice_record "$UPDATE_NOTICE_FILE" "$LOGIN_OUTPUT_FILE" "$LOGIN_ERROR_FILE" || true
  exit_code="$(cat "$LOGIN_EXIT_FILE" 2>/dev/null)"
  case "$exit_code" in ''|*[!0-9]*) exit_code=125 ;; esac
  started="$(cat "$LOGIN_STARTED_FILE" 2>/dev/null)"
  case "$started" in ''|*[!0-9]*) started="$(now_ms)" ;; esac
  duration=$(( $(now_ms) - started ))
  [ "$duration" -lt 0 ] && duration=0
  mkdir -p "$STATE_DIR" || return 0
  day="$(date +%F 2>/dev/null)"
  case "$day" in ????-??-??) ;; *) return 0 ;; esac
  # The login output may contain a private authorization link.
  entry="$(jq -cn --arg command "$CLI login" --argjson exit_code "$exit_code" --argjson duration_ms "$duration" --argjson timestamp_ms "$(now_ms)" '{kind:"cli",action:"auth.login.start",command:$command,stdout:"",stderr:"",exit_code:$exit_code,duration_ms:$duration_ms,truncated:true,timestamp_ms:$timestamp_ms}')" || return 0
  printf '%s\n' "$entry" >> "$(activity_file_for_day "$day")" || return 0
  chmod 600 "$(activity_file_for_day "$day")" 2>/dev/null || true
  : > "$LOGIN_RECORDED_FILE"
  if [ "$exit_code" -eq 0 ]; then
    record_user_event 'auth.login' 'Вход в AdGuard VPN выполнен' success
  else
    record_user_event 'auth.login' 'Не удалось выполнить вход в AdGuard VPN' error
  fi
  prune_activity
}

login_status_data() {
  record_completed_login
  running=false
  login_is_running && running=true
  url="$(login_url_from_output)"
  expires="$(sed -n 's/.*available for \([0-9][0-9]*\) seconds.*/\1/p' "$LOGIN_OUTPUT_FILE" 2>/dev/null | sed -n '1p')"
  started=''
  [ -f "$LOGIN_STARTED_FILE" ] && started="$(cat "$LOGIN_STARTED_FILE" 2>/dev/null)"
  case "$started" in ''|*[!0-9]*) started=null ;; esac
  exit_code=null
  [ -f "$LOGIN_EXIT_FILE" ] && exit_code="$(cat "$LOGIN_EXIT_FILE" 2>/dev/null)"
  case "$exit_code" in ''|*[!0-9]*) exit_code=null ;; esac
  [ "$exit_code" = null ] && [ "$started" != null ] && running=true
  expires_at=null
  case "$started:$expires" in *[!0-9:]*|*:) ;; *) expires_at=$((started + expires * 1000)) ;; esac
  next_check_at="$(login_next_check_at)"
  case "$next_check_at" in ''|*[!0-9]*) next_check_at=null ;; esac
  speed_up_available=false
  [ "$running" = true ] && [ -p "$LOGIN_INPUT_FIFO" ] && speed_up_available=true
  outcome="$(login_outcome "$exit_code")"
  jq -cn --arg url "$url" --arg outcome "$outcome" --argjson running "$running" --argjson exit_code "$exit_code" --argjson started "$started" --argjson expires_at "$expires_at" --argjson next_check_at "$next_check_at" --argjson speed_up_available "$speed_up_available" --argjson observed_at "$(now_ms)" '{running:$running,login_url:(if $url == "" then null else $url end),started_at_ms:$started,expires_at_ms:$expires_at,next_check_at_ms:$next_check_at,speed_up_available:$speed_up_available,exit_code:$exit_code,outcome:$outcome,observed_at_ms:$observed_at}'
}

start_login() {
  [ ! -d "$UPDATE_LOCK_DIR" ] || return 1
  mkdir -p "$STATE_DIR" || return 1
  if login_is_running; then
    login_status_data
    return 0
  fi
  rm -f "$LOGIN_OUTPUT_FILE" "$LOGIN_ERROR_FILE" "$LOGIN_EXIT_FILE" "$LOGIN_PID_FILE" "$LOGIN_STARTED_FILE" "$LOGIN_RECORDED_FILE" "$LOGIN_INPUT_FIFO" "$LOGIN_NEXT_CHECK_FILE"
  umask 077
  : > "$LOGIN_OUTPUT_FILE" || return 1
  : > "$LOGIN_ERROR_FILE" || return 1
  mkfifo "$LOGIN_INPUT_FIFO" || return 1
  printf '%s\n' "$(now_ms)" > "$LOGIN_STARTED_FILE" || return 1
  (
    exec 3<> "$LOGIN_INPUT_FIFO"
    "$CLI" login <&3 >"$LOGIN_OUTPUT_FILE" 2>"$LOGIN_ERROR_FILE"
    printf '%s\n' "$?" > "$LOGIN_EXIT_FILE"
    exec 3>&-
    rm -f "$LOGIN_INPUT_FIFO"
    record_completed_login
  ) &
  printf '%s\n' "$!" > "$LOGIN_PID_FILE" || return 1
  login_status_data
}

speed_up_login() {
  login_is_running && [ -p "$LOGIN_INPUT_FIFO" ] || return 1
  printf 's\n' > "$LOGIN_INPUT_FIFO" || return 1
  login_status_data
}

activity_day_from_request() {
  value="$(printf '%s' "$REQUEST_BODY" | jq -r '.date // empty')"
  [ -n "$value" ] || value="$(date +%F 2>/dev/null)"
  case "$value" in [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) printf '%s' "$value" ;; *) return 1 ;; esac
}

activity_offset_from_request() {
  value="$(printf '%s' "$REQUEST_BODY" | jq -r '.offset // 0')"
  case "$value" in ''|*[!0-9]*) return 1 ;; esac
  value="$(printf '%s' "$value" | sed 's/^0*//')"
  [ -n "$value" ] || value=0
  [ "${#value}" -le 5 ] || return 1
  printf '%s' "$value"
}

activity_days_data() {
  mkdir -p "$STATE_DIR" || return 1
  prune_activity
  days="$(for file in "$STATE_DIR"/activity-????-??-??.jsonl "$STATE_DIR"/cli-????-??-??.jsonl; do [ -f "$file" ] && basename "$file" | sed 's/^activity-//;s/^cli-//;s/\.jsonl$//'; done | sort -u | sort -r | jq -Rsc 'split("\n") | map(select(length > 0))')"
  jq -cn --argjson days "$days" '{days:$days}' > "$DATA_FILE"
}

activity_recent_data() {
  file="$(activity_file_for_day "$(date +%F)")"
  if [ -f "$file" ]; then
    [ -r "$file" ] || return 1
    jq -Rrc 'fromjson? | select(type == "object" and .kind == "event")' "$file" 2>/dev/null |
      tail -n 3 | jq -sc '{entries:.}' > "$DATA_FILE"
  else
    printf '%s\n' '{"entries":[]}' > "$DATA_FILE"
  fi
}

clear_activity() {
  for file in "$STATE_DIR"/activity-????-??-??.jsonl; do
    [ -f "$file" ] || continue
    rm -f "$file" || return 1
  done
}

activity_page_data() {
  day="$1"
  offset="$2"
  file="$(activity_file_for_day "$day")"
  valid_file="$(mktemp /tmp/adguard-vpn-panel.activity.XXXXXX)" || return 1
  page_file="$(mktemp /tmp/adguard-vpn-panel.activity-page.XXXXXX)" || { rm -f "$valid_file"; return 1; }
  # A journal is diagnostic data and must never make the panel unusable.
  # Validate line-by-line so malformed records never break the panel.
  if [ -f "$file" ]; then
    jq -Rc 'fromjson? | objects' "$file" > "$valid_file" 2>/dev/null ||
      { rm -f "$valid_file" "$page_file"; return 1; }
  fi
  total="$(wc -l < "$valid_file" | tr -d ' ')"
  case "$total" in ''|*[!0-9]*) total=0 ;; esac
  start=$((total - offset - ACTIVITY_PAGE_SIZE + 1))
  [ "$start" -lt 1 ] && start=1
  if [ "$offset" -lt "$total" ]; then
    sed -n "${start},$((total - offset))p" "$valid_file" > "$page_file"
  fi
  returned="$(wc -l < "$page_file" | tr -d ' ')"
  case "$returned" in ''|*[!0-9]*) returned=0 ;; esac
  next_offset=$((offset + returned))
  has_more=false
  [ "$next_offset" -lt "$total" ] && has_more=true
  jq -sc --arg day "$day" --argjson next_offset "$next_offset" --argjson has_more "$has_more" '{day:$day,entries:.,next_offset:$next_offset,has_more:$has_more}' "$page_file" > "$DATA_FILE" || { rm -f "$valid_file" "$page_file"; return 1; }
  rm -f "$valid_file" "$page_file"
}

send_activity_download() {
  day="$1"
  file="$(activity_file_for_day "$day")"
  printf 'Content-Type: application/x-ndjson; charset=utf-8\r\n'
  printf 'Content-Disposition: attachment; filename="adguard-vpn-activity-%s.jsonl"\r\n' "$day"
  printf 'Cache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\n\r\n'
  [ -f "$file" ] && cat "$file"
  exit 0
}

send_full_journal_download() {
  day="$1"
  [ "${HTTP_X_PANEL_JOURNAL:-}" = 1 ] &&
    [ "${HTTP_ORIGIN:-}" = "http://${HTTP_HOST:-}" ] ||
    error_json "$ACTION" DENIED 'Open diagnostics from the panel' '' null 0 false
  command -v tar >/dev/null && command -v gzip >/dev/null ||
    error_json "$ACTION" DEPENDENCY_MISSING 'tar or gzip unavailable' '' null 0 false
  set --
  # One tar stream, no profile traversal and no temporary copy on the router.
  for dir in "$STATE_DIR" "$XDG_DATA_HOME/adguardvpn-cli"; do
    [ -d "$dir" ] && [ "$(cd "$dir" && pwd -P)" = "$dir" ] || continue
    for file in "$dir/activity-$day.jsonl" "$dir/cli-$day.jsonl" "$dir/app.log" "$dir/tunnel.log" "$dir"/app.log.* "$dir"/tunnel.log.*; do
      [ -f "$file" ] && [ ! -L "$file" ] || continue
      case "${file##*/}" in
        activity-*|cli-*) [ "$dir" = "$STATE_DIR" ] || continue ;;
        app.log|tunnel.log) [ "$dir" != "$STATE_DIR" ] || continue ;;
        *) [ "$dir" != "$STATE_DIR" ] || continue
           case "${file##*.}" in ''|*[!0-9]*) continue;; esac ;;
      esac
      set -- "$@" "./${file#/}"
    done
  done
  [ "$#" -gt 0 ] || error_json "$ACTION" EMPTY 'No journals available' '' null 0 false
  cd / || exit 1
  printf 'Content-Type: application/gzip\r\n'
  printf 'Content-Disposition: attachment; filename="adguard-vpn-full-%s.tar.gz"\r\n' "$day"
  printf 'Cache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\n\r\n'
  tar -czf - "$@"
  exit $?
}

acquire_lock() {
  [ ! -d "$UPDATE_LOCK_DIR" ] || error_json "$ACTION" OPERATION_IN_PROGRESS 'CLI update is running' 'Wait for the CLI update to finish.' null 0 false
  mkdir "$LOCK_DIR" 2>/dev/null || error_json "$ACTION" OPERATION_IN_PROGRESS 'Another VPN operation is already running' 'Wait for the active operation to finish and retry.' null 0 false
  LOCK_HELD=true
  [ ! -d "$UPDATE_LOCK_DIR" ] || error_json "$ACTION" OPERATION_IN_PROGRESS 'CLI update is running' 'Wait for the CLI update to finish.' null 0 false
}

release_lock() {
  [ "$LOCK_HELD" = true ] && rmdir "$LOCK_DIR" 2>/dev/null || true
  LOCK_HELD=false
}

acquire_manual_vpn_lock() {
  if vpn_recovery_cancel; then
    record_user_event 'vpn.recovery.cancelled' 'Восстановление отменено пользователем' info
  fi
  [ ! -d "$UPDATE_LOCK_DIR" ] || error_json "$ACTION" OPERATION_IN_PROGRESS 'CLI update is running' 'Wait for the CLI update to finish.' null 0 false
  wait_seconds=0
  while ! mkdir "$LOCK_DIR" 2>/dev/null; do
    [ "$wait_seconds" -lt 85 ] || error_json "$ACTION" OPERATION_IN_PROGRESS 'Another VPN operation is still running' 'Retry the manual action.' null 0 false
    sleep 1
    wait_seconds=$((wait_seconds + 1))
    [ ! -d "$UPDATE_LOCK_DIR" ] || error_json "$ACTION" OPERATION_IN_PROGRESS 'CLI update is running' 'Wait for the CLI update to finish.' null 0 false
  done
  LOCK_HELD=true
  [ ! -d "$UPDATE_LOCK_DIR" ] || error_json "$ACTION" OPERATION_IN_PROGRESS 'CLI update is running' 'Wait for the CLI update to finish.' null 0 false
}
acquire_user_lock() {
  [ ! -d "$UPDATE_LOCK_DIR" ] || error_json "$ACTION" OPERATION_IN_PROGRESS 'CLI update is running' 'Wait for the CLI update to finish.' null 0 false
  wait_seconds=0
  while ! mkdir "$LOCK_DIR" 2>/dev/null; do
    [ "$wait_seconds" -lt 85 ] || error_json "$ACTION" OPERATION_IN_PROGRESS 'Another VPN operation is still running' 'Retry the manual action.' null 0 false
    sleep 1
    wait_seconds=$((wait_seconds + 1))
    [ ! -d "$UPDATE_LOCK_DIR" ] || error_json "$ACTION" OPERATION_IN_PROGRESS 'CLI update is running' 'Wait for the CLI update to finish.' null 0 false
  done
  LOCK_HELD=true
  [ ! -d "$UPDATE_LOCK_DIR" ] || error_json "$ACTION" OPERATION_IN_PROGRESS 'CLI update is running' 'Wait for the CLI update to finish.' null 0 false
}

new_data_file() {
  rm -f "$DATA_FILE"
  DATA_FILE="$(mktemp /tmp/adguard-vpn-panel.data.XXXXXX)" || error_json "$ACTION" INTERNAL_ERROR 'Could not prepare API response' 'Temporary response file could not be created.' null 0 false
}

status_data() {
  run_cli status || error_json "$ACTION" INTERNAL_ERROR 'Could not start AdGuard VPN CLI' 'Temporary command files could not be created.' null 0 false
  [ "$RUN_RC" -eq 0 ] && [ "$RUN_NOT_LOGGED_IN" = false ] || run_error "$ACTION"
  cleaned="$(cat "$RUN_OUT" | strip_ansi)"

  if printf '%s\n' "$cleaned" | grep -q '^VPN is disconnected'; then
    printf '%s\n' "$cleaned" | awk '/^Warning:/ {print}' | jq -Rsc 'split("\n") | map(select(length > 0))' | \
      jq -c --argjson last_location "$(last_location_data)" '{connected:false,location:null,last_location:$last_location.location,transport_mode:null,interface:null,warnings:.}' > "$DATA_FILE"
    cache_status_current
    return 0
  fi

  if printf '%s\n' "$cleaned" | grep -q '^Reconnecting to '; then
    location="$(printf '%s\n' "$cleaned" | sed -n 's/^Reconnecting to \(.*\) in .* mode, running on .*$/\1/p' | sed -n '1p')"
    [ -n "$location" ] || error_json "$ACTION" CLI_OUTPUT_UNRECOGNIZED 'VPN status format is not recognized' "$cleaned" "$RUN_RC" "$RUN_DURATION_MS" "$RUN_TRUNCATED"
    warnings="$(printf '%s\n' "$cleaned" | awk '/^Warning:/ {print}' | jq -Rsc 'split("\n") | map(select(length > 0))')"
    jq -cn --arg location "$location" --argjson warnings "$warnings" '{connected:false,reconnecting:true,location:$location,last_location:$location,transport_mode:null,interface:null,warnings:$warnings}' > "$DATA_FILE"
    cache_status_current
    return 0
  fi

  parsed="$(printf '%s\n' "$cleaned" | awk '
    /^Connected to / {
      value=$0
      sub(/^Connected to /, "", value)
      split(value, first, " in ")
      location=first[1]
      split(first[2], second, " mode, running on ")
      if (location != "" && second[1] != "" && second[2] != "") {
        print location "\t" second[1] "\t" second[2]
        exit
      }
    }')"

  [ -n "$parsed" ] || error_json "$ACTION" CLI_OUTPUT_UNRECOGNIZED 'VPN status format is not recognized' "$cleaned" "$RUN_RC" "$RUN_DURATION_MS" "$RUN_TRUNCATED"
  location="${parsed%%	*}"
  rest="${parsed#*	}"
  transport_mode="${rest%%	*}"
  interface="${rest#*	}"
  warnings="$(printf '%s\n' "$cleaned" | awk '/^Warning:/ {print}' | jq -Rsc 'split("\n") | map(select(length > 0))')"
  jq -cn --arg location "$location" --arg transport_mode "$transport_mode" --arg interface "$interface" --argjson warnings "$warnings" \
    '{connected:true,location:$location,last_location:$location,transport_mode:$transport_mode,interface:$interface,warnings:$warnings}' > "$DATA_FILE"
  cache_status_current
}

connect_data() {
  cleaned="$(cat "$RUN_OUT" | strip_ansi)"
  location="$(printf '%s\n' "$cleaned" | sed -n 's/^Successfully Connected to[[:space:]]*//p' | sed -n '1p')"
  [ -n "$location" ] || return 1
  jq -cn --arg location "$location" \
    '{connected:true,location:$location,last_location:$location,transport_mode:null,interface:null,warnings:[]}' > "$DATA_FILE"
  cache_status_current
}

locations_data() {
  run_cli list-locations || error_json "$ACTION" INTERNAL_ERROR 'Could not start AdGuard VPN CLI' 'Temporary command files could not be created.' null 0 false
  [ "$RUN_RC" -eq 0 ] && [ "$RUN_NOT_LOGGED_IN" = false ] || run_error "$ACTION"
  cleaned="$(cat "$RUN_OUT" | strip_ansi)"
  # Entware jq is compiled without Oniguruma, so capture()/test() are not
  # available. BusyBox awk parses the padded CLI table; jq only serializes
  # the already-separated fields into JSON.
  locations_tsv="$(printf '%s\n' "$cleaned" | awk '
    function trim(value) {
      sub(/^[[:space:]]+/, "", value)
      sub(/[[:space:]]+$/, "", value)
      return value
    }
    /^[A-Z][A-Z][[:space:]][[:space:]]/ {
      iso=$1
      rest=$0
      sub(/^[^[:space:]]+[[:space:]]+/, "", rest)
      if (!match(rest, /[[:space:]]+[0-9]+[[:space:]]*$/)) next
      ping=trim(substr(rest, RSTART, RLENGTH))
      rest=substr(rest, 1, RSTART - 1)
      if (!match(rest, /[[:space:]][[:space:]]+/)) next
      country=trim(substr(rest, 1, RSTART - 1))
      city=trim(substr(rest, RSTART + RLENGTH))
      if (iso != "" && country != "" && city != "" && ping != "") {
        # The CLI lists virtual locations as "City (Virtual)", but accepts
        # only the base city name as its --location argument.
        connect_target=city
        sub(/ \(Virtual\)$/, "", connect_target)
        print iso "\t" country "\t" city "\t" ping "\t" connect_target
      }
    }')"
  locations="$(printf '%s\n' "$locations_tsv" | jq -Rsc '
    split("\n")
    | map(select(length > 0) | split("\t") | select(length == 5)
      | {location_key:(.[0] + "|" + .[1] + "|" + .[2]), iso:.[0], country:.[1], city:.[2], ping_ms:(.[3] | tonumber), connect_target:.[4]})')"
  count="$(printf '%s' "$locations" | jq 'length')"
  [ "$count" -gt 0 ] || error_json "$ACTION" CLI_OUTPUT_UNRECOGNIZED 'Locations format is not recognized' "$cleaned" "$RUN_RC" "$RUN_DURATION_MS" "$RUN_TRUNCATED"
  jq -cn --argjson locations "$locations" '{locations:$locations}' > "$DATA_FILE"
  save_locations_cache "$(jq -c --argjson checked_at "$(date +%s)" '. + {checked_at:$checked_at}' "$DATA_FILE")" || error_json "$ACTION" STORAGE_ERROR 'Could not cache locations' 'The panel storage is unavailable.' null 0 false
}

mode_data() {
  run_cli site-exclusions mode || error_json "$ACTION" INTERNAL_ERROR 'Could not start AdGuard VPN CLI' 'Temporary command files could not be created.' null 0 false
  [ "$RUN_RC" -eq 0 ] && [ "$RUN_NOT_LOGGED_IN" = false ] || run_error "$ACTION"
  mode="$(cat "$RUN_OUT" | strip_ansi | sed -n 's/^Current exclusion mode is \(.*\)$/\1/p' | tr 'A-Z' 'a-z' | sed -n '1p')"
  case "$mode" in
    general|selective) jq -cn --arg value "$mode" '{value:$value}' > "$DATA_FILE"; cache_mode_current ;;
    *) error_json "$ACTION" CLI_OUTPUT_UNRECOGNIZED 'Exclusion mode format is not recognized' "$(cat "$RUN_OUT")" "$RUN_RC" "$RUN_DURATION_MS" "$RUN_TRUNCATED" ;;
  esac
}

health_data() {
  lighttpd_pids=''
  command -v pidof >/dev/null 2>&1 && lighttpd_pids="$(pidof lighttpd 2>/dev/null || true)"
  [ -n "$lighttpd_pids" ] && lighttpd_running=true || lighttpd_running=false
  [ -d "$STATE_DIR" ] && state_dir_exists=true || state_dir_exists=false
  [ -f "$FAVORITES_FILE" ] && favorites_file_exists=true || favorites_file_exists=false
  jq -cn \
    --arg cli_path "$CLI" \
    --arg jq_version "$(jq --version 2>/dev/null || true)" \
    --arg lighttpd_pids "$lighttpd_pids" \
    --argjson lighttpd_running "$lighttpd_running" \
    --argjson state_dir_exists "$state_dir_exists" \
    --argjson favorites_file_exists "$favorites_file_exists" \
    '{cli:{available:true,path:$cli_path},jq:{available:true,version:$jq_version},timeout:{available:true},lighttpd:{running:$lighttpd_running,pids:$lighttpd_pids},storage:{state_dir_exists:$state_dir_exists,favorites_file_exists:$favorites_file_exists}}' > "$DATA_FILE"
}

favorites_data() {
  if [ ! -f "$FAVORITES_FILE" ]; then
    printf '[]'
    return 0
  fi
  jq -ce 'if type == "array" and all(.[]; type == "string") then . else error("favorites must be string array") end' "$FAVORITES_FILE" 2>/dev/null || printf '[]'
}

settings_data() {
  [ -f "$SETTINGS_FILE" ] && jq -ce 'if type == "object" and (.desktop|type == "object") and (.mobile|type == "object") then .theme = (if (.theme == "evening" or .theme == "night" or .theme == "day") then .theme else "evening" end) else error("invalid settings") end' "$SETTINGS_FILE" 2>/dev/null || printf '%s' '{"theme":"evening","desktop":{"panelOpacity":"0.08","bgSize":"148","bgPosX":"97","bgPosY":"40"},"mobile":{"panelOpacity":"0.12","bgSize":"162","bgPosX":"84","bgPosY":"14"},"assets":{"backgroundPath":null,"faviconPath":null}}'
}

save_json_file() {
  target="$1" content="$2"; mkdir -p "$STATE_DIR" || return 1
  temp="$(mktemp "$STATE_DIR/state.XXXXXX")" || return 1
  printf '%s' "$content" > "$temp" && chmod 600 "$temp" && mv "$temp" "$target" || { rm -f "$temp"; return 1; }
}

status_cache_data() {
  [ -f "$STATUS_CACHE_FILE" ] || return 1
  jq -ce 'select(type == "object" and (.connected | type == "boolean"))' "$STATUS_CACHE_FILE" 2>/dev/null
}
mode_cache_data() {
  [ -f "$MODE_CACHE_FILE" ] || return 1
  jq -ce 'select(type == "object" and (.value == "general" or .value == "selective"))' "$MODE_CACHE_FILE" 2>/dev/null
}
cache_status_current() {
  current="$(cat "$DATA_FILE")"
  if [ ! -f "$STATUS_CACHE_FILE" ] || [ "$(cat "$STATUS_CACHE_FILE")" != "$current" ]; then
    save_json_file "$STATUS_CACHE_FILE" "$current" || true
  fi
  printf '%s\n' "$(date +%s)" > "$STATUS_CHECKED_FILE" 2>/dev/null || true
}
cache_mode_current() {
  updated="$(jq -c --argjson checked_at "$(date +%s)" '. + {checked_at:$checked_at}' "$DATA_FILE")"
  if [ ! -f "$MODE_CACHE_FILE" ] || [ "$(cat "$MODE_CACHE_FILE")" != "$updated" ]; then
    save_json_file "$MODE_CACHE_FILE" "$updated" || true
  fi
}
snapshot_data() {
  status="$(status_cache_data 2>/dev/null || printf null)"
  mode="$(mode_cache_data 2>/dev/null || printf null)"
  locations="$(locations_cache_data 2>/dev/null || printf null)"
  jq -cn --argjson status "$status" --argjson mode "$mode" --argjson locations "$locations" --argjson now "$(date +%s)" \
    --argjson favorites "$(favorites_data)" --argjson appearance "$(settings_data)" \
    '{status:$status,mode:$mode,locations:$locations,favorites:$favorites,appearance:$appearance,now:$now}'
}
background_read_data() {
  kind="$1"
  [ ! -d "$UPDATE_LOCK_DIR" ] && mkdir "$LOCK_DIR" 2>/dev/null || error_json "$ACTION" OPERATION_IN_PROGRESS 'Another VPN operation is already running' "$(date +%s)" null 0 false
  LOCK_HELD=true
  [ ! -d "$UPDATE_LOCK_DIR" ] || error_json "$ACTION" OPERATION_IN_PROGRESS 'CLI update is running' 'Retry after the update.' null 0 false
  case "$kind" in
    status)
      coalesce_since="$(printf '%s' "$REQUEST_BODY" | jq -r '.coalesce_since // 0')"
      case "$coalesce_since" in ''|*[!0-9]*) coalesce_since=0 ;; esac
      checked="$(cat "$STATUS_CHECKED_FILE" 2>/dev/null || printf 0)"
      case "$checked" in ''|*[!0-9]*) checked=0 ;; esac
      cached="$(status_cache_data 2>/dev/null || true)"
      if [ -n "$cached" ] && [ "$coalesce_since" -gt 0 ] && [ "$checked" -ge "$coalesce_since" ]; then printf '%s' "$cached" > "$DATA_FILE"; else status_data; fi
      ;;
    locations)
      coalesce_since="$(printf '%s' "$REQUEST_BODY" | jq -r '.coalesce_since // 0')"
      case "$coalesce_since" in ''|*[!0-9]*) coalesce_since=0 ;; esac
      cached="$(locations_cache_data 2>/dev/null || true)"
      checked="$(printf '%s' "$cached" | jq -r '.checked_at // 0' 2>/dev/null)"
      case "$checked" in ''|*[!0-9]*) checked=0 ;; esac
      if [ -n "$cached" ] && [ "$coalesce_since" -gt 0 ] && [ "$checked" -gt "$coalesce_since" ]; then printf '%s' "$cached" > "$DATA_FILE"; else locations_data; fi
      ;;
    mode)
      coalesce_since="$(printf '%s' "$REQUEST_BODY" | jq -r '.coalesce_since // 0')"
      case "$coalesce_since" in ''|*[!0-9]*) coalesce_since=0 ;; esac
      cached="$(mode_cache_data 2>/dev/null || true)"
      checked="$(printf '%s' "$cached" | jq -r '.checked_at // 0' 2>/dev/null)"
      case "$checked" in ''|*[!0-9]*) checked=0 ;; esac
      if [ -n "$cached" ] && [ "$coalesce_since" -gt 0 ] && [ "$checked" -gt "$coalesce_since" ]; then printf '%s' "$cached" > "$DATA_FILE"; else mode_data; fi
      ;;
  esac
  release_lock
}

last_location_data() { [ -f "$LAST_LOCATION_FILE" ] && jq -ce 'if type == "object" and ((.location|type == "string") or .location == null) then . else error("invalid last location") end' "$LAST_LOCATION_FILE" 2>/dev/null || printf '%s' '{"location":null}'; }
save_last_location() { value="$(jq -cn --arg location "$1" '{location:$location}')" || return 1; save_json_file "$LAST_LOCATION_FILE" "$value"; }

locations_cache_data() {
  [ -f "$LOCATIONS_CACHE_FILE" ] || return 1
  jq -ce 'if type == "object" and (.locations | type == "array") and all(.locations[]; type == "object" and (.location_key | type == "string") and (.connect_target | type == "string")) then . else error("invalid locations cache") end' "$LOCATIONS_CACHE_FILE" 2>/dev/null
}

save_locations_cache() { save_json_file "$LOCATIONS_CACHE_FILE" "$1"; }

save_current_location() {
  location="$(jq -r '.location // empty' "$DATA_FILE")"
  [ -n "$location" ] && save_last_location "$location" || true
}

appearance_set() {
  device="$(printf '%s' "$REQUEST_BODY" | jq -r '.device // empty')"
  [ "$device" = desktop ] || [ "$device" = mobile ] || return 1
  values="$(printf '%s' "$REQUEST_BODY" | jq -c '.settings // empty')"
  printf '%s' "$values" | jq -e 'type == "object" and (.panelOpacity|tonumber? >= 0 and tonumber? <= 0.9) and (.bgSize|tonumber? >= 50 and tonumber? <= 300) and (.bgPosX|tonumber? >= 0 and tonumber? <= 100) and (.bgPosY|tonumber? >= 0 and tonumber? <= 100)' >/dev/null 2>&1 || return 1
  updated="$(settings_data | jq -c --arg device "$device" --argjson values "$values" '.[$device]=$values')" || return 1
  save_json_file "$SETTINGS_FILE" "$updated" || return 1
  printf '%s' "$updated"
}

appearance_upload() {
  type="$(printf '%s' "$REQUEST_BODY" | jq -r '.type // empty')"
  data="$(printf '%s' "$REQUEST_BODY" | jq -r '.data // empty')"
  case "$data" in
    data:image/webp\;base64,*) ext=webp ;;
    data:image/jpeg\;base64,*) ext=jpg ;;
    data:image/png\;base64,*) ext=png ;;
    data:image/x-icon\;base64,*) ext=ico ;;
    *) return 1 ;;
  esac
  case "$type" in
    background)
      case "$ext" in webp|jpg|png) ;; *) return 1 ;; esac
      target="/opt/share/www/vpn-panel/assets/anime-poster.webp"
      max=2097152
      ;;
    favicon)
      case "$ext" in ico|png) ;; *) return 1 ;; esac
      target="/opt/share/www/vpn-panel/favicon.ico"
      max=102400
      ;;
    *) return 1;;
  esac
  temp="$(mktemp /tmp/adguard-vpn-panel.upload.XXXXXX)" || return 1
  printf '%s' "${data#*,}" | base64 -d > "$temp" 2>/dev/null || { rm -f "$temp"; return 1; }
  size="$(wc -c < "$temp")"; [ "$size" -le "$max" ] || { rm -f "$temp"; return 1; }
  mv "$temp" "$target" || return 1
  settings_data
}

save_favorites() {
  content="$1"
  mkdir -p "$STATE_DIR" || return 1
  temp="$(mktemp "$STATE_DIR/favorites.XXXXXX")" || return 1
  printf '%s' "$content" > "$temp" || { rm -f "$temp"; return 1; }
  chmod 600 "$temp" || { rm -f "$temp"; return 1; }
  mv "$temp" "$FAVORITES_FILE"
}

location_key_from_request() {
  printf '%s' "$REQUEST_BODY" | jq -r '.location_key // empty'
}

appearance_theme_set() {
  theme="$(printf '%s' "$REQUEST_BODY" | jq -r '.theme // empty')"
  case "$theme" in evening|night|day) ;; *) return 1 ;; esac
  updated="$(settings_data | jq -c --arg theme "$theme" '.theme=$theme')" || return 1
  save_json_file "$SETTINGS_FILE" "$updated" || return 1
  printf '%s' "$updated"
}

exclusions_state() {
  mkdir -p "$EXCLUSIONS_DIR" || return 1
  if ! jq -e '.schedule and (.general_url|type == "string") and (.selective_url|type == "string")' "$EXCLUSIONS_STATE_FILE" >/dev/null 2>&1; then
    initial="$(jq -cn --arg general "$DEFAULT_GENERAL_URL" --arg selective "$DEFAULT_SELECTIVE_URL" '{general_url:$general,selective_url:$selective,schedule:"05:00",last_scheduled_date:null}')" || return 1
    save_exclusions_state "$initial" || return 1
  fi
  current="$(jq -c . "$EXCLUSIONS_STATE_FILE")" || return 1
  normalized="$(exclusions_normalize_state_json "$current")" || return 1
  [ "$normalized" = "$current" ] || save_exclusions_state "$normalized" || return 1
  printf '%s' "$normalized"
}

exclusions_status() {
  if [ -x "$EXCLUSIONS_WORKER" ]; then
    worker_status="$("$EXCLUSIONS_WORKER" status 2>/dev/null || true)"
    if [ -n "$worker_status" ] && printf '%s' "$worker_status" | jq -e '.version == 2 and (.modes|type == "object")' >/dev/null 2>&1; then
      printf '%s' "$worker_status"
      return 0
    fi
  fi
  if [ -s "$EXCLUSIONS_STATUS_FILE" ] && jq -e '.version == 2' "$EXCLUSIONS_STATUS_FILE" >/dev/null 2>&1; then
    cat "$EXCLUSIONS_STATUS_FILE"
  else
    printf '%s' '{"version":2,"active_job":null,"last_job":null,"modes":{"general":{},"selective":{}}}'
  fi
}

next_minute_at() {
  seconds="$(date +%s 2>/dev/null)"
  case "$seconds" in
    ''|*[!0-9]*) printf '%s' next-minute ;;
    *) date -d "@$((seconds+60))" '+%Y-%m-%dT%H:%M:%S' 2>/dev/null || printf '%s' next-minute ;;
  esac
}

tomorrow_at_schedule() {
  schedule_value="$1"; seconds="$(date +%s 2>/dev/null)"
  case "$seconds" in
    ''|*[!0-9]*) printf 'tomorrowT%s:00' "$schedule_value" ;;
    *) tomorrow="$(date -d "@$((seconds+86400))" +%F 2>/dev/null || true)"; [ -n "$tomorrow" ] && printf '%sT%s:00' "$tomorrow" "$schedule_value" || printf 'tomorrowT%s:00' "$schedule_value" ;;
  esac
}

schedule_next_attempt() {
  schedule_value="$1"; last_date="$2"; today="$(date +%F)"
  clock_hm="${PANEL_SCHEDULER_NOW_HM:-$(date +%H:%M)}"
  current_hour="$(printf '%s' "${clock_hm%:*}" | sed 's/^0//')"; current_minute="$(printf '%s' "${clock_hm#*:}" | sed 's/^0//')"; [ -n "$current_hour" ] || current_hour=0; [ -n "$current_minute" ] || current_minute=0
  schedule_hour="${schedule_value%:*}"; schedule_minute="${schedule_value#*:}"; schedule_hour="$(printf '%s' "$schedule_hour" | sed 's/^0//')"; schedule_minute="$(printf '%s' "$schedule_minute" | sed 's/^0//')"; [ -n "$schedule_hour" ] || schedule_hour=0; [ -n "$schedule_minute" ] || schedule_minute=0
  if [ "$last_date" = "$today" ]; then
    tomorrow_at_schedule "$schedule_value"
  elif [ $((current_hour*60+current_minute)) -ge $((schedule_hour*60+schedule_minute)) ]; then
    next_minute_at
  else
    printf '%sT%s:00' "$today" "$schedule_value"
  fi
}

exclusions_scheduler() {
  config="$1"; schedule_value="$(printf '%s' "$config" | jq -r '.schedule')"; last_date="$(printf '%s' "$config" | jq -r '.last_scheduled_date // ""')"
  if [ -s "$EXCLUSIONS_SCHEDULER_FILE" ] && jq -e --arg schedule "$schedule_value" '.version == 1 and .schedule == $schedule and (.decision|type == "string")' "$EXCLUSIONS_SCHEDULER_FILE" >/dev/null 2>&1; then
    cat "$EXCLUSIONS_SCHEDULER_FILE"
  else
    next_attempt="$(schedule_next_attempt "$schedule_value" "$last_date")"
    jq -cn --arg schedule "$schedule_value" --arg last_date "$last_date" --arg next_attempt "$next_attempt" '{version:1,checked_at:null,schedule:$schedule,last_scheduled_date:(if $last_date=="" then null else $last_date end),decision:"awaiting_check",next_attempt_at:(if $next_attempt=="" then null else $next_attempt end),trigger:"scheduled",message:"Ожидание первой проверки cron"}'
  fi
}

save_exclusions_state() {
  value="$1"; temp="$(mktemp "$EXCLUSIONS_DIR/state.XXXXXX")" || return 1
  printf '%s\n' "$value" > "$temp" || return 1
  chmod 600 "$temp" 2>/dev/null || true
  mv "$temp" "$EXCLUSIONS_STATE_FILE"
}

start_exclusions_task() {
  task="$1"
  [ -x "$EXCLUSIONS_WORKER" ] || return 2
  result="$("$EXCLUSIONS_WORKER" enqueue "$task" 2>/dev/null)" || return 2
  printf '%s' "$result" | jq -e '(.accepted|type == "boolean") and (.status.version == 2)' >/dev/null 2>&1 || return 2
  printf '%s' "$result"
}

reconcile_cli_notice() {
  [ -s "$UPDATE_NOTICE_FILE" ] && [ -x "$CLI" ] && [ ! -d "$UPDATE_LOCK_DIR" ] || return 0
  target="$(jq -er '.version | strings' "$UPDATE_NOTICE_FILE" 2>/dev/null)" || return 0
  running_version="$(timeout -k 1 4 "$CLI" --version 2>/dev/null)" || return 0
  installed="$(printf '%s\n' "$running_version" | cli_payload | sed -n 's/^AdGuard VPN CLI v\([0-9.]*\)[[:space:]]*$/\1/p')"
  cli_version_reached "$installed" "$target" || return 0
  [ ! -d "$UPDATE_LOCK_DIR" ] && [ "$(jq -r '.version' "$UPDATE_NOTICE_FILE" 2>/dev/null)" = "$target" ] || return 0
  rm -f "$UPDATE_NOTICE_FILE" || true
}

reap_update_lock() (
  # A concurrent reader must not remove the next job's lock. Starting a job
  # also checks this operation gate before publishing its identifier.
  if [ -d "$UPDATE_LOCK_DIR" ]; then
    job_id="$(cat "$UPDATE_LOCK_DIR/job_id" 2>/dev/null)"
    observed_pid="$(cat "$UPDATE_LOCK_DIR/pid" 2>/dev/null)"
    pid="$observed_pid"
    created="$(cat "$UPDATE_LOCK_DIR/created" 2>/dev/null)"
    case "$pid" in ''|*[!0-9]*)
      case "$created" in ''|*[!0-9]*) created="$(stat -c %Y "$UPDATE_LOCK_DIR" 2>/dev/null)" || exit 0 ;; esac
      if [ "$(( $(date +%s) - created ))" -gt 30 ]; then pid=0; else pid=1; fi
      ;;
    esac
    if [ "$pid" -eq 0 ] || { [ "$pid" -ne 1 ] && ! kill -0 "$pid" 2>/dev/null; }; then
      mkdir "$LOCK_DIR" 2>/dev/null || exit 0
      trap 'rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT
      [ -d "$UPDATE_LOCK_DIR" ] &&
        [ "$(cat "$UPDATE_LOCK_DIR/job_id" 2>/dev/null)" = "$job_id" ] &&
        [ "$(cat "$UPDATE_LOCK_DIR/pid" 2>/dev/null)" = "$observed_pid" ] || exit 0
      if [ -n "$job_id" ] && [ -s "$UPDATE_STATUS_FILE" ] && jq -e --arg owner "$job_id" '.result == "running" and .job_id == $owner' "$UPDATE_STATUS_FILE" >/dev/null 2>&1; then
        update_log_file="$STATE_DIR/cli-$(date +%F).jsonl"
        entry="$(jq -cn --arg kind update --arg event interrupted --arg job_id "$job_id" --arg phase interrupted --arg message 'Update worker stopped unexpectedly' --argjson timestamp_ms "$(now_ms)" '{kind:$kind,event:$event,job_id:$job_id,phase:$phase,message:$message,timestamp_ms:$timestamp_ms}' 2>/dev/null)" || entry=''
        [ -z "$entry" ] || { printf '%s\n' "$entry" >> "$update_log_file"; chmod 600 "$update_log_file"; }
        activity_entry="$(jq -cn --arg kind event --arg event cli.update --arg job_id "$job_id" --arg phase interrupted --arg label 'Обновление CLI прервано' --arg result error --arg log_file "$update_log_file" --argjson timestamp_ms "$(now_ms)" '{kind:$kind,event:$event,job_id:$job_id,phase:$phase,label:$label,result:$result,log_file:$log_file,timestamp_ms:$timestamp_ms}' 2>/dev/null)" || activity_entry=''
        [ -z "$activity_entry" ] || { printf '%s\n' "$activity_entry" >> "$(activity_file_for_day "$(date +%F)")"; chmod 600 "$(activity_file_for_day "$(date +%F)")"; }
      fi
      # Recover only a dead worker with a durable pending transaction.
      cli_path=$(readlink -f "${CLI:-/opt/bin/adguardvpn-cli}" 2>/dev/null)
      if [ -n "$job_id" ] && [ -n "$cli_path" ] && [ -f "$cli_path.panel-recovery/pending" ] &&
         [ -x "$UPDATE_WORKER" ] && [ ! -d "$EXCLUSIONS_DIR/lock" ]; then
        date +%s > "$UPDATE_LOCK_DIR/created" && rm -f "$UPDATE_LOCK_DIR/pid" || exit 0
        "$UPDATE_WORKER" recover "$job_id" </dev/null >/dev/null 2>&1 &
        exit 0
      fi
      rm -f "$UPDATE_LOCK_DIR/job_id" "$UPDATE_LOCK_DIR/pid" "$UPDATE_LOCK_DIR/created" 2>/dev/null || true
      rmdir "$UPDATE_LOCK_DIR" 2>/dev/null || true
    fi
  fi
)

update_status_data() {
  [ ! -d "$UPDATE_LOCK_DIR" ] || reap_update_lock
  # Read first, then check ownership. Never overwrite a newer worker's status.
  status_json="$(cat "$UPDATE_STATUS_FILE" 2>/dev/null)" || status_json=''
  if [ -d "$UPDATE_LOCK_DIR" ]; then
    owner="$(cat "$UPDATE_LOCK_DIR/job_id" 2>/dev/null)"
    printf '%s\n' "$status_json" | jq -ce --arg owner "$owner" '
      select($owner != "" and .job_id == $owner and .result != null)
    ' 2>/dev/null || printf '%s\n' '{"result":"running","phase":"queued"}'
  elif [ -z "$status_json" ]; then
    printf '%s\n' '{"result":"idle"}'
  else
    printf '%s\n' "$status_json" | jq -ce '
      objects | select(.result != null) |
      if .result == "running" then
        .result="error" | .phase="interrupted" |
        .message="Панель не получила итог обновления. Проверьте версию CLI и свободное место перед повтором."
      else . end' 2>/dev/null || printf '%s\n' '{"result":"error","phase":"invalid","message":"Не удалось прочитать состояние обновления"}'
  fi
}

start_cli_update() {
  [ -s "$UPDATE_NOTICE_FILE" ] && jq -e '.version | type == "string"' "$UPDATE_NOTICE_FILE" >/dev/null 2>&1 || return 2
  [ -x "$UPDATE_WORKER" ] || return 2
  # BusyBox df may wrap the device name onto a separate line.
  df -k "$STATE_DIR" 2>/dev/null | awk 'END {exit !(NF >= 5 && $(NF-2) ~ /^[0-9]+$/ && $(NF-2) > 0)}' || return 4
  mkdir "$UPDATE_LOCK_DIR" 2>/dev/null || return 3
  if [ -d "$LOCK_DIR" ] || [ -d "$EXCLUSIONS_DIR/lock" ] || login_is_running; then
    rmdir "$UPDATE_LOCK_DIR" 2>/dev/null || true
    return 3
  fi
  job_id="$(date +%s)-$$"
  if ! { printf '%s\n' "$job_id" > "$UPDATE_LOCK_DIR/job_id" && printf '%s\n' "$(date +%s)" > "$UPDATE_LOCK_DIR/created"; }; then
    rm -f "$UPDATE_LOCK_DIR/job_id" "$UPDATE_LOCK_DIR/created"; rmdir "$UPDATE_LOCK_DIR" 2>/dev/null || true
    return 2
  fi
  umask 077
  temp="$(mktemp "$STATE_DIR/.cli-update-status.XXXXXX")" || temp=''
  if [ -z "$temp" ] || ! jq -cn --arg id "$job_id" '{job_id:$id,phase:"queued",result:"running",message:"Обновление поставлено в очередь"}' > "$temp" || ! mv -f "$temp" "$UPDATE_STATUS_FILE"; then
    [ -z "$temp" ] || rm -f "$temp"
    rm -f "$UPDATE_LOCK_DIR/job_id" "$UPDATE_LOCK_DIR/created"; rmdir "$UPDATE_LOCK_DIR" 2>/dev/null || true
    return 2
  fi
  "$UPDATE_WORKER" run "$job_id" </dev/null >/dev/null 2>&1 &
  printf '%s\n' "$job_id"
}

command -v jq >/dev/null 2>&1 || error_json unknown DEPENDENCY_MISSING 'jq is unavailable' 'Install jq before starting Panel v4.' null 0 false
read_request

if [ "$ACTION" = panel.snapshot.get ]; then
  ok_json "$ACTION" "$(snapshot_data)"
fi
case "$ACTION" in
  vpn.status.get)
    [ "$(printf '%s' "$REQUEST_BODY" | jq -r '.background // false')" = true ] && snapshot_refresh_schedule 600 || true ;;
  panel.status.refresh|panel.locations.refresh|exclusions.mode.set|vpn.connect.last|vpn.connect.fastest|vpn.connect.location|vpn.disconnect)
    snapshot_refresh_schedule 600 || true ;;
esac
if [ "$ACTION" = cli.update.status ]; then
  reconcile_cli_notice
  ok_json "$ACTION" "$(update_status_data)"
fi
case "$ACTION" in
  journal.download)
    day="$(activity_day_from_request)" || error_json "$ACTION" INVALID_DATE 'Invalid journal date' 'Use YYYY-MM-DD.' null 0 false
    send_full_journal_download "$day"
    ;;
esac
require_prerequisites

case "$ACTION" in
  cli.update.start)
    job_id="$(start_cli_update)"; update_rc=$?
    case "$update_rc" in
      0) ok_json "$ACTION" "$(jq -cn --arg id "$job_id" '{job_id:$id,result:"running"}')" ;;
      3) error_json "$ACTION" OPERATION_IN_PROGRESS 'Another CLI operation is running' 'Wait for the current operation to finish.' null 0 false ;;
      4) error_json "$ACTION" UPDATE_STORAGE_UNAVAILABLE 'Нет свободного места для обновления CLI или не удалось определить его объём' 'Проверьте накопитель Entware.' null 0 false ;;
      *) error_json "$ACTION" UPDATE_UNAVAILABLE 'No CLI update is available' 'An update must first be detected in a normal CLI response.' null 0 false ;;
    esac
    ;;
  vpn.status.get)
    new_data_file
    if [ "$(printf '%s' "$REQUEST_BODY" | jq -r '.background // false')" = true ]; then background_read_data status; else status_data; fi
    ok_json "$ACTION" "$(cat "$DATA_FILE")"
    ;;
  locations.list)
    new_data_file
    if [ "$(printf '%s' "$REQUEST_BODY" | jq -r '.background // false')" = true ]; then background_read_data locations; else locations_data; fi
    ok_json "$ACTION" "$(cat "$DATA_FILE")"
    ;;
  exclusions.mode.get)
    new_data_file
    if [ "$(printf '%s' "$REQUEST_BODY" | jq -r '.background // false')" = true ]; then background_read_data mode; else mode_data; fi
    ok_json "$ACTION" "$(cat "$DATA_FILE")"
    ;;
  exclusions.sync.get)
    config="$(exclusions_state)" || error_json "$ACTION" STORAGE_ERROR 'Could not read exclusions settings' 'The exclusions storage is unavailable.' null 0 false
    ok_json "$ACTION" "$(jq -cn --argjson config "$config" --argjson status "$(exclusions_status)" --argjson scheduler "$(exclusions_scheduler "$config")" '{general:{url:$config.general_url},selective:{url:$config.selective_url},schedule:$config.schedule,status:$status,scheduler:$scheduler}')"
    ;;
  exclusions.sync.url.set)
    mode="$(printf '%s' "$REQUEST_BODY" | jq -r '.mode // empty')"
    url="$(printf '%s' "$REQUEST_BODY" | jq -r '.url // empty')"
    case "$mode" in general|selective) ;; *) error_json "$ACTION" INVALID_MODE 'Invalid exclusion mode' 'Use general or selective.' null 0 false ;; esac
    { [ -z "$url" ] || { [ "${#url}" -le 2048 ] && printf '%s' "$url" | grep -qE '^https?://[^[:space:]]+$'; }; } || error_json "$ACTION" INVALID_URL 'Invalid source URL' 'Use an HTTP or HTTPS URL without spaces.' null 0 false
    url="$(exclusions_canonical_source_url "$url")" || error_json "$ACTION" INVALID_URL 'Invalid source URL' 'The source URL could not be normalized.' null 0 false
    config="$(exclusions_state)" || error_json "$ACTION" STORAGE_ERROR 'Could not read exclusions settings' 'The exclusions storage is unavailable.' null 0 false
    updated="$(printf '%s' "$config" | jq -c --arg mode "$mode" --arg url "$url" '.[$mode + "_url"]=$url')"
    save_exclusions_state "$updated" || error_json "$ACTION" STORAGE_ERROR 'Could not save source URL' 'The exclusions storage is unavailable.' null 0 false
    record_user_event 'exclusions.url.save' "URL сохранён: $mode" success
    ok_json "$ACTION" "$(jq -cn --arg mode "$mode" --arg url "$url" '{mode:$mode,url:$url}')"
    ;;
  exclusions.sync.schedule.set)
    schedule="$(printf '%s' "$REQUEST_BODY" | jq -r '.schedule // empty')"
    printf '%s' "$schedule" | grep -qE '^([01][0-9]|2[0-3]):[0-5][0-9]$' || error_json "$ACTION" INVALID_SCHEDULE 'Invalid daily time' 'Use HH:MM in router local time.' null 0 false
    config="$(exclusions_state)" || error_json "$ACTION" STORAGE_ERROR 'Could not read exclusions settings' 'The exclusions storage is unavailable.' null 0 false
    previous_schedule="$(printf '%s' "$config" | jq -r '.schedule')"
    previous_last_date="$(printf '%s' "$config" | jq -r '.last_scheduled_date // ""')"
    changed=false; [ "$schedule" = "$previous_schedule" ] || changed=true
    if [ "$changed" = true ]; then
      updated="$(printf '%s' "$config" | jq -c --arg schedule "$schedule" '.schedule=$schedule | .last_scheduled_date=null')"
      resulting_last_date=''
    else
      updated="$config"; resulting_last_date="$previous_last_date"
    fi
    save_exclusions_state "$updated" || error_json "$ACTION" STORAGE_ERROR 'Could not save schedule' 'The exclusions storage is unavailable.' null 0 false
    if [ "$changed" = true ]; then
      rm -f "$EXCLUSIONS_SCHEDULER_FILE" "$EXCLUSIONS_SCHEDULER_EVENT_KEY_FILE" 2>/dev/null || true
      decision=schedule_changed
      label="Время синхронизации изменено: $previous_schedule → $schedule; дневной ограничитель сброшен"
    else
      decision=schedule_unchanged
      label="Время синхронизации не изменилось: $schedule"
    fi
    next_attempt="$(schedule_next_attempt "$schedule" "$resulting_last_date")"
    if [ "$changed" = true ]; then
      event_extra="$(jq -cn --arg schedule "$schedule" --arg previous_schedule "$previous_schedule" --arg last_date "$previous_last_date" --arg decision "$decision" --arg next_attempt "$next_attempt" --arg trigger manual '{schedule:$schedule,previous_schedule:$previous_schedule,last_scheduled_date:(if $last_date=="" then null else $last_date end),decision:$decision,next_attempt_at:(if $next_attempt=="" then null else $next_attempt end),trigger:$trigger,daily_guard_reset:true}')"
      record_user_event 'exclusions.schedule.save' "$label" success '' "$event_extra"
    fi
    ok_json "$ACTION" "$(jq -cn --arg schedule "$schedule" --arg previous_schedule "$previous_schedule" --arg decision "$decision" --arg next_attempt "$next_attempt" --argjson changed "$changed" '{schedule:$schedule,previous_schedule:$previous_schedule,changed:$changed,decision:$decision,next_attempt_at:$next_attempt}')"
    ;;
  exclusions.sync.start|exclusions.sync.clear|exclusions.clear.start)
    task=sync
    case "$ACTION" in exclusions.sync.clear|exclusions.clear.start) task=clear ;; esac
    task_result="$(start_exclusions_task "$task")" || error_json "$ACTION" WORKER_UNAVAILABLE 'Exclusions worker is unavailable' 'Deploy Panel v4 again to install the sync worker.' null 0 false
    ok_json "$ACTION" "$task_result"
    ;;
  panel.health.get)
    new_data_file
    health_data
    ok_json "$ACTION" "$(cat "$DATA_FILE")"
    ;;
  auth.login.start)
    login="$(start_login)" || error_json "$ACTION" LOGIN_START_FAILED 'Could not start AdGuard VPN login' 'The login process could not be started.' null 0 false
    ok_json "$ACTION" "$login"
    ;;
  auth.login.status)
    ok_json "$ACTION" "$(login_status_data)"
    ;;
  auth.login.speed)
    login="$(speed_up_login)" || error_json "$ACTION" LOGIN_NOT_ACTIVE 'No active AdGuard VPN login' 'Start a login before requesting an immediate check.' null 0 false
    ok_json "$ACTION" "$login"
    ;;
  panel.status.refresh)
    new_data_file
    acquire_user_lock
    status_data
    status="$(cat "$DATA_FILE")"
    new_data_file
    mode_data
    mode="$(cat "$DATA_FILE")"
    release_lock
    record_user_event 'status.refresh' 'Статус и режим обновлены' info
    ok_json "$ACTION" "$(jq -cn --argjson status "$status" --argjson mode "$mode" '{status:$status,mode:$mode}')"
    ;;
  panel.locations.refresh)
    new_data_file
    acquire_user_lock
    locations_data
    locations="$(cat "$DATA_FILE")"
    release_lock
    record_user_event 'locations.refresh' 'Список локаций обновлён' info
    ok_json "$ACTION" "$locations"
    ;;
  panel.diagnostics.run)
    new_data_file
    health_data
    record_user_event 'diagnostics.run' 'Диагностика завершена' success
    ok_json "$ACTION" "$(cat "$DATA_FILE")"
    ;;
  appearance.get)
    ok_json "$ACTION" "$(jq -cn --argjson settings "$(settings_data)" '{settings:$settings}')"
    ;;
  appearance.theme.set)
    updated="$(appearance_theme_set)" || error_json "$ACTION" INVALID_APPEARANCE 'Invalid color theme' 'Use evening, night, or day.' null 0 false
    ok_json "$ACTION" "$(jq -cn --argjson settings "$updated" '{settings:$settings}')"
    ;;
  appearance.set)
    updated="$(appearance_set)" || error_json "$ACTION" INVALID_APPEARANCE 'Invalid appearance settings' 'Use a supported device and values within the panel ranges.' null 0 false
    record_user_event 'appearance.save' 'Оформление сохранено' success
    ok_json "$ACTION" "$(jq -cn --argjson settings "$updated" '{settings:$settings}')"
    ;;
  appearance.upload)
    updated="$(appearance_upload)" || error_json "$ACTION" INVALID_ASSET 'Invalid image upload' 'Use an allowed image type and size.' null 0 false
    upload_type="$(printf '%s' "$REQUEST_BODY" | jq -r '.type')"
    [ "$upload_type" = background ] && record_user_event 'appearance.background' 'Фон обновлён' success || record_user_event 'appearance.favicon' 'Favicon обновлён' success
    ok_json "$ACTION" "$(jq -cn --argjson settings "$updated" '{uploaded:true,settings:$settings}')"
    ;;
  last-location.get)
    ok_json "$ACTION" "$(last_location_data)"
    ;;
  activity.list)
    day="$(activity_day_from_request)" || error_json "$ACTION" INVALID_DATE 'Invalid journal date' 'Use YYYY-MM-DD.' null 0 false
    offset="$(activity_offset_from_request)" || error_json "$ACTION" INVALID_OFFSET 'Invalid journal offset' 'Use a non-negative integer offset.' null 0 false
    new_data_file
    activity_page_data "$day" "$offset" || error_json "$ACTION" STORAGE_ERROR 'Could not read activity journal' 'The panel journal could not be read.' null 0 false
    ok_json_file "$ACTION" "$DATA_FILE"
    ;;
  activity.recent)
    new_data_file
    activity_recent_data || error_json "$ACTION" STORAGE_ERROR 'Could not read recent activity' 'The panel journal could not be read.' null 0 false
    ok_json_file "$ACTION" "$DATA_FILE"
    ;;
  activity.download)
    day="$(activity_day_from_request)" || error_json "$ACTION" INVALID_DATE 'Invalid journal date' 'Use YYYY-MM-DD.' null 0 false
    send_activity_download "$day"
    ;;
  activity.days)
    new_data_file
    activity_days_data || error_json "$ACTION" STORAGE_ERROR 'Could not read activity journal' 'The panel storage is unavailable.' null 0 false
    ok_json "$ACTION" "$(cat "$DATA_FILE")"
    ;;
  activity.clear)
    clear_activity || error_json "$ACTION" STORAGE_ERROR 'Could not clear activity journal' 'The panel storage is unavailable.' null 0 false
    ok_json "$ACTION" '{"cleared":true}'
    ;;
  exclusions.mode.set)
    mode="$(printf '%s' "$REQUEST_BODY" | jq -r '.mode // empty')"
    case "$mode" in general|selective) ;; *) error_json "$ACTION" INVALID_MODE 'Invalid exclusion mode' 'Use general or selective.' null 0 false ;; esac
    acquire_user_lock
    run_cli site-exclusions mode "$mode" || error_json "$ACTION" INTERNAL_ERROR 'Could not start AdGuard VPN CLI' 'Temporary command files could not be created.' null 0 false
    release_lock
    [ "$RUN_RC" -eq 0 ] && [ "$RUN_NOT_LOGGED_IN" = false ] || run_error "$ACTION"
    if cat "$RUN_OUT" | strip_ansi | grep -qi 'already[[:space:]].*\(set\|selected\)'; then
      outcome=already_selected
      case "$mode" in general) label='Режим уже выбран: General' ;; selective) label='Режим уже выбран: Selective' ;; esac
    else
      outcome=changed
      case "$mode" in general) label='Режим переключён: General' ;; selective) label='Режим переключён: Selective' ;; esac
    fi
    save_json_file "$MODE_CACHE_FILE" "$(jq -cn --arg value "$mode" --argjson checked_at "$(date +%s)" '{value:$value,checked_at:$checked_at}')" || true
    record_user_event 'mode.set' "$label" success
    ok_json "$ACTION" "$(jq -cn --arg value "$mode" --arg outcome "$outcome" '{value:$value,outcome:$outcome}')"
    ;;
  vpn.connect.last|vpn.connect.fastest|vpn.disconnect)
    acquire_manual_vpn_lock
    case "$ACTION" in
      vpn.disconnect) vpn_intent_write disabled || error_json "$ACTION" STORAGE_ERROR 'Could not save VPN intent' 'The panel storage is unavailable.' null 0 false ;;
      *) vpn_intent_write suspended || error_json "$ACTION" STORAGE_ERROR 'Could not save VPN intent' 'The panel storage is unavailable.' null 0 false ;;
    esac
    case "$ACTION" in
      vpn.connect.last) run_cli connect ;;
      vpn.connect.fastest) run_cli connect --fastest ;;
      vpn.disconnect) run_cli disconnect ;;
    esac
    if [ "$RUN_RC" -ne 0 ] || [ "$RUN_NOT_LOGGED_IN" = true ]; then
      release_lock
      run_error "$ACTION"
    fi
    new_data_file
    case "$ACTION" in
      vpn.disconnect) status_data ;;
      *) connect_data || error_json "$ACTION" CLI_OUTPUT_UNRECOGNIZED 'VPN connect format is not recognized' "$(cat "$RUN_OUT" | strip_ansi)" "$RUN_RC" "$RUN_DURATION_MS" "$RUN_TRUNCATED"
         vpn_intent_write active || error_json "$ACTION" STORAGE_ERROR 'Could not save VPN intent' 'The panel storage is unavailable.' null 0 false ;;
    esac
    case "$ACTION" in vpn.connect.last|vpn.connect.fastest)
      vpn_status_recovery_reset || error_json "$ACTION" STORAGE_ERROR 'Could not reset VPN recovery' 'The panel storage is unavailable.' null 0 false
      save_current_location;; esac
    release_lock
    case "$ACTION" in
      vpn.disconnect) record_user_event 'vpn.disconnect' 'VPN отключён' success ;;
      *) location="$(jq -r '.location // "VPN"' "$DATA_FILE")"; record_user_event 'vpn.connect' 'Подключено' success "$location" ;;
    esac
    ok_json "$ACTION" "$(cat "$DATA_FILE")"
    ;;
  vpn.connect.location)
    key="$(location_key_from_request)"
    [ -n "$key" ] && [ "${#key}" -le 512 ] || error_json "$ACTION" INVALID_LOCATION 'Location is required' 'Pass a location_key returned by locations.list.' null 0 false
    locations_refreshed=false
    location_data="$(locations_cache_data 2>/dev/null || true)"
    selected='[]'
    [ -n "$location_data" ] && selected="$(printf '%s' "$location_data" | jq -c --arg key "$key" '[.locations[] | select(.location_key == $key)]')"
    selected_count="$(printf '%s' "$selected" | jq 'length')"
    if [ "$selected_count" -ne 1 ]; then
      new_data_file
      locations_data
      location_data="$(cat "$DATA_FILE")"
      locations_refreshed=true
      selected="$(printf '%s' "$location_data" | jq -c --arg key "$key" '[.locations[] | select(.location_key == $key)]')"
      selected_count="$(printf '%s' "$selected" | jq 'length')"
    fi
    location_list="$(printf '%s' "$location_data" | jq '.locations')"
    [ "$selected_count" -eq 1 ] || error_json "$ACTION" LOCATION_NOT_FOUND 'Location is unavailable' 'Reload the locations list and choose a location again.' null 0 false
    target="$(printf '%s' "$selected" | jq -r '.[0].connect_target')"
    same_target_count="$(printf '%s' "$location_list" | jq --arg target "$target" '[.[] | select(.connect_target == $target)] | length')"
    [ "$same_target_count" -eq 1 ] || error_json "$ACTION" LOCATION_AMBIGUOUS 'Location cannot be selected safely' 'The CLI target is not unique. Choose another location.' null 0 false
    acquire_manual_vpn_lock
    vpn_intent_write suspended || error_json "$ACTION" STORAGE_ERROR 'Could not save VPN intent' 'The panel storage is unavailable.' null 0 false
    run_cli connect --location "$target"
    if [ "$RUN_RC" -ne 0 ] || [ "$RUN_NOT_LOGGED_IN" = true ]; then
      release_lock
      run_error "$ACTION"
    fi
    new_data_file
    if ! connect_data; then
      new_data_file
      locations_data
      location_data="$(cat "$DATA_FILE")"
      locations_refreshed=true
      jq -cn --arg location "$target" '{connected:true,location:$location,last_location:$location,transport_mode:null,interface:null,warnings:[]}' > "$DATA_FILE"
      cache_status_current
    fi
    save_current_location
    vpn_intent_write active || error_json "$ACTION" STORAGE_ERROR 'Could not save VPN intent' 'The panel storage is unavailable.' null 0 false
    vpn_status_recovery_reset || error_json "$ACTION" STORAGE_ERROR 'Could not reset VPN recovery' 'The panel storage is unavailable.' null 0 false
    location="$(jq -r '.location // "VPN"' "$DATA_FILE")"
    release_lock
    record_user_event 'vpn.connect' 'Подключено' success "$location"
    if [ "$locations_refreshed" = true ]; then
      ok_json "$ACTION" "$(jq -cn --argjson status "$(cat "$DATA_FILE")" --argjson locations "$location_data" '{status:$status,locations:$locations.locations,locations_refreshed:true}')"
    fi
    ok_json "$ACTION" "$(jq -cn --argjson status "$(cat "$DATA_FILE")" '{status:$status,locations_refreshed:false}')"
    ;;
  favorites.list)
    ok_json "$ACTION" "$(jq -cn --argjson favorites "$(favorites_data)" '{favorites:$favorites}')"
    ;;
  favorites.add|favorites.remove)
    key="$(location_key_from_request)"
    [ -n "$key" ] && [ "${#key}" -le 512 ] || error_json "$ACTION" INVALID_LOCATION 'Location is required' 'Pass a location_key returned by locations.list.' null 0 false
    acquire_user_lock
    current="$(favorites_data)"
    case "$ACTION" in
      favorites.add) updated="$(printf '%s' "$current" | jq -c --arg key "$key" 'if index($key) then . else . + [$key] end')" ;;
      favorites.remove) updated="$(printf '%s' "$current" | jq -c --arg key "$key" 'map(select(. != $key))')" ;;
    esac
    save_favorites "$updated" || { release_lock; error_json "$ACTION" STORAGE_ERROR 'Could not save favorites' 'The panel storage is unavailable.' null 0 false; }
    release_lock
    favorite_city="${key##*|}"
    case "$ACTION" in favorites.add) record_user_event 'favorites.add' 'Добавлено в избранное' success "$favorite_city" ;; favorites.remove) record_user_event 'favorites.remove' 'Удалено из избранного' info "$favorite_city" ;; esac
    ok_json "$ACTION" "$(jq -cn --argjson favorites "$updated" '{favorites:$favorites}')"
    ;;
  *)
    error_json "$ACTION" INVALID_ACTION 'Unsupported action' 'The requested action is not part of Panel v4.' null 0 false
    ;;
esac
