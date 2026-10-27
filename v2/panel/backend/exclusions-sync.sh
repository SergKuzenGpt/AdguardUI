#!/opt/bin/sh
# Background synchronizer for Panel v2 URL exclusion lists.
PATH=/opt/bin:/opt/sbin:/bin:/sbin:/usr/bin:/usr/sbin
[ -n "${PANEL_V2_EXTRA_PATH:-}" ] && PATH="$PANEL_V2_EXTRA_PATH:$PATH"
export PATH
HOME=/opt/home/admin
export HOME XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share" XDG_CACHE_HOME="$HOME/.cache"

CLI="${ADGUARD_VPN_CLI:-$(command -v adguardvpn-cli 2>/dev/null)}"
CURL="${PANEL_V2_CURL:-curl}"
STATE_DIR="${PANEL_V2_STATE_DIR:-/opt/var/adguard-vpn-panel-v2}"
URL_HELPER="${PANEL_V2_URL_HELPER:-/opt/share/www/cgi-bin/exclusions-url.sh}"
CLI_OUTPUT_HELPER="${PANEL_V2_CLI_OUTPUT_HELPER:-/opt/share/www/cgi-bin/cli-output.sh}"
EXCLUSIONS_DIR="$STATE_DIR/exclusions"
CONFIG_FILE="$EXCLUSIONS_DIR/state.json"
STATUS_FILE="$EXCLUSIONS_DIR/status.json"
LOCK_DIR="$EXCLUSIONS_DIR/lock"
UPDATE_LOCK_DIR="$STATE_DIR/cli-update.lock"
ACTIVITY_DIR="$STATE_DIR"
UPDATE_NOTICE_FILE="$STATE_DIR/cli-update-notice.json"
SCHEDULER_FILE="${PANEL_V2_SCHEDULER_FILE:-/tmp/adguard-vpn-panel-v2-scheduler.json}"
SCHEDULER_EVENT_KEY_FILE="${PANEL_V2_SCHEDULER_EVENT_KEY_FILE:-/tmp/adguard-vpn-panel-v2-scheduler-event-key}"
MAX_BYTES=3145728
TASK_KIND=exclusions-sync
SELF="$0"
TMP_FILES=''
OWN_LOCK=false

DEFAULT_GENERAL_URL='https://gist.githubusercontent.com/SergKuzenGpt/3bb2a7a239e7255e063e00ee5abcac80/raw/general.txt'
DEFAULT_SELECTIVE_URL='https://gist.githubusercontent.com/SergKuzenGpt/0c1e0d1c765698b38b5539d7da973e78/raw/selective.txt'

[ -r "$URL_HELPER" ] || { printf 'Required URL helper is unavailable: %s\n' "$URL_HELPER" >&2; exit 2; }
. "$URL_HELPER"
[ -r "$CLI_OUTPUT_HELPER" ] || { printf 'Required CLI output helper is unavailable: %s\n' "$CLI_OUTPUT_HELPER" >&2; exit 2; }
. "$CLI_OUTPUT_HELPER"

cleanup() {
  [ -n "$TMP_FILES" ] && rm -f $TMP_FILES 2>/dev/null || true
  if [ "$OWN_LOCK" = true ] && [ -d "$LOCK_DIR" ]; then
    owner="$(cat "$LOCK_DIR/job_id" 2>/dev/null)"
    if [ -n "$TASK_JOB_ID" ] && [ "$owner" = "$TASK_JOB_ID" ]; then
      rm -f "$LOCK_DIR/job_id" "$LOCK_DIR/pid" "$LOCK_DIR/created" 2>/dev/null || true
      rmdir "$LOCK_DIR" 2>/dev/null || true
    fi
  fi
}
trap cleanup EXIT HUP INT TERM

now_ms() { date +%s 2>/dev/null | awk '/^[0-9]+$/ {print $1 "000"; exit}'; }
now_s() { date +%s 2>/dev/null; }

json_write() {
  target="$1"; content="$2"
  mkdir -p "$EXCLUSIONS_DIR" || return 1
  temp="$(mktemp "$EXCLUSIONS_DIR/.write.XXXXXX")" || return 1
  TMP_FILES="$TMP_FILES $temp"
  printf '%s\n' "$content" > "$temp" || return 1
  chmod 600 "$temp" 2>/dev/null || true
  mv "$temp" "$target"
}

ensure_config() {
  mkdir -p "$EXCLUSIONS_DIR" || return 1
  if [ -s "$CONFIG_FILE" ] && jq -e '.schedule and (.general_url|type == "string") and (.selective_url|type == "string")' "$CONFIG_FILE" >/dev/null 2>&1; then
    current="$(jq -c . "$CONFIG_FILE")" || return 1
    normalized="$(exclusions_normalize_state_json "$current")" || return 1
    [ "$normalized" = "$current" ] || json_write "$CONFIG_FILE" "$normalized" || return 1
    return 0
  fi
  json_write "$CONFIG_FILE" "$(jq -cn --arg general "$DEFAULT_GENERAL_URL" --arg selective "$DEFAULT_SELECTIVE_URL" '{general_url:$general,selective_url:$selective,schedule:"05:00",last_scheduled_date:null}')"
}

normalized_status() {
  if [ -s "$STATUS_FILE" ] && jq -e . "$STATUS_FILE" >/dev/null 2>&1; then
    jq -c '
      if (.version // 0) == 2 then
        {version:2,active_job:(.active_job // null),last_job:(.last_job // null),modes:{general:(.modes.general // {}),selective:(.modes.selective // {})}}
      else
        . as $old
        | def legacy_mode($name):
            ($old.modes[$name].last_success? // null) as $item
            | if $item == null then {} else
                ($item | {type:"sync",result:"success",source_lines:(.source_lines // 0),cli_lines_before:null,cli_lines_after:(.source_lines // 0),planned_add:(.added // 0),planned_remove:(.removed // 0),added:(.added // 0),removed:(.removed // 0),failed:(.errors // 0),warnings:0,command_errors:0,finished_at:(.finished_at // null),message:"Импортирован результат предыдущей версии"}) as $attempt
                | {state:"synchronized",last_attempt:$attempt,last_sync:$attempt}
              end;
          {version:2,active_job:null,
           last_job:(if $old.last? == null then null else {job_id:null,type:"sync",trigger:"legacy",result:($old.last.result // "partial"),started_at:($old.last.started_at // null),finished_at:($old.last.finished_at // null),duration_ms:($old.last.duration_ms // 0),added:($old.last.added // 0),removed:($old.last.removed // 0),failed:($old.last.errors // 0),mode_errors:0,warnings:0,command_errors:0,message:"Импортирован результат предыдущей версии"} end),
           modes:{general:legacy_mode("general"),selective:legacy_mode("selective")}}
      end
    ' "$STATUS_FILE" 2>/dev/null
  else
    printf '%s' '{"version":2,"active_job":null,"last_job":null,"modes":{"general":{},"selective":{}}}'
  fi
}

ensure_status() {
  if [ -s "$STATUS_FILE" ] && jq -e '.version == 2 and (.modes|type == "object")' "$STATUS_FILE" >/dev/null 2>&1; then
    return 0
  fi
  current="$(normalized_status)" || current='{"version":2,"active_job":null,"last_job":null,"modes":{"general":{},"selective":{}}}'
  json_write "$STATUS_FILE" "$current"
}

log() {
  stage="$1"; mode="${2:-}"; message="${3:-}"; extra="${4-}"
  [ -n "$extra" ] || extra='{}'
  day="$(date +%F 2>/dev/null)"
  case "$day" in ????-??-??) ;; *) return 0 ;; esac
  entry="$(jq -cn --arg kind "$TASK_KIND" --arg stage "$stage" --arg mode "$mode" --arg message "$message" --arg job_id "${TASK_JOB_ID:-}" --argjson timestamp_ms "$(now_ms)" --argjson extra "$extra" '{kind:$kind,stage:$stage,mode:(if $mode=="" then null else $mode end),message:$message,job_id:(if $job_id=="" then null else $job_id end),timestamp_ms:$timestamp_ms} + $extra' 2>/dev/null)" || return 0
  printf '%s\n' "$entry" >> "$ACTIVITY_DIR/activity-$day.jsonl" 2>/dev/null || true
  chmod 600 "$ACTIVITY_DIR/activity-$day.jsonl" 2>/dev/null || true
}

record_summary() {
  result="$1"; task_type="$2"; added="$3"; removed="$4"; failed="$5"; mode_errors="$6"; warnings="$7"
  day="$(date +%F 2>/dev/null)"; case "$day" in ????-??-??) ;; *) return 0 ;; esac
  if [ "$task_type" = clear ]; then
    label="Очистка исключений: удалено $removed, не очищено $failed"
  else
    label="Синхронизация исключений: добавлено $added, удалено $removed, не применено $failed"
  fi
  [ "$mode_errors" -gt 0 ] && label="$label, ошибок режимов $mode_errors"
  [ "$warnings" -gt 0 ] && label="$label, предупреждений $warnings"
  entry="$(jq -cn --arg kind event --arg origin system --arg event exclusions.sync --arg label "$label" --arg result "$result" --arg job_id "$TASK_JOB_ID" --arg trigger "$TASK_TRIGGER" --argjson timestamp_ms "$(now_ms)" '{kind:$kind,origin:$origin,event:$event,label:$label,result:$result,job_id:$job_id,trigger:$trigger,timestamp_ms:$timestamp_ms}')" || return 0
  printf '%s\n' "$entry" >> "$ACTIVITY_DIR/activity-$day.jsonl" 2>/dev/null || true
}

local_time_at_epoch() {
  date -d "@$1" '+%Y-%m-%dT%H:%M:%S' 2>/dev/null || true
}

next_minute_at() {
  seconds="$(now_s)"
  case "$seconds" in ''|*[!0-9]*) printf '%s' next-minute ;; *) local_time_at_epoch "$((seconds+60))" ;; esac
}

tomorrow_at_schedule() {
  schedule_value="$1"; seconds="$(now_s)"
  case "$seconds" in
    ''|*[!0-9]*) printf 'tomorrowT%s:00' "$schedule_value" ;;
    *) tomorrow="$(date -d "@$((seconds+86400))" +%F 2>/dev/null || true)"; [ -n "$tomorrow" ] && printf '%sT%s:00' "$tomorrow" "$schedule_value" || printf 'tomorrowT%s:00' "$schedule_value" ;;
  esac
}

write_scheduler_state() {
  decision="$1"; next_attempt="$2"; schedule_value="$3"; last_date="$4"; message="$5"
  checked="$(now_ms)"
  content="$(jq -cn --arg decision "$decision" --arg next_attempt "$next_attempt" --arg schedule "$schedule_value" --arg last_date "$last_date" --arg message "$message" --argjson checked_at "$checked" '{version:1,checked_at:$checked_at,schedule:$schedule,last_scheduled_date:(if $last_date=="" then null else $last_date end),decision:$decision,next_attempt_at:(if $next_attempt=="" then null else $next_attempt end),trigger:"scheduled",message:$message}')" || return 1
  scheduler_dir="$(dirname "$SCHEDULER_FILE")"; mkdir -p "$scheduler_dir" || return 1
  scheduler_temp="$SCHEDULER_FILE.$$"
  printf '%s\n' "$content" > "$scheduler_temp" || return 1
  chmod 600 "$scheduler_temp" 2>/dev/null || true
  mv "$scheduler_temp" "$SCHEDULER_FILE"
}

record_scheduler_event() {
  decision="$1"; result="$2"; label="$3"; schedule_value="$4"; last_date="$5"; next_attempt="$6"; dedup_key="${7:-}"
  if [ -n "$dedup_key" ]; then
    previous_key="$(cat "$SCHEDULER_EVENT_KEY_FILE" 2>/dev/null || true)"
    [ "$previous_key" = "$dedup_key" ] && return 0
  fi
  day="$(date +%F 2>/dev/null)"; case "$day" in ????-??-??) ;; *) return 0 ;; esac
  entry="$(jq -cn --arg kind event --arg origin system --arg event exclusions.scheduler --arg label "$label" --arg result "$result" --arg trigger scheduled --arg schedule "$schedule_value" --arg last_date "$last_date" --arg decision "$decision" --arg next_attempt "$next_attempt" --argjson timestamp_ms "$(now_ms)" '{kind:$kind,origin:$origin,event:$event,label:$label,result:$result,trigger:$trigger,schedule:$schedule,previous_schedule:null,last_scheduled_date:(if $last_date=="" then null else $last_date end),decision:$decision,next_attempt_at:(if $next_attempt=="" then null else $next_attempt end),timestamp_ms:$timestamp_ms}')" || return 0
  printf '%s\n' "$entry" >> "$ACTIVITY_DIR/activity-$day.jsonl" 2>/dev/null || true
  if [ -n "$dedup_key" ]; then
    key_temp="$SCHEDULER_EVENT_KEY_FILE.$$"
    printf '%s\n' "$dedup_key" > "$key_temp" 2>/dev/null && mv "$key_temp" "$SCHEDULER_EVENT_KEY_FILE" 2>/dev/null || true
  fi
}

lock_is_live() {
  [ -d "$LOCK_DIR" ] || return 1
  lock_pid="$(cat "$LOCK_DIR/pid" 2>/dev/null)"
  case "$lock_pid" in
    ''|*[!0-9]*) ;;
    *)
      if kill -0 "$lock_pid" 2>/dev/null; then
        lock_job_id="$(cat "$LOCK_DIR/job_id" 2>/dev/null)"
        if [ -r "/proc/$lock_pid/cmdline" ]; then
          lock_command="$( (tr '\000' ' ' < "/proc/$lock_pid/cmdline") 2>/dev/null || true)"
          case "$lock_command" in *exclusions-sync.sh*"$lock_job_id"*) return 0 ;; esac
        else
          return 0
        fi
      fi
      ;;
  esac
  lock_created="$(cat "$LOCK_DIR/created" 2>/dev/null)"
  case "$lock_created" in ''|*[!0-9]*) return 1 ;; esac
  lock_age=$(( $(now_s) - lock_created ))
  [ "$lock_age" -ge 0 ] && [ "$lock_age" -le 120 ]
}

remove_stale_lock() {
  [ -d "$LOCK_DIR" ] || return 0
  rm -f "$LOCK_DIR/job_id" "$LOCK_DIR/pid" "$LOCK_DIR/created" 2>/dev/null || true
  rmdir "$LOCK_DIR" 2>/dev/null || true
}

mark_interrupted() {
  current="$(normalized_status)"; ended="$(now_ms)"
  active_id="$(printf '%s' "$current" | jq -r '.active_job.job_id // empty')"
  [ -n "$active_id" ] || return 0
  updated="$(printf '%s' "$current" | jq -c --argjson ended "$ended" '
    .active_job as $active
    | .last_job={job_id:$active.job_id,type:$active.type,trigger:$active.trigger,result:"interrupted",started_at:($active.started_at // $active.requested_at),finished_at:$ended,duration_ms:(if ($active.started_at // null) == null then 0 else ([$ended-$active.started_at,0]|max) end),added:($active.added // 0),removed:($active.removed // 0),failed:($active.failed // 0),mode_errors:([($active.mode_errors // 0),1]|max),warnings:($active.warnings // 0),command_errors:($active.command_errors // 0),message:"Задача прервана: процесс worker больше не выполняется"}
    | .active_job=null')"
  json_write "$STATUS_FILE" "$updated"
}

reconcile_status() {
  ensure_status || return 1
  active_id="$(jq -r '.active_job.job_id // empty' "$STATUS_FILE")"
  if [ -d "$LOCK_DIR" ]; then
    lock_is_live && return 0
    remove_stale_lock
    [ -n "$active_id" ] && mark_interrupted
  elif [ -n "$active_id" ]; then
    mark_interrupted
  fi
}

write_queued_status() {
  task_type="$1"; trigger="$2"; job_id="$3"; requested="$4"
  current="$(normalized_status)"
  updated="$(printf '%s' "$current" | jq -c --arg id "$job_id" --arg type "$task_type" --arg trigger "$trigger" --argjson requested "$requested" '.active_job={job_id:$id,type:$type,trigger:$trigger,state:"queued",requested_at:$requested,started_at:null,pid:null,mode:null,phase:"queued",processed:0,total:0,added:0,removed:0,failed:0,mode_errors:0,warnings:0,command_errors:0,message:"Задача поставлена в очередь"}')"
  json_write "$STATUS_FILE" "$updated"
}

enqueue_task() {
  task_type="$1"; trigger="$2"
  ensure_config && reconcile_status || return 2
  if ! mkdir "$LOCK_DIR" 2>/dev/null; then
    current="$(normalized_status)"
    jq -cn --argjson status "$current" --arg job_id "$(printf '%s' "$current" | jq -r '.active_job.job_id // empty')" '{accepted:false,already_running:true,job_id:(if $job_id=="" then null else $job_id end),status:$status}'
    return 0
  fi
  if [ -d "$UPDATE_LOCK_DIR" ]; then
    rmdir "$LOCK_DIR" 2>/dev/null || true
    current="$(normalized_status)"
    jq -cn --argjson status "$current" '{accepted:false,already_running:true,job_id:null,status:$status}'
    return 0
  fi
  requested="$(now_ms)"; job_id="$(now_s)-$$"
  printf '%s\n' "$job_id" > "$LOCK_DIR/job_id"
  printf '%s\n' "$(now_s)" > "$LOCK_DIR/created"
  write_queued_status "$task_type" "$trigger" "$job_id" "$requested" || { remove_stale_lock; return 2; }
  if [ "$trigger" = scheduled ]; then
    json_write "$CONFIG_FILE" "$(jq --arg today "$(date +%F)" '.last_scheduled_date=$today' "$CONFIG_FILE")" || { remove_stale_lock; return 2; }
  fi
  "$SELF" run "$task_type" "$trigger" "$job_id" </dev/null >/dev/null 2>&1 &
  current="$(normalized_status)"
  jq -cn --arg id "$job_id" --argjson status "$current" '{accepted:true,already_running:false,job_id:$id,status:$status}'
}

set_active_phase() {
  phase="$1"; mode="$2"; processed="$3"; total="$4"; message="$5"
  current="$(normalized_status)"
  updated="$(printf '%s' "$current" | jq -c --arg id "$TASK_JOB_ID" --arg phase "$phase" --arg mode "$mode" --arg message "$message" --argjson processed "$processed" --argjson total "$total" --argjson added "$TASK_ADDED" --argjson removed "$TASK_REMOVED" --argjson failed "$TASK_FAILED" --argjson mode_errors "$TASK_MODE_ERRORS" --argjson warnings "$TASK_WARNINGS" --argjson command_errors "$TASK_COMMAND_ERRORS" '
    if .active_job.job_id == $id then .active_job += {state:"running",phase:$phase,mode:(if $mode=="" then null else $mode end),processed:$processed,total:$total,added:$added,removed:$removed,failed:$failed,mode_errors:$mode_errors,warnings:$warnings,command_errors:$command_errors,message:$message} else . end')"
  json_write "$STATUS_FILE" "$updated" || true
}

start_running() {
  started="$(now_ms)"; current="$(normalized_status)"
  updated="$(printf '%s' "$current" | jq -c --arg id "$TASK_JOB_ID" --argjson started "$started" --argjson pid "$$" 'if .active_job.job_id == $id then .active_job += {state:"running",started_at:$started,pid:$pid,phase:"starting",message:"Worker запущен"} else . end')"
  json_write "$STATUS_FILE" "$updated" || return 1
  TASK_STARTED_MS="$started"
}

update_mode_result() {
  mode="$1"; state="$2"; result="$3"; source_lines="$4"; before_lines="$5"; after_lines="$6"; planned_add="$7"; planned_remove="$8"; added="$9"
  shift 9
  removed="$1"; failed="$2"; warnings="$3"; command_errors="$4"; message="$5"; finished="$(now_ms)"
  current="$(normalized_status)"
  updated="$(printf '%s' "$current" | jq -c --arg mode "$mode" --arg state "$state" --arg type "$MODE_ATTEMPT_TYPE" --arg result "$result" --arg message "$message" --argjson source_lines "$source_lines" --argjson before_lines "$before_lines" --argjson after_lines "$after_lines" --argjson planned_add "$planned_add" --argjson planned_remove "$planned_remove" --argjson added "$added" --argjson removed "$removed" --argjson failed "$failed" --argjson warnings "$warnings" --argjson command_errors "$command_errors" --argjson finished "$finished" '
    {type:$type,result:$result,source_lines:$source_lines,cli_lines_before:$before_lines,cli_lines_after:$after_lines,planned_add:$planned_add,planned_remove:$planned_remove,added:$added,removed:$removed,failed:$failed,warnings:$warnings,command_errors:$command_errors,finished_at:$finished,message:$message} as $attempt
    | .modes[$mode] = ((.modes[$mode] // {}) + {state:$state,last_attempt:$attempt})
    | if $type == "sync" and $result == "success" then .modes[$mode].last_sync=$attempt else . end')"
  json_write "$STATUS_FILE" "$updated" || true
}

finish_task() {
  result="$1"; ended="$(now_ms)"; duration=$((ended-TASK_STARTED_MS)); [ "$duration" -lt 0 ] && duration=0
  if [ "$TASK_TYPE" = clear ]; then message='Очистка списков CLI завершена'; else message='Синхронизация списков завершена'; fi
  [ "$result" = success ] || message="$message с несовпадениями или ошибками"
  current="$(normalized_status)"
  updated="$(printf '%s' "$current" | jq -c --arg id "$TASK_JOB_ID" --arg type "$TASK_TYPE" --arg trigger "$TASK_TRIGGER" --arg result "$result" --arg message "$message" --argjson started "$TASK_STARTED_MS" --argjson ended "$ended" --argjson duration "$duration" --argjson added "$TASK_ADDED" --argjson removed "$TASK_REMOVED" --argjson failed "$TASK_FAILED" --argjson mode_errors "$TASK_MODE_ERRORS" --argjson warnings "$TASK_WARNINGS" --argjson command_errors "$TASK_COMMAND_ERRORS" '
    if .active_job.job_id == $id then .last_job={job_id:$id,type:$type,trigger:$trigger,result:$result,started_at:$started,finished_at:$ended,duration_ms:$duration,added:$added,removed:$removed,failed:$failed,mode_errors:$mode_errors,warnings:$warnings,command_errors:$command_errors,message:$message} | .active_job=null else . end')"
  json_write "$STATUS_FILE" "$updated" || true
  log complete '' "$message" "$(jq -cn --arg result "$result" --arg type "$TASK_TYPE" --argjson added "$TASK_ADDED" --argjson removed "$TASK_REMOVED" --argjson failed "$TASK_FAILED" --argjson mode_errors "$TASK_MODE_ERRORS" --argjson warnings "$TASK_WARNINGS" --argjson command_errors "$TASK_COMMAND_ERRORS" --argjson duration_ms "$duration" '{result:$result,type:$type,added:$added,removed:$removed,failed:$failed,mode_errors:$mode_errors,warnings:$warnings,command_errors:$command_errors,duration_ms:$duration_ms}')"
  record_summary "$result" "$TASK_TYPE" "$TASK_ADDED" "$TASK_REMOVED" "$TASK_FAILED" "$TASK_MODE_ERRORS" "$TASK_WARNINGS"
}

run_cli() {
  CLI_OUT="$(mktemp /tmp/adguard-vpn-panel-v2.excl.out.XXXXXX)" || return 1
  CLI_ERR="$(mktemp /tmp/adguard-vpn-panel-v2.excl.err.XXXXXX)" || return 1
  TMP_FILES="$TMP_FILES $CLI_OUT $CLI_ERR"
  CLI_STARTED_MS="$(now_ms)"
  timeout --signal=TERM --kill-after=2s 35 "$CLI" "$@" >"$CLI_OUT" 2>"$CLI_ERR"
  CLI_RC=$?; CLI_DURATION=$(( $(now_ms) - CLI_STARTED_MS )); [ "$CLI_DURATION" -lt 0 ] && CLI_DURATION=0
  cli_notice_record "$UPDATE_NOTICE_FILE" "$CLI_OUT" "$CLI_ERR" || true
  record_cli_run "$@"
  return 0
}

record_cli_run() (
  umask 077
  day="$(date +%F 2>/dev/null)"
  case "$day" in ????-??-??) ;; *) return 0 ;; esac
  command="$CLI"
  for argument in "$@"; do command="$command $argument"; done
  entry="$(jq -cn --arg kind cli --arg origin system --arg action exclusions.worker --arg job_id "${TASK_JOB_ID:-}" --arg command "$command" --rawfile stdout "$CLI_OUT" --rawfile stderr "$CLI_ERR" --argjson exit_code "$CLI_RC" --argjson duration_ms "$CLI_DURATION" --argjson timestamp_ms "$(now_ms)" '{kind:$kind,origin:$origin,action:$action,job_id:(if $job_id=="" then null else $job_id end),command:$command,stdout:$stdout,stderr:$stderr,exit_code:$exit_code,duration_ms:$duration_ms,truncated:false,timestamp_ms:$timestamp_ms}' 2>/dev/null)" || return 0
  printf '%s\n' "$entry" >> "$ACTIVITY_DIR/cli-$day.jsonl" 2>/dev/null || return 0
  chmod 600 "$ACTIVITY_DIR/cli-$day.jsonl" 2>/dev/null || true
  count=0
  for file in $(ls -1 "$ACTIVITY_DIR"/cli-????-??-??.jsonl 2>/dev/null | sort -r); do
    count=$((count+1))
    [ "$count" -le 3 ] || rm -f "$file"
  done
)

classify() {
  operation="$1"; text="$(cat "$CLI_OUT" "$CLI_ERR" 2>/dev/null | cli_payload | tr 'A-Z' 'a-z')"
  [ "$CLI_RC" -ne 0 ] && { printf error; return; }
  case "$operation" in
    add) case "$text" in *already*exist*) printf already ;; *added*|*success*) printf changed ;; *) printf unknown ;; esac ;;
    remove) case "$text" in *not*found*|*does*not*exist*|*absent*) printf absent ;; *removed*|*success*) printf changed ;; *) printf unknown ;; esac ;;
    clear) case "$text" in *cleared*|*removed*|*success*) printf changed ;; *) printf unknown ;; esac ;;
    *) printf unknown ;;
  esac
}

command_log_json() {
  result="$1"; count="$2"
  jq -cn --arg result "$result" --argjson batch_size "$count" --argjson exit_code "$CLI_RC" --argjson duration_ms "$CLI_DURATION" --rawfile stdout "$CLI_OUT" --rawfile stderr "$CLI_ERR" '{result:$result,batch_size:$batch_size,exit_code:$exit_code,duration_ms:$duration_ms} + (if $result=="unknown" or $result=="error" then {stdout:($stdout|.[0:512]),stderr:($stderr|.[0:512])} else {} end)'
}

fetch_source() {
  mode="$1"; url="$2"
  raw="$(mktemp /tmp/adguard-vpn-panel-v2.excl.source.XXXXXX)" || return 1
  clean="$(mktemp /tmp/adguard-vpn-panel-v2.excl.clean.XXXXXX)" || return 1
  curl_error="$(mktemp /tmp/adguard-vpn-panel-v2.excl.curl.XXXXXX)" || return 1
  TMP_FILES="$TMP_FILES $raw $clean $curl_error"
  set_active_phase downloading "$mode" 0 0 "Скачивание источника $mode"
  cache_token="${TASK_JOB_ID:-sync}-$mode-$(now_s)-$$"
  download_url="$(exclusions_source_download_url "$url" "$cache_token")" || return 1
  log download "$mode" 'Скачивание URL' "$(jq -cn --arg url "$download_url" '{url:$url}')"
  (ulimit -f 6144 2>/dev/null || true; "$CURL" --fail --location --silent --show-error --connect-timeout 10 --max-time 60 --max-filesize "$MAX_BYTES" --output "$raw" "$download_url") 2>"$curl_error"
  fetch_rc=$?; size="$(wc -c < "$raw" 2>/dev/null || printf 0)"
  if [ "$fetch_rc" -ne 0 ] || [ "$size" -gt "$MAX_BYTES" ]; then
    log download "$mode" 'Ошибка скачивания URL' "$(jq -cn --argjson exit_code "$fetch_rc" --argjson bytes "$size" --rawfile stderr "$curl_error" '{exit_code:$exit_code,bytes:$bytes,stderr:($stderr|.[0:512])}')"
    return 1
  fi
  set_active_phase parsing_source "$mode" 0 0 "Проверка источника $mode"
  sed 's/\r$//' "$raw" | awk '$0 !~ /^[[:space:]]*$/ && $0 !~ /^[[:space:]]*#/' | sort -u > "$clean"
  if sed -n '1,20p' "$clean" | grep -Eiq '^[[:space:]]*<(html|!doctype|head|body)([[:space:]>])'; then
    log download "$mode" 'Отклонён HTML вместо списка' "$(jq -cn --argjson bytes "$size" '{bytes:$bytes}')"
    return 1
  fi
  SOURCE_FILE="$clean"; SOURCE_COUNT="$(wc -l < "$clean" | tr -d ' ')"
  log source "$mode" 'Источник обработан' "$(jq -cn --argjson bytes "$size" --argjson source_lines "$SOURCE_COUNT" '{bytes:$bytes,source_lines:$source_lines}')"
  return 0
}

parse_show() {
  mode="$1"; listed="$(mktemp /tmp/adguard-vpn-panel-v2.excl.show.XXXXXX)" || return 1
  parsed="$(mktemp /tmp/adguard-vpn-panel-v2.excl.parsed.XXXXXX)" || return 1
  TMP_FILES="$TMP_FILES $listed $parsed"
  run_cli site-exclusions show --for-mode "$mode" || return 1
  log show "$mode" 'Получен список CLI' "$(jq -cn --argjson exit_code "$CLI_RC" --argjson duration_ms "$CLI_DURATION" --rawfile stderr "$CLI_ERR" '{exit_code:$exit_code,duration_ms:$duration_ms} + (if $exit_code==0 and ($stderr|length)==0 then {} else {stderr:($stderr|.[0:512])} end)')"
  [ "$CLI_RC" -eq 0 ] || return 1
  case "$mode" in general) expected='Exclusions for GENERAL mode:' ;; selective) expected='Exclusions for SELECTIVE mode:' ;; *) return 1 ;; esac
  cli_payload < "$CLI_OUT" | awk -v expected="$expected" '
    BEGIN { headers=0; bad=0 }
    {
      line=$0
      sub(/\r$/, "", line)
      gsub(/\033\[[0-9;]*[[:alpha:]]/, "", line)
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
   ' > "$parsed"
  parse_rc=$?
  if [ "$parse_rc" -ne 0 ]; then
    log show "$mode" 'Нераспознанный формат show' "$(jq -cn --argjson parse_exit "$parse_rc" '{parse_exit:$parse_exit}')"
    return 1
  fi
  sort -u "$parsed" > "$listed"
  CLI_FILE="$listed"; CLI_COUNT="$(wc -l < "$listed" | tr -d ' ')"
  return 0
}

set_difference() {
  present_file="$1"; candidate_file="$2"; output_file="$3"
  awk 'FILENAME == ARGV[1] { present[$0]=1; next } !($0 in present) { print }' "$present_file" "$candidate_file" > "$output_file"
}

apply_command() {
  operation="$1"; mode="$2"; input_file="$3"; count="$4"
  batch="$(tr '\n' ' ' < "$input_file" | sed 's/ $//')"
  run_cli site-exclusions "$operation" "$batch" --for-mode "$mode" || return 1
  command_result="$(classify "$operation")"
  log "$operation" "$mode" "Пакет $operation" "$(command_log_json "$command_result" "$count")"
  if [ "$command_result" = unknown ]; then
    TASK_WARNINGS=$((TASK_WARNINGS+1)); MODE_WARNINGS=$((MODE_WARNINGS+1))
    return 0
  fi
  [ "$command_result" = error ] || return 0
  if [ "$count" -le 1 ]; then
    TASK_COMMAND_ERRORS=$((TASK_COMMAND_ERRORS+1)); MODE_COMMAND_ERRORS=$((MODE_COMMAND_ERRORS+1))
    return 0
  fi
  fallback_errors=0; fallback_warnings=0
  log fallback "$mode" "Fallback одиночных $operation" "$(jq -cn --argjson batch_size "$count" '{batch_size:$batch_size}')"
  while IFS= read -r item || [ -n "$item" ]; do
    [ -n "$item" ] || continue
    run_cli site-exclusions "$operation" "$item" --for-mode "$mode" || continue
    single_result="$(classify "$operation")"
    case "$single_result" in
      unknown) TASK_WARNINGS=$((TASK_WARNINGS+1)); MODE_WARNINGS=$((MODE_WARNINGS+1)); fallback_warnings=$((fallback_warnings+1)) ;;
      error) TASK_COMMAND_ERRORS=$((TASK_COMMAND_ERRORS+1)); MODE_COMMAND_ERRORS=$((MODE_COMMAND_ERRORS+1)); fallback_errors=$((fallback_errors+1)) ;;
    esac
  done < "$input_file"
  log fallback "$mode" "Fallback одиночных $operation завершён" "$(jq -cn --argjson batch_size "$count" --argjson command_errors "$fallback_errors" --argjson warnings "$fallback_warnings" '{batch_size:$batch_size,command_errors:$command_errors,warnings:$warnings}')"
}

apply_file_batched() {
  operation="$1"; mode="$2"; source_file="$3"; total="$4"; phase="$5"; phase_label="$6"
  batch_file="$(mktemp /tmp/adguard-vpn-panel-v2.excl.batch.XXXXXX)" || return 1
  TMP_FILES="$TMP_FILES $batch_file"; count=0; processed=0
  set_active_phase "$phase" "$mode" 0 "$total" "$phase_label"
  while IFS= read -r item || [ -n "$item" ]; do
    [ -n "$item" ] || continue
    printf '%s\n' "$item" >> "$batch_file"; count=$((count+1))
    [ "$count" -eq 50 ] || continue
    apply_command "$operation" "$mode" "$batch_file" "$count"
    processed=$((processed+count)); set_active_phase "$phase" "$mode" "$processed" "$total" "$phase_label"
    : > "$batch_file"; count=0
  done < "$source_file"
  if [ "$count" -gt 0 ]; then
    apply_command "$operation" "$mode" "$batch_file" "$count"
    processed=$((processed+count)); set_active_phase "$phase" "$mode" "$processed" "$total" "$phase_label"
  fi
}

apply_file_singly() {
  operation="$1"; mode="$2"; source_file="$3"; total="$4"; phase="$5"; phase_label="$6"
  one_file="$(mktemp /tmp/adguard-vpn-panel-v2.excl.single.XXXXXX)" || return 1
  TMP_FILES="$TMP_FILES $one_file"; processed=0
  set_active_phase "$phase" "$mode" 0 "$total" "$phase_label"
  while IFS= read -r item || [ -n "$item" ]; do
    [ -n "$item" ] || continue
    printf '%s\n' "$item" > "$one_file"
    apply_command "$operation" "$mode" "$one_file" 1
    processed=$((processed+1)); set_active_phase "$phase" "$mode" "$processed" "$total" "$phase_label"
  done < "$source_file"
}

fail_mode() {
  mode="$1"; message="$2"; source_lines="${3:-null}"; before_lines="${4:-null}"
  TASK_MODE_ERRORS=$((TASK_MODE_ERRORS+1))
  update_mode_result "$mode" unverified error "$source_lines" "$before_lines" null 0 0 0 0 0 "$MODE_WARNINGS" "$MODE_COMMAND_ERRORS" "$message"
  set_active_phase mode_failed "$mode" 0 0 "$message"
}

sync_mode() {
  mode="$1"; url="$2"; [ -n "$url" ] || { log skipped "$mode" 'URL не задан, режим пропущен' '{}'; return 0; }
  MODE_ATTEMPT_TYPE=sync; MODE_WARNINGS=0; MODE_COMMAND_ERRORS=0
  if ! fetch_source "$mode" "$url"; then fail_mode "$mode" 'Не удалось загрузить или проверить источник'; return; fi
  set_active_phase reading_cli "$mode" 0 0 "Чтение текущего списка $mode"
  if ! parse_show "$mode"; then fail_mode "$mode" 'Не удалось безопасно разобрать текущий список CLI' "$SOURCE_COUNT"; return; fi
  before_file="$(mktemp /tmp/adguard-vpn-panel-v2.excl.before.XXXXXX)"; add_file="$(mktemp /tmp/adguard-vpn-panel-v2.excl.add.XXXXXX)"; remove_file="$(mktemp /tmp/adguard-vpn-panel-v2.excl.remove.XXXXXX)"
  TMP_FILES="$TMP_FILES $before_file $add_file $remove_file"; cp "$CLI_FILE" "$before_file"; before_count="$CLI_COUNT"
  set_active_phase diffing "$mode" 0 0 "Расчёт изменений $mode"
  set_difference "$before_file" "$SOURCE_FILE" "$add_file" || { fail_mode "$mode" 'Не удалось вычислить добавления' "$SOURCE_COUNT" "$before_count"; return; }
  set_difference "$SOURCE_FILE" "$before_file" "$remove_file" || { fail_mode "$mode" 'Не удалось вычислить удаления' "$SOURCE_COUNT" "$before_count"; return; }
  planned_add="$(wc -l < "$add_file" | tr -d ' ')"; planned_remove="$(wc -l < "$remove_file" | tr -d ' ')"
  log diff "$mode" 'Рассчитан diff' "$(jq -cn --argjson add "$planned_add" --argjson remove "$planned_remove" --argjson source_lines "$SOURCE_COUNT" --argjson cli_lines "$before_count" '{add:$add,remove:$remove,source_lines:$source_lines,cli_lines:$cli_lines}')"
  [ "$planned_add" -eq 0 ] || apply_file_batched add "$mode" "$add_file" "$planned_add" adding "Добавление в $mode"
  [ "$planned_remove" -eq 0 ] || apply_file_batched remove "$mode" "$remove_file" "$planned_remove" removing "Удаление из $mode"

  set_active_phase verifying "$mode" 0 0 "Проверка результата $mode"
  if ! parse_show "$mode"; then fail_mode "$mode" 'Изменения выполнены, но итоговый список CLI не удалось проверить' "$SOURCE_COUNT" "$before_count"; return; fi
  residual_add="$(mktemp /tmp/adguard-vpn-panel-v2.excl.residual-add.XXXXXX)"; residual_remove="$(mktemp /tmp/adguard-vpn-panel-v2.excl.residual-remove.XXXXXX)"
  TMP_FILES="$TMP_FILES $residual_add $residual_remove"
  set_difference "$CLI_FILE" "$SOURCE_FILE" "$residual_add"; set_difference "$SOURCE_FILE" "$CLI_FILE" "$residual_remove"
  residual_add_count="$(wc -l < "$residual_add" | tr -d ' ')"; residual_remove_count="$(wc -l < "$residual_remove" | tr -d ' ')"
  if [ "$residual_add_count" -gt 0 ] || [ "$residual_remove_count" -gt 0 ]; then
    log verify "$mode" 'После пакетных команд остался diff' "$(jq -cn --argjson add "$residual_add_count" --argjson remove "$residual_remove_count" '{add:$add,remove:$remove}')"
    [ "$residual_add_count" -eq 0 ] || apply_file_singly add "$mode" "$residual_add" "$residual_add_count" retrying_add "Повтор оставшихся добавлений $mode"
    [ "$residual_remove_count" -eq 0 ] || apply_file_singly remove "$mode" "$residual_remove" "$residual_remove_count" retrying_remove "Повтор оставшихся удалений $mode"
    set_active_phase verifying "$mode" 0 0 "Повторная проверка $mode"
    if ! parse_show "$mode"; then fail_mode "$mode" 'Повторные изменения выполнены, но итоговый список CLI не удалось проверить' "$SOURCE_COUNT" "$before_count"; return; fi
    set_difference "$CLI_FILE" "$SOURCE_FILE" "$residual_add"; set_difference "$SOURCE_FILE" "$CLI_FILE" "$residual_remove"
    residual_add_count="$(wc -l < "$residual_add" | tr -d ' ')"; residual_remove_count="$(wc -l < "$residual_remove" | tr -d ' ')"
  fi
  after_file="$CLI_FILE"; after_count="$CLI_COUNT"
  actual_add_file="$(mktemp /tmp/adguard-vpn-panel-v2.excl.actual-add.XXXXXX)"; actual_remove_file="$(mktemp /tmp/adguard-vpn-panel-v2.excl.actual-remove.XXXXXX)"
  TMP_FILES="$TMP_FILES $actual_add_file $actual_remove_file"
  set_difference "$before_file" "$after_file" "$actual_add_file"; set_difference "$after_file" "$before_file" "$actual_remove_file"
  actual_added="$(wc -l < "$actual_add_file" | tr -d ' ')"; actual_removed="$(wc -l < "$actual_remove_file" | tr -d ' ')"
  mode_failed=$((residual_add_count+residual_remove_count))
  TASK_ADDED=$((TASK_ADDED+actual_added)); TASK_REMOVED=$((TASK_REMOVED+actual_removed)); TASK_FAILED=$((TASK_FAILED+mode_failed))
  if [ "$mode_failed" -eq 0 ]; then
    mode_state=synchronized; mode_result=success; mode_message='Источник и список CLI совпадают'
  else
    mode_state=mismatch; mode_result=partial; mode_message="Осталось несовпадений: $mode_failed"
  fi
  update_mode_result "$mode" "$mode_state" "$mode_result" "$SOURCE_COUNT" "$before_count" "$after_count" "$planned_add" "$planned_remove" "$actual_added" "$actual_removed" "$mode_failed" "$MODE_WARNINGS" "$MODE_COMMAND_ERRORS" "$mode_message"
  log verify "$mode" "$mode_message" "$(jq -cn --arg result "$mode_result" --argjson cli_lines "$after_count" --argjson added "$actual_added" --argjson removed "$actual_removed" --argjson failed "$mode_failed" --argjson warnings "$MODE_WARNINGS" --argjson command_errors "$MODE_COMMAND_ERRORS" '{result:$result,cli_lines:$cli_lines,added:$added,removed:$removed,failed:$failed,warnings:$warnings,command_errors:$command_errors}')"
  set_active_phase mode_complete "$mode" 0 0 "$mode_message"
}

clear_mode() {
  mode="$1"; MODE_ATTEMPT_TYPE=clear; MODE_WARNINGS=0; MODE_COMMAND_ERRORS=0; before_count=null
  set_active_phase reading_cli "$mode" 0 0 "Чтение списка $mode перед очисткой"
  if parse_show "$mode"; then before_count="$CLI_COUNT"; fi
  set_active_phase clearing "$mode" 0 1 "Очистка списка $mode"
  run_cli site-exclusions clear --for-mode "$mode"
  clear_result="$(classify clear)"; log clear "$mode" 'Очистка списка CLI' "$(command_log_json "$clear_result" 1)"
  case "$clear_result" in unknown) TASK_WARNINGS=$((TASK_WARNINGS+1)); MODE_WARNINGS=$((MODE_WARNINGS+1)) ;; error) TASK_COMMAND_ERRORS=$((TASK_COMMAND_ERRORS+1)); MODE_COMMAND_ERRORS=$((MODE_COMMAND_ERRORS+1)) ;; esac
  set_active_phase verifying "$mode" 0 0 "Проверка очистки $mode"
  if ! parse_show "$mode"; then fail_mode "$mode" 'Команда очистки выполнена, но список CLI не удалось проверить' null "$before_count"; return; fi
  after_count="$CLI_COUNT"; removed=0
  [ "$before_count" = null ] || removed=$((before_count-after_count)); [ "$removed" -lt 0 ] && removed=0
  TASK_REMOVED=$((TASK_REMOVED+removed)); TASK_FAILED=$((TASK_FAILED+after_count))
  if [ "$after_count" -eq 0 ]; then state=cleared; result=success; message='Список CLI очищен'; else state=mismatch; result=partial; message="После очистки осталось записей: $after_count"; fi
  update_mode_result "$mode" "$state" "$result" null "$before_count" "$after_count" 0 0 0 "$removed" "$after_count" "$MODE_WARNINGS" "$MODE_COMMAND_ERRORS" "$message"
  log verify "$mode" "$message" "$(jq -cn --arg result "$result" --argjson cli_lines "$after_count" --argjson removed "$removed" --argjson failed "$after_count" '{result:$result,cli_lines:$cli_lines,removed:$removed,failed:$failed}')"
}

run_task() {
  TASK_TYPE="$1"; TASK_TRIGGER="$2"; TASK_JOB_ID="$3"
  [ -d "$LOCK_DIR" ] || exit 3
  [ "$(cat "$LOCK_DIR/job_id" 2>/dev/null)" = "$TASK_JOB_ID" ] || exit 3
  OWN_LOCK=true; printf '%s\n' "$$" > "$LOCK_DIR/pid" 2>/dev/null || true
  ensure_config && ensure_status && start_running || exit 2
  TASK_CONFIG="$(cat "$CONFIG_FILE")"
  TASK_ADDED=0; TASK_REMOVED=0; TASK_FAILED=0; TASK_MODE_ERRORS=0; TASK_WARNINGS=0; TASK_COMMAND_ERRORS=0
  log start '' 'Запуск фоновой задачи исключений' "$(jq -cn --arg type "$TASK_TYPE" --arg trigger "$TASK_TRIGGER" '{type:$type,trigger:$trigger}')"
  if [ "$TASK_TYPE" = clear ]; then
    clear_mode general; clear_mode selective
  else
    sync_mode general "$(printf '%s' "$TASK_CONFIG" | jq -r '.general_url')"
    sync_mode selective "$(printf '%s' "$TASK_CONFIG" | jq -r '.selective_url')"
  fi
  [ "$TASK_FAILED" -eq 0 ] && [ "$TASK_MODE_ERRORS" -eq 0 ] && task_result=success || task_result=partial
  finish_task "$task_result"
}

scheduled() {
  if ! ensure_config; then
    write_scheduler_state error "$(next_minute_at)" '' '' 'Не удалось прочитать настройки расписания' || true
    record_scheduler_event error error 'Ошибка scheduler: настройки расписания недоступны' '' '' "$(next_minute_at)" 'error|config' || true
    exit 2
  fi
  clock_hm="${PANEL_V2_SCHEDULER_NOW_HM:-$(date +%H:%M)}"
  current_hour="$(printf '%s' "${clock_hm%:*}" | sed 's/^0//')"; current_minute="$(printf '%s' "${clock_hm#*:}" | sed 's/^0//')"; [ -n "$current_hour" ] || current_hour=0; [ -n "$current_minute" ] || current_minute=0
  schedule="$(jq -r '.schedule' "$CONFIG_FILE")"; schedule_hour="${schedule%:*}"; schedule_minute="${schedule#*:}"; schedule_hour="$(printf '%s' "$schedule_hour" | sed 's/^0//')"; schedule_minute="$(printf '%s' "$schedule_minute" | sed 's/^0//')"; [ -n "$schedule_hour" ] || schedule_hour=0; [ -n "$schedule_minute" ] || schedule_minute=0
  current_total=$((current_hour*60+current_minute)); schedule_total=$((schedule_hour*60+schedule_minute)); today="$(date +%F)"; last="$(jq -r '.last_scheduled_date // ""' "$CONFIG_FILE")"
  if [ "$current_total" -lt "$schedule_total" ]; then
    next_attempt="${today}T${schedule}:00"
    if ! write_scheduler_state waiting_time "$next_attempt" "$schedule" "$last" 'Ожидание установленного времени'; then
      record_scheduler_event error error 'Ошибка scheduler: не удалось сохранить RAM-состояние' "$schedule" "$last" "$next_attempt" "error|heartbeat|$today|$schedule" || true
      exit 2
    fi
    exit 0
  fi
  if [ "$today" = "$last" ]; then
    next_attempt="$(tomorrow_at_schedule "$schedule")"
    if ! write_scheduler_state already_completed "$next_attempt" "$schedule" "$last" 'Плановый запуск сегодня уже выполнен'; then
      record_scheduler_event error error 'Ошибка scheduler: не удалось сохранить RAM-состояние' "$schedule" "$last" "$next_attempt" "error|heartbeat|$today|$schedule" || true
      exit 2
    fi
    # This is an expected minute-by-minute scheduler state, not an action. Keep
    # it in RAM for the status card, but do not add noise to the activity log.
    exit 0
  fi

  enqueue_result="$(enqueue_task sync scheduled)"; enqueue_rc=$?
  if [ "$enqueue_rc" -ne 0 ]; then
    next_attempt="$(next_minute_at)"
    write_scheduler_state error "$next_attempt" "$schedule" "$last" 'Scheduler не смог поставить задачу в очередь' || true
    record_scheduler_event error error 'Ошибка scheduler при постановке задачи в очередь' "$schedule" "$last" "$next_attempt" "error|enqueue|$today|$schedule|$enqueue_rc"
    exit "$enqueue_rc"
  fi
  accepted="$(printf '%s' "$enqueue_result" | jq -r '.accepted // false')"
  if [ "$accepted" = true ]; then
    if ! write_scheduler_state start_accepted '' "$schedule" "$today" 'Плановый запуск принят'; then
      record_scheduler_event error error 'Плановый запуск принят, но RAM-состояние scheduler не сохранено' "$schedule" "$today" '' "error|heartbeat|$today|$schedule" || true
    fi
    record_scheduler_event start_accepted success 'Плановый запуск принят' "$schedule" "$today" ''
  else
    active_job="$(printf '%s' "$enqueue_result" | jq -r '.job_id // "unknown"')"
    next_attempt="$(next_minute_at)"
    if ! write_scheduler_state deferred_busy "$next_attempt" "$schedule" "$last" 'Worker занят; повтор на следующей минуте'; then
      record_scheduler_event error error 'Ошибка scheduler: не удалось сохранить RAM-состояние' "$schedule" "$last" "$next_attempt" "error|heartbeat|$today|$schedule" || true
      exit 2
    fi
    record_scheduler_event deferred_busy warning 'Плановый запуск отложен: worker занят' "$schedule" "$last" "$next_attempt" "deferred_busy|$today|$schedule|$active_job"
  fi
  printf '%s\n' "$enqueue_result"
}

case "${1:-}" in
  status) ensure_config && reconcile_status && normalized_status ;;
  enqueue) case "${2:-}" in sync|clear) enqueue_task "$2" manual ;; *) exit 64 ;; esac ;;
  run) case "${2:-}" in sync|clear) run_task "$2" "${3:-manual}" "${4:-}" ;; *) exit 64 ;; esac ;;
  scheduled) scheduled ;;
  sync|clear) enqueue_task "$1" manual ;;
  *) printf 'Usage: %s {status|enqueue sync|enqueue clear|scheduled}\n' "$0" >&2; exit 64 ;;
esac
