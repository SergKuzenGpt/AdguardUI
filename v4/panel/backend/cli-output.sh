#!/opt/bin/sh
# Shared, read-only normalization of AdGuard VPN CLI output. Keep raw output
# files unchanged for diagnostics; only the command parsers use this filter.

# Only compare complete numeric releases. A suffix or an unknown format must
# never be treated as confirmation that a requested version was installed.
cli_version_reached() {
  awk -v have="$1" -v want="$2" 'BEGIN {
    if (have !~ /^[0-9]+\.[0-9]+\.[0-9]+$/ || want !~ /^[0-9]+\.[0-9]+\.[0-9]+$/) exit 1
    split(have,a,"[.]"); split(want,b,"[.]")
    for (i=1;i<=3;i++) if (a[i]+0 != b[i]+0) exit (a[i]+0 < b[i]+0)
    exit 0
  }'
}

# Bound the two families of daily JSONL files. Trim the inactive day by
# timestamp, and compact the active file only when it exceeds its byte budget.
panel_prune_logs() (
  dir=$1
  now=$(date +%s) || exit 0
  today=$(date +%F) || exit 0
  umask 077
  for log in "$dir"/activity-????-??-??.jsonl "$dir"/cli-????-??-??.jsonl; do
    [ -f "$log" ] && [ ! -L "$log" ] || continue
    day=${log##*/}; day=${day#*-}; day=${day%.jsonl}
    case "$day" in *[!0-9-]*) continue;; esac
    size=$(wc -c < "$log") || continue
    if [ "$day" = "$today" ] && [ "$size" -le 524288 ]; then continue; fi
    # Avoid rewriting yesterday's file on every request.
    if [ "$size" -le 524288 ]; then
      first=$(head -n 1 "$log" | sed -n 's/.*"timestamp_ms":[ ]*\([0-9]*\).*/\1/p')
      case "$first" in ''|*[!0-9]*) ;; ?????????????) [ "${first%???}" -lt "$((now - 86400))" ] || continue;; esac
    fi
    part=$(mktemp "$dir/.journal.XXXXXX") || continue
    if tail -c 393216 "$log" > "$part" &&
       awk -v cutoff="$((now - 86400))000" -v size="$size" '
         NR==1 && size>393216 {next}
         match($0,/"timestamp_ms":[ ]*[0-9]+/) {
           t=substr($0,RSTART,RLENGTH); sub(/^.*:/,"",t)
           if (t+0 >= cutoff+0) print
         }' "$part" > "$part.trim" &&
       [ "$(wc -c < "$log")" = "$size" ]; then
      if [ -s "$part.trim" ]; then mv -f "$part.trim" "$log" || true
      else rm -f "$log" || true; fi
    fi
    rm -f "$part" "$part.trim"
  done
  exit 0
)

cli_payload() {
  awk '
    function clean(value) {
      sub(/\r$/, "", value)
      gsub(/\033\[[0-9;]*[[:alpha:]]/, "", value)
      return value
    }
    function notice(value) {
      return value ~ /^> AdGuard VPN v[0-9][^ ]* is now available$/
    }
    function instruction(value, prefix, suffix, path, invalid) {
      prefix="You can update to the latest version by running `"
      suffix="adguardvpn-cli update`"
      if (substr(value, 1, length(prefix)) != prefix) return 0
      value=substr(value, length(prefix) + 1)
      if (length(value) < length(suffix) || substr(value, length(value) - length(suffix) + 1) != suffix) return 0
      path=substr(value, 1, length(value) - length(suffix))
      if (path == "") return 1
      if (substr(path, 1, 1) != "/" || substr(path, length(path), 1) != "/") return 0
      invalid=path
      gsub(/[a-zA-Z0-9_.-]/, "", invalid)
      gsub("/", "", invalid)
      return invalid == ""
    }
    {
      line=clean($0)
      if (pending) {
        if (instruction(line)) { pending=0; next }
        print held
        pending=0
      }
      if (notice(line)) { held=line; pending=1; next }
      print line
    }
    END { if (pending) print held }
  '
}

cli_update_notice_version() {
  awk '
    function instruction(value, prefix, suffix, path, invalid) {
      prefix="You can update to the latest version by running `"
      suffix="adguardvpn-cli update`"
      if (substr(value, 1, length(prefix)) != prefix) return 0
      value=substr(value, length(prefix) + 1)
      if (length(value) < length(suffix) || substr(value, length(value) - length(suffix) + 1) != suffix) return 0
      path=substr(value, 1, length(value) - length(suffix))
      if (path == "") return 1
      if (substr(path, 1, 1) != "/" || substr(path, length(path), 1) != "/") return 0
      invalid=path
      gsub(/[a-zA-Z0-9_.-]/, "", invalid)
      gsub("/", "", invalid)
      return invalid == ""
    }
    {
      line=$0
      sub(/\r$/, "", line)
      gsub(/\033\[[0-9;]*[[:alpha:]]/, "", line)
      if (pending && instruction(line)) {
        version=held
        sub(/^> AdGuard VPN v/, "", version)
        sub(/ is now available$/, "", version)
      }
      pending=(line ~ /^> AdGuard VPN v[0-9][^ ]* is now available$/)
      if (pending) held=line
    }
    END { if (version != "") print version }
  '
}

cli_notice_record() (
  notice_file="$1"; stdout_file="$2"; stderr_file="$3"
  version="$( { cat "$stdout_file" 2>/dev/null; printf '\n'; cat "$stderr_file" 2>/dev/null; } | cli_update_notice_version | sed -n '1p')"
  [ -n "$version" ] || exit 0
  umask 077
  mkdir -p "$(dirname "$notice_file")" || exit 1
  notice_temp="$(mktemp "$(dirname "$notice_file")/.cli-update-notice.XXXXXX")" || exit 1
  observed="$(date +%s 2>/dev/null || printf 0)"
  case "$observed" in ''|*[!0-9]*) observed=0 ;; esac
  jq -cn --arg version "$version" --argjson observed_at "$((observed * 1000))" '{version:$version,observed_at:$observed_at}' > "$notice_temp" && mv -f "$notice_temp" "$notice_file"
  result=$?
  [ "$result" -eq 0 ] || rm -f "$notice_temp"
  exit "$result"
)
