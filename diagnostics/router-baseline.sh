#!/bin/sh
# Read-only baseline diagnostics for the AdGuard VPN Panel project.
# Does not install packages, edit configuration, restart services, or change VPN state.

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

section 'Timestamp and system'
date 2>&1
uname -a 2>&1
busybox 2>&1 | sed -n '1p'

section 'Resources'
df -h /opt /tmp 2>&1
free 2>&1 || true
ulimit -a 2>&1

section 'Available tools'
for tool in jq timeout flock logger sha256sum awk sed grep logread dmesg ps pidof wget; do
  printf '%-12s ' "$tool"
  command -v "$tool" 2>/dev/null || printf '%s\n' 'NOT FOUND'
done

section 'Entware packages'
if command -v opkg >/dev/null 2>&1; then
  opkg list-installed 2>&1 | grep -E '^(lighttpd|jq|coreutils|busybox)' || true
else
  echo 'opkg: NOT FOUND'
fi

section 'AdGuard VPN CLI'
if [ -x /opt/bin/adguardvpn-cli ]; then
  show_command /opt/bin/adguardvpn-cli --version
  show_command /opt/bin/adguardvpn-cli status
  show_command /opt/bin/adguardvpn-cli site-exclusions mode
  printf '\n$ /opt/bin/adguardvpn-cli list-locations | sed -n 1,25p\n'
  /opt/bin/adguardvpn-cli list-locations 2>&1 | sed -n '1,25p'
  printf '[pipeline exit may reflect sed rather than adguardvpn-cli]\n'
else
  echo '/opt/bin/adguardvpn-cli: NOT FOUND OR NOT EXECUTABLE'
fi

section 'Lighttpd and authentication capability'
show_command /opt/sbin/lighttpd -v
if [ -f /opt/etc/lighttpd/lighttpd.conf ]; then
  show_command /opt/sbin/lighttpd -tt -f /opt/etc/lighttpd/lighttpd.conf
  echo '$ grep relevant directives from lighttpd.conf'
  grep -E '^[[:space:]]*(server\.(bind|port|document-root)|server\.modules|cgi\.assign|auth\.)' /opt/etc/lighttpd/lighttpd.conf 2>&1 || true
else
  echo '/opt/etc/lighttpd/lighttpd.conf: NOT FOUND'
fi
find /opt/lib -type f -iname '*auth*.so' 2>/dev/null || true

section 'Panel files and service state'
ls -ld /opt/share/www /opt/share/www/cgi-bin /opt/share/www/vpn-panel /opt/var 2>&1
ls -l /opt/share/www/cgi-bin/vpn.cgi /opt/var/vpn-panel-favorites.json 2>&1
ls -l /opt/etc/init.d/S80lighttpd /opt/etc/init.d/rc.unslung 2>&1
if [ -x /opt/etc/init.d/S80lighttpd ]; then
  show_command /opt/etc/init.d/S80lighttpd status
fi
pidof lighttpd 2>&1 || true

section 'Recent system log'
if command -v logread >/dev/null 2>&1; then
  logread 2>&1 | tail -n 80
else
  echo 'logread: NOT FOUND'
fi

section 'Completed'
echo 'No configuration or service state was changed by this script.'
