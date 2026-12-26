#!/opt/bin/sh
# Background CLI update. The CGI creates the lock before starting this worker.
PATH="${PATH:-/opt/bin:/opt/sbin:/bin:/sbin:/usr/bin:/usr/sbin}"
export PATH
# The CGI passes the same CLI environment used by status/connect commands.
CLI="${PANEL_RUNTIME_CLI:-${ADGUARD_VPN_CLI:-$(command -v adguardvpn-cli 2>/dev/null)}}"
STATE_DIR="${PANEL_STATE_DIR:-/opt/var/adguard-vpn-panel}"
OUTPUT_HELPER="${PANEL_CLI_OUTPUT_HELPER:-/opt/share/www/cgi-bin/cli-output.sh}"
LOCK_DIR="$STATE_DIR/cli-update.lock"
STATUS_FILE="$STATE_DIR/cli-update-status.json"
NOTICE_FILE="$STATE_DIR/cli-update-notice.json"
BACKUP_DIR=/tmp/adguard-vpn-panel-cli-rollback
EXCLUSIONS_LOCK="$STATE_DIR/exclusions/lock"
CGI_LOCK=/tmp/adguard-vpn-panel.lock
WORK_DIR=''
JOB_ID="${2:-}"
RAW_DIR=''
PHASE=starting
TASK_STARTED="$(date +%s)"
PHASE_STARTED="$TASK_STARTED"
OLD_VERSION=''
NEW_VERSION=''
BACKUP=''
RESTORED=false
RESTORE_ATTEMPTED=false
UPDATE_STARTED=false
CLI_LOG_FAILED=false
RESULT=running
MESSAGE='Обновление готовится'
TARGET_VERSION=''
OLD_LOCATION=''
LOG_FILE="$STATE_DIR/cli-$(date +%F).jsonl"

log_event() {
  event="$1"; detail="${2:-}"
  now="$(date +%s)"
  entry="$(jq -cn --arg kind update --arg event "$event" --arg job_id "$JOB_ID" --arg phase "$PHASE" --arg detail "$detail" --arg backup "$BACKUP" --arg user "${USER:-}" --arg home "${HOME:-}" --arg xdg_config "${XDG_CONFIG_HOME:-}" --arg xdg_data "${XDG_DATA_HOME:-}" --arg xdg_cache "${XDG_CACHE_HOME:-}" --arg cwd "$PWD" --arg cli "$CLI" --argjson duration_ms "$(( (now - TASK_STARTED) * 1000 ))" --argjson phase_duration_ms "$(( (now - PHASE_STARTED) * 1000 ))" --argjson timestamp_ms "${now}000" '{kind:$kind,event:$event,job_id:$job_id,phase:$phase,detail:$detail,backup:$backup,user:$user,home:$home,xdg_config:$xdg_config,xdg_data:$xdg_data,xdg_cache:$xdg_cache,cwd:$cwd,cli:$cli,duration_ms:$duration_ms,phase_duration_ms:$phase_duration_ms,timestamp_ms:$timestamp_ms}')" || return 1
  printf '%s\n' "$entry" >> "$LOG_FILE" || return 1
  chmod 600 "$LOG_FILE" || return 1
}

site_event() {
  label="$1"; outcome="${2:-info}"
  entry="$(jq -cn --arg kind event --arg event cli.update --arg job_id "$JOB_ID" --arg phase "$PHASE" --arg label "$label" --arg result "$outcome" --arg log_file "$LOG_FILE" --argjson timestamp_ms "$(date +%s)000" '{kind:$kind,event:$event,job_id:$job_id,phase:$phase,label:$label,result:$result,log_file:$log_file,timestamp_ms:$timestamp_ms}')" || return 1
  printf '%s\n' "$entry" >> "$STATE_DIR/activity-$(date +%F).jsonl" || return 1
  chmod 600 "$STATE_DIR/activity-$(date +%F).jsonl" || return 1
}

write_status() {
  temp="$(mktemp "$STATE_DIR/.cli-update-status.XXXXXX")" || return 1
  jq -cn --arg id "$JOB_ID" --arg phase "$PHASE" --arg result "$RESULT" --arg message "$MESSAGE" --arg old "$OLD_VERSION" --arg new "$NEW_VERSION" --arg target "$TARGET_VERSION" --arg backup "$BACKUP" --arg log "$LOG_FILE" --argjson restored "$RESTORED" --argjson observed_at "$(date +%s)000" '{job_id:$id,phase:$phase,result:$result,message:$message,old_version:(if $old=="" then null else $old end),new_version:(if $new=="" then null else $new end),target_version:(if $target=="" then null else $target end),backup:(if $backup=="" or $result=="success" or $phase=="backup" then null else $backup end),log_file:$log,connection_restored:$restored,observed_at:$observed_at}' > "$temp" && mv -f "$temp" "$STATUS_FILE"
  result=$?
  [ "$result" -eq 0 ] || rm -f "$temp"
  return "$result"
}

cleanup() {
  if [ "$BACKUP" = "$BACKUP_DIR" ] && { [ "$UPDATE_STARTED" = false ] || [ "$RESULT" = success ]; }; then
    rm -f "$BACKUP/adguardvpn-cli" "$BACKUP/general.txt" "$BACKUP/selective.txt"
    rmdir "$BACKUP" 2>/dev/null || true
  fi
  [ -n "$WORK_DIR" ] && rm -rf "$WORK_DIR"
  if [ -n "$JOB_ID" ] && [ "$(cat "$LOCK_DIR/job_id" 2>/dev/null)" = "$JOB_ID" ]; then
    rm -f "$LOCK_DIR/job_id" "$LOCK_DIR/pid" "$LOCK_DIR/created" 2>/dev/null || true
    rmdir "$LOCK_DIR" 2>/dev/null || true
  fi
}
trap cleanup EXIT
trap 'PHASE=interrupted; RESULT=error; MESSAGE="Обновление прервано"; log_event interrupted "$MESSAGE" || true; write_status || true; exit 1' HUP INT TERM

recover_connection() {
  [ -n "${OLD_LOCATION:-}" ] && [ "$UPDATE_STARTED" = true ] && [ "$RESTORE_ATTEMPTED" = false ] || return 0
  RESTORE_ATTEMPTED=true
  run_cli recovery-status status || return 0
  current="$(status_connected_location recovery-status)"
  [ -z "$current" ] || { log_event recovery-skipped "VPN уже подключён к $current" || true; return 0; }
  cli_payload < "$RAW_DIR/recovery-status.stdout" | grep -q '^VPN is disconnected' || return 0
  run_cli recovery-connect connect --location "$OLD_LOCATION" || return 0
  run_cli recovery-check status || return 0
  current="$(status_connected_location recovery-check)"
  if [ "$current" = "$OLD_LOCATION" ]; then RESTORED=true; log_event restored "VPN восстановлен: $current" || true; fi
}

fail() {
  failure="$1"
  log_event error "$failure" || true
  recover_connection
  RESULT=error; MESSAGE="$failure"; write_status || true
  log_event finished "$failure; восстановление VPN: $RESTORED" || true
  site_event "Ошибка обновления CLI ($PHASE): $failure" error || true
  exit 1
}

run_cli() {
  name="$1"; shift
  CLI_LOG_FAILED=false
  started="$(date +%s)"
  stdout_file="$RAW_DIR/$name.stdout"
  stderr_file="$RAW_DIR/$name.stderr"
  : > "$stdout_file" && : > "$stderr_file" || { CLI_LOG_FAILED=true; return 125; }
  # Pipe each argument as data. jq treats a trailing CLI --version as its own
  # option even after --args, so the former form returned "jq-1.8.1" here.
  argv="$(printf '%s\n' "$CLI" "$@" | jq -Rnc '[inputs]')" || { CLI_LOG_FAILED=true; return 125; }
  log_event command-start "$name: $argv" || { CLI_LOG_FAILED=true; return 125; }
  timeout --signal=TERM --kill-after=5s 600 "$CLI" "$@" > "$stdout_file" 2> "$stderr_file"
  rc=$?
  cli_notice_record "$NOTICE_FILE" "$stdout_file" "$stderr_file" || true
  command="$CLI"
  for argument in "$@"; do command="$command $argument"; done
  entry="$(jq -cn --arg kind cli --arg origin user --arg action cli.update --arg job_id "$JOB_ID" --arg phase "$PHASE" --arg command "$command" --argjson argv "$argv" --arg stdout_file "$stdout_file" --arg stderr_file "$stderr_file" --rawfile stdout "$stdout_file" --rawfile stderr "$stderr_file" --argjson exit_code "$rc" --argjson duration_ms "$(( ($(date +%s) - started) * 1000 ))" --argjson timestamp_ms "$(date +%s)000" '{kind:$kind,origin:$origin,action:$action,job_id:$job_id,phase:$phase,command:$command,argv:$argv,stdout:(if ($argv|index("site-exclusions")) then "" else $stdout[0:1024] end),stderr:$stderr[0:1024],exit_code:$exit_code,duration_ms:$duration_ms,truncated:(($stdout|length)>1024 or ($stderr|length)>1024 or ($argv|index("site-exclusions"))!=null),timestamp_ms:$timestamp_ms}' 2>/dev/null)" || { CLI_LOG_FAILED=true; return 125; }
  printf '%s\n' "$entry" >> "$LOG_FILE" && chmod 600 "$LOG_FILE" || { CLI_LOG_FAILED=true; return 125; }
  panel_prune_logs "$STATE_DIR"
  return "$rc"
}

read_list() {
  mode="$1"; phase="$2"; output="$3"
  run_cli "$phase-$mode" site-exclusions show --for-mode "$mode" || return 1
  case "$mode" in general) expected='Exclusions for GENERAL mode:' ;; selective) expected='Exclusions for SELECTIVE mode:' ;; esac
  cli_payload < "$RAW_DIR/$phase-$mode.stdout" > "$WORK_DIR/$phase-$mode.payload" || return 1
  awk -v expected="$expected" '
    BEGIN { headers=0; bad=0 }
    {
      line=$0
      sub(/\r$/, "", line)
      sub(/^[[:space:]]+/, "", line)
      sub(/[[:space:]]+$/, "", line)
      if (line == "") next
      if (line == expected) { headers++; next }
      if (headers != 1) { bad=1; next }
      sub(/^[-*][[:space:]]+/, "", line)
      if (line ~ /^(\*\.)?[A-Za-z0-9][A-Za-z0-9._:-]*(\/[0-9][0-9]*)?$/) print line
      else bad=1
    }
    END { if (headers != 1 || bad) exit 42 }
  ' "$WORK_DIR/$phase-$mode.payload" > "$WORK_DIR/$phase-$mode.parsed" || return 1
  sort "$WORK_DIR/$phase-$mode.parsed" > "$output"
}

version_from_cli() {
  run_cli "$1" --version || return 1
  sed -n 's/^AdGuard VPN CLI v\([0-9][0-9.]*\)[[:space:]]*$/\1/p' "$RAW_DIR/$1.stdout" | sed -n '1p'
}

status_connected_location() {
  cli_payload < "$RAW_DIR/$1.stdout" | sed -n 's/^Connected to \(.*\) in .* mode, running on .*$/\1/p' | sed -n '1p'
}

case "${1:-}" in
  status) [ -s "$STATUS_FILE" ] && cat "$STATUS_FILE" || printf '%s\n' '{"result":"idle"}' ; exit 0 ;;
  run) ;;
  *) exit 64 ;;
esac

umask 077
[ -n "$JOB_ID" ] || exit 64
USER="$(id -un 2>/dev/null)" || USER=''
[ -n "$USER" ] || fail 'Не удалось определить пользователя процесса'
export USER
[ "$(cat "$LOCK_DIR/job_id" 2>/dev/null)" = "$JOB_ID" ] || { log_event error 'Не найдена блокировка задачи обновления' || true; exit 2; }
printf '%s\n' "$$" > "$LOCK_DIR/pid" || fail 'Не удалось сохранить PID фоновой задачи'
[ -n "${HOME:-}" ] && [ -n "${XDG_CONFIG_HOME:-}" ] && [ -n "${XDG_DATA_HOME:-}" ] && [ -n "${XDG_CACHE_HOME:-}" ] || fail 'Окружение профиля CLI не передано из панели'

log_event started 'Фоновая задача запущена' || fail 'Не удалось записать начало задачи в файловый журнал'
site_event 'Обновление CLI начато' info || true
[ -r "$OUTPUT_HELPER" ] || fail 'Недоступен обработчик вывода CLI'
. "$OUTPUT_HELPER"
WORK_DIR="$(mktemp -d /tmp/adguard-vpn-cli-update.XXXXXX)" || fail 'Не удалось создать временный каталог'
RAW_DIR="$WORK_DIR"
write_status || fail 'Не удалось сохранить состояние задачи'
[ ! -d "$EXCLUSIONS_LOCK" ] && [ ! -d "$CGI_LOCK" ] || fail 'Другая операция CLI уже выполняется'

PHASE=backup; PHASE_STARTED="$(date +%s)"; MESSAGE='Проверяем версию CLI, списки и свободное место'; write_status || fail 'Не удалось сохранить состояние задачи'
log_event phase "$MESSAGE" || fail 'Не удалось записать этап резервного копирования'
TARGET_VERSION="$(jq -r '.version // empty' "$NOTICE_FILE" 2>/dev/null)"
[ -n "$TARGET_VERSION" ] || fail 'Не удалось прочитать целевую версию обновления'
OLD_VERSION="$(version_from_cli old-version)" || fail 'Не удалось прочитать текущую версию CLI'
cli_version_reached "$OLD_VERSION" "$OLD_VERSION" && cli_version_reached "$TARGET_VERSION" "$TARGET_VERSION" || fail 'Неизвестный формат версии CLI'
if cli_version_reached "$OLD_VERSION" "$TARGET_VERSION"; then
  rm -f "$NOTICE_FILE"
  RESULT=success; PHASE=complete; NEW_VERSION="$OLD_VERSION"; MESSAGE='Актуальная версия CLI уже установлена'
  write_status || exit 1
  exit 0
fi
run_cli before-status status || fail 'Не удалось прочитать состояние VPN до обновления'
OLD_LOCATION="$(status_connected_location before-status)"
[ -n "$OLD_LOCATION" ] || cli_payload < "$RAW_DIR/before-status.stdout" | grep -q '^VPN is disconnected' || fail 'Неизвестный формат состояния VPN до обновления'
for mode in general selective; do read_list "$mode" before "$WORK_DIR/$mode.before" || fail "Не удалось сохранить список $mode"; done
log_event snapshot "Текущая версия: $OLD_VERSION; цель: $TARGET_VERSION; локация: ${OLD_LOCATION:-disconnected}; списки General/Selective прочитаны" || fail 'Не удалось записать исходное состояние'
CLI_REAL="$(readlink -f "$CLI" 2>/dev/null || printf '%s' "$CLI")"
[ -f "$CLI_REAL" ] || fail 'Не найден установленный файл CLI'
# Keep only the executable and the two list snapshots in RAM. No profile logs.
binary_kb="$(wc -c < "$CLI_REAL" | awk '{print int(($1+1023)/1024)}')"
case "$binary_kb" in ''|*[!0-9]*|0) fail 'Не удалось определить размер CLI';; esac
for volume in "$STATE_DIR" "$(dirname "$CLI_REAL")" /tmp; do
  df -k "$volume" | awk -v need="$binary_kb" 'END {exit !(NF>=5 && $(NF-2) ~ /^[0-9]+$/ && $(NF-2) >= need*2+4096)}' ||
    fail 'Недостаточно места для обновления CLI или размер раздела неизвестен'
done
mkdir "$BACKUP_DIR" || fail 'Не удалось создать временную копию. Возможно, остались данные восстановления после ошибки.'
BACKUP="$BACKUP_DIR"
cp -p "$CLI_REAL" "$BACKUP/adguardvpn-cli" &&
  cmp -s "$CLI_REAL" "$BACKUP/adguardvpn-cli" &&
  cp "$WORK_DIR/general.before" "$BACKUP/general.txt" &&
  cp "$WORK_DIR/selective.before" "$BACKUP/selective.txt" ||
  fail 'Не удалось сохранить CLI и списки во временном каталоге'
log_event backup-ready 'Исполняемый файл CLI и списки сохранены до проверки обновления' || fail 'Не удалось записать проверку копии'

PHASE=updating; PHASE_STARTED="$(date +%s)"; MESSAGE='Обновляем AdGuard VPN CLI'; write_status || fail 'Не удалось сохранить состояние задачи'
log_event phase "$MESSAGE" || fail 'Не удалось записать этап установки'
site_event 'Выполняется установка CLI' info || true
UPDATE_STARTED=true
cd "$WORK_DIR" || fail 'Не удалось перейти во временный каталог для обновления'
run_cli update update -y
update_rc=$?
[ "$CLI_LOG_FAILED" = false ] || fail 'Не удалось сохранить полный вывод CLI в файловом журнале'
[ "$update_rc" -eq 0 ] || fail "Команда обновления CLI завершилась с кодом $update_rc"
PHASE=verifying; PHASE_STARTED="$(date +%s)"; MESSAGE='Проверяем версию, списки и VPN'; write_status || fail 'Не удалось сохранить состояние задачи'
log_event phase "$MESSAGE" || fail 'Не удалось записать этап проверки'
NEW_VERSION="$(version_from_cli new-version)" || fail 'Не удалось прочитать новую версию CLI'
[ -n "$NEW_VERSION" ] && [ "$NEW_VERSION" != "$OLD_VERSION" ] || fail 'Версия CLI после обновления не изменилась'
cli_version_reached "$NEW_VERSION" "$TARGET_VERSION" || fail 'Версия CLI после обновления не совпадает с ожидаемой'
log_event version-verified "Новая версия: $NEW_VERSION" || fail 'Не удалось записать проверку версии'
site_event 'Версия CLI проверена' success || true
run_cli after-status status || fail 'Не удалось проверить VPN после обновления'
NEW_LOCATION="$(status_connected_location after-status)"
if [ -n "$OLD_LOCATION" ] && [ -z "$NEW_LOCATION" ]; then
  cli_payload < "$RAW_DIR/after-status.stdout" | grep -q '^VPN is disconnected' || fail 'CLI не подтвердил отключение VPN после обновления'
  PHASE=reconnecting; PHASE_STARTED="$(date +%s)"; MESSAGE="Восстанавливаем подключение к $OLD_LOCATION"; write_status || true
  log_event reconnect "$MESSAGE" || true
  RESTORE_ATTEMPTED=true
  run_cli reconnect connect --location "$OLD_LOCATION" || fail 'Не удалось восстановить подключение VPN'
  run_cli restored-status status || fail 'Не удалось проверить восстановленное подключение'
  NEW_LOCATION="$(status_connected_location restored-status)"
  [ "$NEW_LOCATION" = "$OLD_LOCATION" ] || fail 'Подключение восстановилось к другой локации'
  RESTORED=true
  log_event restored "VPN восстановлен: $NEW_LOCATION" || true
  site_event 'VPN восстановлен после обновления' success || true
  PHASE=verifying; PHASE_STARTED="$(date +%s)"; MESSAGE='Проверяем списки после восстановления VPN'; write_status || true
fi
[ -z "$OLD_LOCATION" ] || [ "$NEW_LOCATION" = "$OLD_LOCATION" ] || fail 'После обновления VPN подключён к другой локации'
[ -n "$OLD_LOCATION" ] || cli_payload < "$RAW_DIR/after-status.stdout" | grep -q '^VPN is disconnected' || fail 'VPN изменил состояние после обновления'
for mode in general selective; do
  read_list "$mode" after "$WORK_DIR/$mode.after" || fail "Не удалось проверить список $mode"
  cmp -s "$WORK_DIR/$mode.before" "$WORK_DIR/$mode.after" || fail "Список $mode изменился после обновления"
  log_event list-verified "Список $mode совпадает с исходным" || fail 'Не удалось записать результат проверки списка'
done
site_event 'Списки General и Selective проверены' success || true
rm -f "$NOTICE_FILE"
RESULT=success; PHASE=complete; MESSAGE='CLI обновлён; версия, списки и VPN проверены'
log_event complete "$MESSAGE; версия $NEW_VERSION; локация ${NEW_LOCATION:-disconnected}" || fail 'Не удалось записать итог обновления в файловый журнал'
write_status || fail 'Не удалось сохранить итог обновления'
site_event 'Версия и списки проверены; обновление CLI завершено' success || true
