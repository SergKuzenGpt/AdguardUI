#!/opt/bin/sh
# Read-only comparison of direct adguardvpn-cli calls and Panel v2 runner prerequisites.

PATH=/opt/bin:/opt/sbin:/opt/usr/bin:/opt/usr/sbin:/bin:/sbin:/usr/bin:/usr/sbin
export PATH
export HOME=/opt/home/admin
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_CACHE_HOME="$HOME/.cache"

CLI=/opt/bin/adguardvpn-cli

run() {
  title="$1"
  shift
  echo "===== $title ====="
  "$@"
  rc=$?
  echo "[exit=$rc]"
  echo
}

echo '===== Runner environment ====='
id
printf 'HOME=%s\nXDG_CONFIG_HOME=%s\n' "$HOME" "$XDG_CONFIG_HOME"
ls -ld /opt/home /opt/home/admin "$XDG_CONFIG_HOME" 2>&1 || true
command -v timeout
timeout --version 2>&1 | sed -n '1p'
ls -l "$CLI" /opt/bin/timeout 2>&1
echo

run 'Direct CLI status' "$CLI" status
run 'Timeout CLI status' timeout --signal=TERM --kill-after=2s 35 "$CLI" status
run 'Direct exclusion mode' "$CLI" site-exclusions mode
run 'Timeout exclusion mode' timeout --signal=TERM --kill-after=2s 35 "$CLI" site-exclusions mode
