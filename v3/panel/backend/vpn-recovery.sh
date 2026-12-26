#!/opt/bin/sh
# Cron-driven VPN recovery. Retry progress is deliberately process-local.
PATH=/opt/bin:/opt/sbin:/opt/usr/bin:/opt/usr/sbin:/bin:/sbin:/usr/bin:/usr/sbin
[ -n "${PANEL_V2_EXTRA_PATH:-}" ] && PATH="$PANEL_V2_EXTRA_PATH:$PATH"
export PATH
HOME=/opt/home/admin
export HOME XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share" XDG_CACHE_HOME="$HOME/.cache"
CLI="${ADGUARD_VPN_CLI:-$(command -v adguardvpn-cli 2>/dev/null)}"
STATE_DIR="${PANEL_V2_STATE_DIR:-/opt/var/adguard-vpn-panel-v2}"
COMMON="${PANEL_V2_RECOVERY_COMMON:-/opt/share/www/cgi-bin/vpn-recovery-common.sh}"
CLI_OUTPUT_HELPER="${PANEL_V2_CLI_OUTPUT_HELPER:-/opt/share/www/cgi-bin/cli-output.sh}"
[ -r "$COMMON" ] && [ -r "$CLI_OUTPUT_HELPER" ] || exit 1
. "$COMMON"
. "$CLI_OUTPUT_HELPER"
UPDATE_LOCK_DIR="$STATE_DIR/cli-update.lock"
LOCK_HELD=false
OWN_RECOVERY=false
STATUS_TEXT=''
STATUS_KIND=unknown
CONNECT_OUT=''
CONNECT_ERR=''

now_ms() { printf '%s000' "$(date +%s)"; }
cleanup() {
  [ -z "$CONNECT_OUT" ] || rm -f "$CONNECT_OUT"
  [ -z "$CONNECT_ERR" ] || rm -f "$CONNECT_ERR"
  [ "$LOCK_HELD" != true ] || rmdir "$VPN_OPERATION_LOCK_DIR" 2>/dev/null || true
  if [ "$OWN_RECOVERY" = true ]; then
    rm -f "$VPN_RECOVERY_DIR/pid" "$VPN_RECOVERY_DIR/created" "$VPN_RECOVERY_DIR/cancel"
    rmdir "$VPN_RECOVERY_DIR" 2>/dev/null || true
  fi
}
trap cleanup EXIT
trap 'exit 0' HUP INT TERM

activity_file() { printf '%s/activity-%s.jsonl' "$STATE_DIR" "$(date +%F)"; }
prune_activity() {
  count=0
  for file in $(ls -1 "$STATE_DIR"/activity-????-??-??.jsonl 2>/dev/null | sort -r); do
    count=$((count + 1))
    [ "$count" -le 3 ] || rm -f "$file"
  done
}
record_event() {
  event="$1" label="$2" result="$3" attempt="${4:-0}"
  mkdir -p "$STATE_DIR" || return 0
  entry="$(jq -cn --arg kind event --arg origin system --arg event "$event" --arg label "$label" --arg result "$result" --argjson attempt "$attempt" --argjson timestamp_ms "$(now_ms)" '{kind:$kind,origin:$origin,event:$event,label:$label,result:$result,attempt:$attempt,timestamp_ms:$timestamp_ms}')" || return 0
  printf '%s\n' "$entry" >> "$(activity_file)" || return 0
  chmod 600 "$(activity_file)" 2>/dev/null || true
  prune_activity
}
record_connect_cli() {
  entry="$(jq -cn --arg kind cli --arg origin system --arg action vpn.recovery --arg command "$CLI connect" --rawfile stdout "$CONNECT_OUT" --rawfile stderr "$CONNECT_ERR" --argjson exit_code "$CONNECT_RC" --argjson timestamp_ms "$(now_ms)" '{kind:$kind,origin:$origin,action:$action,command:$command,stdout:$stdout,stderr:$stderr,exit_code:$exit_code,duration_ms:0,truncated:false,timestamp_ms:$timestamp_ms}')" || return 0
  printf '%s\n' "$entry" >> "$(activity_file)" || return 0
  chmod 600 "$(activity_file)" 2>/dev/null || true
}
recovery_live() {
  [ -f "$VPN_RECOVERY_DIR/pid" ] || return 1
  owner="$(cat "$VPN_RECOVERY_DIR/pid" 2>/dev/null)"
  case "$owner" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$owner" 2>/dev/null || return 1
  [ -r "/proc/$owner/cmdline" ] || return 0
  command_line="$(tr '\000' ' ' < "/proc/$owner/cmdline" 2>/dev/null)"
  case "$command_line" in *vpn-recovery.sh*) return 0 ;; *) return 1 ;; esac
}
claim_recovery() {
  if ! mkdir "$VPN_RECOVERY_DIR" 2>/dev/null; then
    recovery_live && return 1
    created="$(cat "$VPN_RECOVERY_DIR/created" 2>/dev/null)"
    case "$created" in ''|*[!0-9]*) return 1 ;; esac
    [ $(( $(date +%s) - created )) -ge 45 ] || return 1
    rm -f "$VPN_RECOVERY_DIR/pid" "$VPN_RECOVERY_DIR/created" "$VPN_RECOVERY_DIR/cancel"
    rmdir "$VPN_RECOVERY_DIR" 2>/dev/null || return 1
    mkdir "$VPN_RECOVERY_DIR" 2>/dev/null || return 1
  fi
  OWN_RECOVERY=true
  printf '%s\n' "$(date +%s)" > "$VPN_RECOVERY_DIR/created"
  printf '%s\n' "$$" > "$VPN_RECOVERY_DIR/pid"
}
cancelled() { [ -f "$VPN_RECOVERY_DIR/cancel" ] || [ "$(vpn_intent_read)" != active ]; }
acquire_operation_lock() {
  while :; do
    cancelled && return 1
    if [ ! -d "$UPDATE_LOCK_DIR" ] && mkdir "$VPN_OPERATION_LOCK_DIR" 2>/dev/null; then
      LOCK_HELD=true
      if [ -d "$UPDATE_LOCK_DIR" ]; then release_operation_lock; else return 0; fi
    fi
    sleep 1
  done
}
release_operation_lock() {
  [ "$LOCK_HELD" != true ] || rmdir "$VPN_OPERATION_LOCK_DIR" 2>/dev/null || true
  LOCK_HELD=false
}
check_status() {
  STATUS_KIND=unknown
  STATUS_TEXT="$(timeout --signal=TERM --kill-after=2s 35 "$CLI" status 2>&1)"
  status_rc=$?
  printf '%s\n' "$STATUS_TEXT" | grep -qiE 'not logged in|please log in' && return 0
  if [ "$status_rc" -eq 10 ] && printf '%s\n' "$STATUS_TEXT" | grep -Fxq 'VPN active, but status unavailable'; then
    STATUS_KIND=status_unavailable
    return 0
  fi
  [ "$status_rc" -eq 0 ] || return 0
  status_cleaned="$(printf '%s\n' "$STATUS_TEXT" | cli_payload)"
  if printf '%s\n' "$status_cleaned" | grep -q '^Connected to '; then STATUS_KIND=connected
  elif printf '%s\n' "$status_cleaned" | grep -qE '^VPN is disconnected|^Reconnecting to '; then STATUS_KIND=disconnected
  fi
}
sleep_cancelable() {
  remaining="$1"
  elapsed=0
  while [ "$remaining" -gt 0 ]; do
    cancelled && return 1
    sleep 1
    remaining=$((remaining - 1))
    elapsed=$((elapsed + 1))
    if [ "$elapsed" -ge 60 ] && [ "$remaining" -gt 0 ]; then
      elapsed=0
      acquire_operation_lock || return 1
      check_status
      if cancelled; then release_operation_lock; return 1; fi
      if [ "$STATUS_KIND" = connected ]; then
        record_event vpn.recovery.restored 'VPN восстановлен во время ожидания' success
        release_operation_lock
        return 1
      fi
      if [ "$STATUS_KIND" = status_unavailable ]; then release_operation_lock; return 1; fi
      release_operation_lock
    fi
  done
  ! cancelled
}
try_connect() {
  attempt="$1"
  acquire_operation_lock || return 2
  cancelled && { release_operation_lock; return 2; }
  if [ "$attempt" -gt 1 ]; then
    while :; do
      check_status
      if cancelled; then release_operation_lock; return 2; fi
      case "$STATUS_KIND" in
        connected)
          record_event vpn.recovery.restored 'VPN восстановлен до следующей попытки' success "$attempt"
          release_operation_lock
          return 0
          ;;
        disconnected) break ;;
        status_unavailable) release_operation_lock; return 2 ;;
      esac
      release_operation_lock
      sleep_cancelable 60 || return 2
      acquire_operation_lock || return 2
    done
  fi
  record_event vpn.recovery.attempt "Попытка автоматического подключения $attempt из 3" info "$attempt"
  CONNECT_OUT="$(mktemp /tmp/adguard-vpn-recovery.out.XXXXXX)" || { release_operation_lock; return 1; }
  CONNECT_ERR="$(mktemp /tmp/adguard-vpn-recovery.err.XXXXXX)" || { release_operation_lock; return 1; }
  timeout --signal=TERM --kill-after=2s 35 "$CLI" connect > "$CONNECT_OUT" 2> "$CONNECT_ERR"
  CONNECT_RC=$?
  record_connect_cli
  if [ "$CONNECT_RC" -eq 0 ]; then check_status; else STATUS_KIND=unknown; fi
  rm -f "$CONNECT_OUT" "$CONNECT_ERR"
  CONNECT_OUT='' CONNECT_ERR=''
  if cancelled; then release_operation_lock; return 2; fi
  if [ "$STATUS_KIND" = connected ]; then
    record_event vpn.recovery.attempt "Автоматическое подключение $attempt из 3 успешно" success "$attempt"
    record_event vpn.recovery.restored 'VPN восстановлен автоматически' success "$attempt"
    release_operation_lock
    return 0
  fi
  record_event vpn.recovery.attempt "Автоматическое подключение $attempt из 3 не удалось" error "$attempt"
  if [ "$attempt" -eq 3 ]; then
    storage_error_recorded=false
    until vpn_intent_write suspended; do
      if [ "$storage_error_recorded" = false ]; then
        record_event vpn.recovery.storage_error 'Не удалось сохранить приостановку восстановления' error 3
        storage_error_recorded=true
      fi
      cancelled && { release_operation_lock; return 2; }
      sleep 1
    done
    record_event vpn.recovery.suspended 'Восстановление прекращено после трёх неудач' error 3
  fi
  release_operation_lock
  return 1
}

status_recovery_read() {
  if [ ! -e "$VPN_STATUS_RECOVERY_FILE" ]; then
    STATUS_RECOVERY_JSON='{"schema_version":1,"attempt_count":0,"next_attempt_at":null,"last_attempt":null,"stopped":false}'
    return 0
  fi
  STATUS_RECOVERY_JSON="$(jq -ce 'select(type == "object" and .schema_version == 1 and (.attempt_count == 0 or .attempt_count == 1 or .attempt_count == 2) and (.stopped | type == "boolean") and (.next_attempt_at == null or (.next_attempt_at | type == "number")) and (.last_attempt == null or ((.last_attempt | type == "object") and (.last_attempt.at | type == "number") and (.last_attempt.result | type == "string"))))' "$VPN_STATUS_RECOVERY_FILE" 2>/dev/null)" || return 1
}
status_recovery_save() {
  status_recovery_tmp="$(mktemp "$STATE_DIR/.vpn-status-recovery.XXXXXX")" || return 1
  if ! { printf '%s\n' "$STATUS_RECOVERY_JSON" > "$status_recovery_tmp" && chmod 600 "$status_recovery_tmp" && mv -f "$status_recovery_tmp" "$VPN_STATUS_RECOVERY_FILE"; }; then
    rm -f "$status_recovery_tmp"
    return 1
  fi
}
status_recovery_reconcile() {
  [ "$(printf '%s' "$STATUS_RECOVERY_JSON" | jq -r '.last_attempt.result // empty')" = pending ] || return 0
  STATUS_RECOVERY_JSON="$(printf '%s' "$STATUS_RECOVERY_JSON" | jq -c '.last_attempt.result="interrupted" | if .attempt_count == 1 then .next_attempt_at=(.last_attempt.at + 720) else .stopped=true | .next_attempt_at=null end')" || return 1
  status_recovery_save
}
status_recovery_begin() {
  status_recovery_now="$(date +%s)"
  STATUS_RECOVERY_JSON="$(printf '%s' "$STATUS_RECOVERY_JSON" | jq -c --argjson attempt "$1" --argjson at "$status_recovery_now" '.attempt_count=$attempt | .next_attempt_at=null | .last_attempt={at:$at,result:"pending"}')" || return 1
  status_recovery_save
}
status_recovery_finish() {
  status_recovery_now="$(date +%s)"
  if [ "$STATUS_KIND" = connected ]; then
    vpn_status_recovery_reset || return 1
    record_event vpn.status_recovery.confirmed 'CLI подтвердил подключение после автоматической попытки' success "$1"
    return 0
  fi
  if [ "$CONNECT_RC" -eq 0 ]; then status_recovery_result=unconfirmed; else status_recovery_result=command_failed; fi
  STATUS_RECOVERY_JSON="$(printf '%s' "$STATUS_RECOVERY_JSON" | jq -c --arg result "$status_recovery_result" --arg cli_status "$STATUS_KIND" --argjson now "$status_recovery_now" '.last_attempt.result=$result | .last_attempt.cli_status=$cli_status | if .attempt_count == 1 then .next_attempt_at=($now + 600) else .stopped=true | .next_attempt_at=null end')" || return 1
  status_recovery_save || return 1
  if [ "$1" -eq 1 ]; then
    record_event vpn.status_recovery.unconfirmed 'Статус не подтвердился; повтор не раньше чем через 10 минут' warning 1
  else
    record_event vpn.status_recovery.stopped 'Две попытки не подтвердили статус; ожидание ручного подключения' error 2
  fi
}
status_recovery_connect_locked() {
  status_recovery_attempt="$1"
  cancelled && return 1
  [ ! -d "$UPDATE_LOCK_DIR" ] || return 1
  CONNECT_OUT="$(mktemp /tmp/adguard-vpn-recovery.out.XXXXXX)" || return 1
  CONNECT_ERR="$(mktemp /tmp/adguard-vpn-recovery.err.XXXXXX)" || return 1
  status_recovery_begin "$status_recovery_attempt" || { record_event vpn.status_recovery.storage_error 'Не удалось сохранить попытку подключения' error; return 1; }
  cancelled && return 1
  record_event vpn.status_recovery.attempt "Попытка восстановления при недоступном статусе $status_recovery_attempt из 2" warning "$status_recovery_attempt"
  cancelled && return 1
  timeout --signal=TERM --kill-after=2s 35 "$CLI" connect > "$CONNECT_OUT" 2> "$CONNECT_ERR"
  CONNECT_RC=$?
  record_connect_cli
  rm -f "$CONNECT_OUT" "$CONNECT_ERR"
  CONNECT_OUT='' CONNECT_ERR=''
  cancelled && return 1
  check_status
  cancelled && return 1
  status_recovery_finish "$status_recovery_attempt" || record_event vpn.status_recovery.storage_error 'Не удалось сохранить результат попытки' error
}

[ "${1:-}" = scheduled ] || exit 64
[ -x "$CLI" ] && command -v jq >/dev/null 2>&1 && command -v timeout >/dev/null 2>&1 || exit 1
if [ "$(vpn_intent_read)" != active ]; then
  if [ ! -d "$UPDATE_LOCK_DIR" ] && mkdir "$VPN_OPERATION_LOCK_DIR" 2>/dev/null; then
    LOCK_HELD=true
    check_status
    release_operation_lock
  fi
  exit 0
fi
claim_recovery || exit 0
acquire_operation_lock || exit 0
check_status
if cancelled; then release_operation_lock; exit 0; fi
if [ "$STATUS_KIND" = connected ]; then
  if status_recovery_read && [ "$(printf '%s' "$STATUS_RECOVERY_JSON" | jq -r '.attempt_count')" -eq 1 ]; then
    vpn_status_recovery_reset || record_event vpn.status_recovery.storage_error 'Не удалось сбросить состояние восстановления' error
  fi
fi
if [ "$STATUS_KIND" = status_unavailable ]; then
  status_recovery_read && status_recovery_reconcile || { record_event vpn.status_recovery.storage_error 'Недоступно состояние восстановления; подключение пропущено' error; release_operation_lock; exit 0; }
  [ "$(printf '%s' "$STATUS_RECOVERY_JSON" | jq -r '.stopped')" = false ] || { release_operation_lock; exit 0; }
  status_recovery_count="$(printf '%s' "$STATUS_RECOVERY_JSON" | jq -r '.attempt_count')"
  if [ "$status_recovery_count" -eq 0 ]; then
    release_operation_lock
    sleep_cancelable 10 || exit 0
    acquire_operation_lock || exit 0
    check_status
    if cancelled || [ "$STATUS_KIND" != status_unavailable ]; then release_operation_lock; exit 0; fi
    status_recovery_read || { release_operation_lock; exit 0; }
    [ "$(printf '%s' "$STATUS_RECOVERY_JSON" | jq -r '.attempt_count')" -eq 0 ] || { release_operation_lock; exit 0; }
    status_recovery_connect_locked 1
  elif [ "$status_recovery_count" -eq 1 ]; then
    status_recovery_next="$(printf '%s' "$STATUS_RECOVERY_JSON" | jq -r '.next_attempt_at // 0')"
    if [ "$status_recovery_next" -gt 0 ] && [ "$(date +%s)" -ge "$status_recovery_next" ]; then status_recovery_connect_locked 2; fi
  fi
  release_operation_lock
  exit 0
fi
if [ "$STATUS_KIND" != disconnected ]; then release_operation_lock; exit 0; fi
record_event vpn.recovery.disconnected 'Обнаружен разрыв VPN' warning
release_operation_lock
try_connect 1 && exit 0
[ "$?" -ne 2 ] || exit 0
sleep_cancelable 15 || exit 0
try_connect 2 && exit 0
[ "$?" -ne 2 ] || exit 0
sleep_cancelable 600 || exit 0
try_connect 3
exit 0
