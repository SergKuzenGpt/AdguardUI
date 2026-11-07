#!/opt/bin/sh
# Shared, read-only normalization of AdGuard VPN CLI output. Keep raw output
# files unchanged for diagnostics; only the command parsers use this filter.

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
