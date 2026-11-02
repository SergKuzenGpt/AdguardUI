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
  [ "$status_rc" -eq 0 ] || return 0
  printf '%s\n' "$STATUS_TEXT" | grep -qiE 'not logged in|please log in' && return 0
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
if cancelled || [ "$STATUS_KIND" != disconnected ]; then release_operation_lock; exit 0; fi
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
