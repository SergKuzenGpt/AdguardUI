#!/opt/bin/sh
# Read-only verification after Panel v2.4.2 deployment. Prints counts and exact
# set equality without disclosing domains or changing either CLI list.
PATH=/opt/bin:/opt/sbin:/bin:/sbin:/usr/bin:/usr/sbin
export PATH
export HOME=/opt/home/admin
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_CACHE_HOME="$HOME/.cache"

STATE=/opt/var/adguard-vpn-panel-v2/exclusions/state.json
CLI="$(command -v adguardvpn-cli 2>/dev/null)"
URL_HELPER=/opt/share/www/cgi-bin/exclusions-url.sh
OUTPUT_HELPER=/opt/share/www/cgi-bin/cli-output.sh
for required in "$STATE" "$URL_HELPER" "$OUTPUT_HELPER"; do
  [ -r "$required" ] || { printf 'unavailable: %s\n' "$required"; exit 1; }
done
[ -n "$CLI" ] && [ -x "$CLI" ] || { printf 'unavailable: adguardvpn-cli on PATH\n'; exit 1; }
. "$URL_HELPER"
. "$OUTPUT_HELPER"

for mode in general selective; do
  printf '===== %s =====\n' "$mode"
  url="$(jq -r --arg mode "$mode" '.[$mode + "_url"] // ""' "$STATE")"
  [ -n "$url" ] || { printf 'source URL is empty; skipped\n'; continue; }
  download_url="$(exclusions_source_download_url "$url" "$(date +%s)")"
  source_raw="$(curl --fail --location --silent --show-error --connect-timeout 10 --max-time 60 --max-filesize 3145728 "$download_url")"
  source_rc=$?
  if [ "$source_rc" -ne 0 ]; then printf 'source download exit=%s\n' "$source_rc"; continue; fi
  source_list="$(printf '%s\n' "$source_raw" | sed 's/\r$//' | awk '$0 !~ /^[[:space:]]*$/ && $0 !~ /^[[:space:]]*#/' | sort -u)"
  cli_raw="$("$CLI" site-exclusions show --for-mode "$mode" 2>&1)"
  cli_rc=$?
  if [ "$cli_rc" -ne 0 ]; then printf 'CLI show exit=%s\n' "$cli_rc"; continue; fi
  case "$mode" in general) expected='Exclusions for GENERAL mode:' ;; selective) expected='Exclusions for SELECTIVE mode:' ;; esac
  cli_list="$(printf '%s\n' "$cli_raw" | cli_payload | awk -v expected="$expected" '
    BEGIN { headers=0; bad=0 }
    {
      line=$0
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
  ')"
  parse_rc=$?
  if [ "$parse_rc" -ne 0 ]; then printf 'CLI show parse exit=%s\n' "$parse_rc"; continue; fi
  cli_list="$(printf '%s\n' "$cli_list" | awk 'NF' | sort -u)"
  source_count="$(printf '%s\n' "$source_list" | awk 'NF { n++ } END { print n+0 }')"
  cli_count="$(printf '%s\n' "$cli_list" | awk 'NF { n++ } END { print n+0 }')"
  if [ "$source_list" = "$cli_list" ]; then match=yes; else match=no; fi
  printf 'source=%s cli=%s exact_match=%s\n' "$source_count" "$cli_count" "$match"
done
