#!/opt/bin/sh
# Read-only probe for the Panel v2 locations normalizer.

set -u

PATH=/opt/bin:/opt/sbin:/opt/usr/bin:/opt/usr/sbin:/bin:/sbin:/usr/bin:/usr/sbin
export PATH
CLI=/opt/bin/adguardvpn-cli

strip_ansi() {
  awk '{ gsub(/\033\[[0-9;]*[[:alpha:]]/, ""); print }'
}

tmp="$(mktemp /tmp/adguard-vpn-locations-probe.XXXXXX)" || exit 1
trap 'rm -f "$tmp"' EXIT HUP INT TERM

echo '===== Panel v2 locations parser probe (read-only) ====='
echo '$ jq --version'
jq --version 2>&1
echo '[exit='$?']'
echo

echo '$ adguardvpn-cli list-locations | strip_ansi'
"$CLI" list-locations 2>&1 | strip_ansi > "$tmp"
cli_rc=$?
sed -n '1,6p' "$tmp"
echo '[exit='$cli_rc']'
echo

for name in 'capture-basic' 'capture-posix' 'split-fields'; do
  case "$name" in
    capture-basic)
      filter='split("\n") | map(try capture("^(?<iso>[A-Z]{2}) {2,}(?<country>.+?) {2,}(?<city>.+?) {2,}(?<ping>[0-9]+) *$") catch empty) | .[0:3]'
      ;;
    capture-posix)
      filter='split("\n") | map(try capture("^(?<iso>[^[:space:]]+)[[:space:]]{2,}(?<country>.*?)[[:space:]]{2,}(?<city>.*?)[[:space:]]{2,}(?<ping>[^[:space:]]+)([[:space:]]+.*)?$") catch empty) | .[0:3]'
      ;;
    split-fields)
      filter='split("\n") | map(select(test("^[A-Z]{2}  ")) | split("  ") | map(select(length > 0))) | .[0:3]'
      ;;
  esac
  echo '$ jq -Rsc <'"$name"'>'
  jq -Rsc "$filter" < "$tmp" 2>&1
  echo '[exit='$?']'
  echo
done
