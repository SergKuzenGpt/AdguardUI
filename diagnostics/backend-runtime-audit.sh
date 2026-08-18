#!/bin/sh
# Read-only capability audit for the new AdGuard VPN Panel backend.
# Does not install packages, change files, restart services, or call VPN actions.

PATH=/opt/bin:/opt/sbin:/opt/usr/bin:/opt/usr/sbin:/bin:/sbin:/usr/bin:/usr/sbin
export PATH

section() {
  printf '\n===== %s =====\n' "$1"
}

section 'Runtime identity'
date 2>&1
busybox 2>&1 | sed -n '1p'

section 'Backend capabilities already available'
for tool in jq timeout flock awk sed grep tr head tail dd mktemp setsid start-stop-daemon logger sha256sum base64; do
  printf '%-20s ' "$tool"
  command -v "$tool" 2>/dev/null || printf '%s\n' 'NOT FOUND'
done

section 'BusyBox applets relevant to a fallback'
if command -v busybox >/dev/null 2>&1; then
  busybox --list 2>/dev/null | grep -E '^(timeout|flock|setsid|start-stop-daemon|mktemp|base64|sha256sum)$' || true
fi

section 'Installed Entware packages relevant to backend'
if command -v opkg >/dev/null 2>&1; then
  opkg list-installed 2>&1 | grep -E '^(jq|coreutils|util-linux|busybox|gawk|mawk|lua|python3|lighttpd)' || true
else
  echo 'opkg: NOT FOUND'
fi

section 'Available Entware packages from local package lists'
if command -v opkg >/dev/null 2>&1; then
  opkg list 2>&1 | grep -E '^(jq|coreutils-timeout|util-linux-flock|busybox|gawk|mawk|lua5|python3)' || true
else
  echo 'opkg: NOT FOUND'
fi

section 'Process and temporary-storage limits'
ulimit -a 2>&1
df -h /opt /tmp 2>&1

section 'Completed'
echo 'No package was installed and no router state was changed.'
