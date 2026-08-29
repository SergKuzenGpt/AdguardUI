#!/opt/bin/sh
# Read-only runtime audit for the AdGuard VPN Panel.
#
# This script must be run on the router over SSH. It does not install packages,
# edit files, change VPN state, change exclusion mode, or write favorites.

PATH=/opt/bin:/opt/sbin:/opt/usr/bin:/opt/usr/sbin:/bin:/sbin:/usr/bin:/usr/sbin
export PATH

section() {
  printf '\n===== %s =====\n' "$1"
}

show_command() {
  printf '\n$ %s\n' "$*"
  "$@" 2>&1
  printf '[exit=%s]\n' "$?"
}

show_file() {
  FILE="$1"
  if [ -f "$FILE" ]; then
    printf '\n--- BEGIN FILE %s ---\n' "$FILE"
    cat "$FILE"
    printf '\n--- END FILE %s ---\n' "$FILE"
  else
    printf '\n--- FILE %s: NOT FOUND ---\n' "$FILE"
  fi
}

show_file_meta() {
  FILE="$1"
  printf '\n$ ls -l %s\n' "$FILE"
  ls -l "$FILE" 2>&1
  printf '[exit=%s]\n' "$?"
  if [ -f "$FILE" ]; then
    printf '$ sha256sum %s\n' "$FILE"
    sha256sum "$FILE" 2>&1 || true
  fi
}

section 'Timestamp and environment'
date 2>&1
uname -a 2>&1
printf 'shell=%s\n' "$SHELL"
printf 'uid='
id 2>&1
printf 'PATH=%s\n' "$PATH"

section 'Available audit tools'
for tool in awk cat command grep ls pidof ps sed sha256sum tail wget; do
  printf '%-12s ' "$tool"
  command -v "$tool" 2>/dev/null || printf '%s\n' 'NOT FOUND'
done

section 'Panel files: metadata and exact contents'
for FILE in \
  /opt/share/www/cgi-bin/vpn.cgi \
  /opt/share/www/vpn-panel/index.html \
  /opt/share/www/vpn-panel/app.js
do
  show_file_meta "$FILE"
  show_file "$FILE"
done

section 'Lighttpd configuration and runtime'
show_file_meta /opt/etc/lighttpd/lighttpd.conf
if [ -f /opt/etc/lighttpd/lighttpd.conf ]; then
  echo '$ relevant lighttpd.conf directives'
  grep -E '^[[:space:]]*(server\.(bind|port|document-root)|server\.modules|include|cgi\.|auth\.)' \
    /opt/etc/lighttpd/lighttpd.conf 2>&1 || true
fi
for FILE in /opt/etc/lighttpd/conf.d/*; do
  [ -f "$FILE" ] || continue
  show_file_meta "$FILE"
  show_file "$FILE"
done
show_command /opt/sbin/lighttpd -tt -f /opt/etc/lighttpd/lighttpd.conf
show_command /opt/sbin/lighttpd -v

section 'Boot chain files and service state'
for FILE in \
  /opt/etc/init.d/rc.unslung \
  /opt/etc/init.d/S80lighttpd
do
  show_file_meta "$FILE"
  show_file "$FILE"
done

echo '$ ls -ld boot directories'
ls -ld /opt/etc /opt/etc/init.d /opt/etc/rc.d /opt/etc/rc.d/* 2>&1 || true
echo '$ process state'
pidof lighttpd 2>&1 || true
echo '$ listening sockets'
netstat -lntp 2>&1 || ss -lntp 2>&1 || true
ps 2>&1 || true

section 'CGI HTTP test handoff'
CGI_HOST='127.0.0.1'
CGI_PORT=''

if [ -f /opt/etc/lighttpd/lighttpd.conf ]; then
  CONFIG_BIND="$(sed -n 's/^[[:space:]]*server\.bind[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' /opt/etc/lighttpd/lighttpd.conf /opt/etc/lighttpd/conf.d/* 2>/dev/null | tail -n 1)"
  CONFIG_PORT="$(sed -n 's/^[[:space:]]*server\.port[[:space:]]*=[[:space:]]*\([0-9][0-9]*\).*/\1/p' /opt/etc/lighttpd/lighttpd.conf /opt/etc/lighttpd/conf.d/* 2>/dev/null | tail -n 1)"
  [ -n "$CONFIG_BIND" ] && CGI_HOST="$CONFIG_BIND"
  [ -n "$CONFIG_PORT" ] && CGI_PORT="$CONFIG_PORT"
fi

if [ -n "$CGI_PORT" ]; then
  printf 'CGI target: http://%s:%s/cgi-bin/vpn.cgi\n' "$CGI_HOST" "$CGI_PORT"
  echo 'HTTP requests are intentionally not executed on the router.'
  echo 'Run diagnostics/test-cgi-json.ps1 from a Windows computer on the same LAN.'
else
  echo 'Could not determine server.port; Windows CGI test requires explicit parameters.'
fi

section 'Completed'
echo 'This script performed read-only checks only.'
echo 'It did not invoke any CGI action, connect, disconnect, mode change, or favorites write action.'
