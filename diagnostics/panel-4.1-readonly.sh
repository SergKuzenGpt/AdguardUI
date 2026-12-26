#!/opt/bin/sh
# Read-only. No tokens, CLI profiles, LAN addresses or user settings in output.
PATH=/opt/bin:/opt/sbin:/bin:/sbin:/usr/bin:/usr/sbin
export PATH
for name in sh jq gunzip curl base64 cmp sync df; do
  command -v "$name" || echo "missing: $name"
done
uname -m
dd if=/opt/bin/busybox bs=6 count=1 2>/dev/null | /opt/bin/base64
if [ -x /opt/var/adguard-vpn-panel/panel-verify ]; then /opt/var/adguard-vpn-panel/panel-verify arch; fi
curl -q --version | head -n 1
jq --version
df -Pk /opt
for p in ca-certificates ca-bundle; do opkg list-installed "$p"; done
for file in /opt/etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/ca-certificates.crt; do
  [ ! -s "$file" ] || echo "CA: $file"
done
/opt/etc/init.d/S20adguard-vpn-panel-crond status
/opt/bin/busybox crontab -c /opt/var/spool/cron/crontabs -l | grep -F '# adguard-vpn-panel-snapshot'
for url in https://api.github.com/repos/SergKuzenGpt/AdguardUI https://api.github.com/repos/SergKuzenGpt/AdguardUI/releases/latest https://github.com/SergKuzenGpt/AdguardUI/releases/latest/download/panel.sig; do
  curl -q -sSL --proto '=https' --proto-redir '=https' --max-time 20 -o /dev/null -w "$url HTTP %{http_code}\n" "$url"
done
file=/opt/share/www/vpn-panel/version-history.json
[ ! -r "$file" ] || jq -r .current_version "$file"
for name in pending status; do
  file=/opt/var/adguard-vpn-panel/self-update/$name
  if [ -f "$file" ]; then printf '%s: ' "$name"; head -c 64 "$file"; fi
done
exit 0
