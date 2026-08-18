#!/bin/sh
# Read-only discovery of the AdGuard VPN CLI interface on the router.
# It does not connect, disconnect, log in/out, update, change settings,
# modify exclusions, or write files.

PATH=/opt/bin:/opt/sbin:/opt/usr/bin:/opt/usr/sbin:/bin:/sbin:/usr/bin:/usr/sbin
export PATH

CLI='/opt/bin/adguardvpn-cli'

section() {
  printf '\n===== %s =====\n' "$1"
}

show_command() {
  printf '\n$ %s\n' "$*"
  "$@" 2>&1
  printf '[exit=%s]\n' "$?"
}

section 'CLI identity'
[ -x "$CLI" ] || {
  echo "ERROR: CLI is not executable: $CLI"
  exit 1
}
show_command "$CLI" --version

section 'Complete command surface'
show_command "$CLI" --help-all

section 'Read-only status and location output'
show_command "$CLI" status
show_command "$CLI" list-locations

section 'Exclusions command surface'
show_command "$CLI" site-exclusions -h
show_command "$CLI" site-exclusions mode

section 'Command-specific help'
show_command "$CLI" connect -h
show_command "$CLI" disconnect -h
show_command "$CLI" list-locations -h

section 'Completed'
echo 'No state-changing CLI command was called.'
echo 'Not called: login, logout, connect, disconnect, update, config set, site-exclusions add/remove/clear/mode <value>.'
