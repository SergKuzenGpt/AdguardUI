[CmdletBinding()]
param(
  [string]$RouterHost,
  [ValidateRange(1,65535)][int]$SshPort = 1992,
  [ValidatePattern('^[a-zA-Z0-9_][a-zA-Z0-9_-]*$')][string]$RouterUser = 'admin'
)
$ErrorActionPreference = 'Stop'
if (!$RouterHost) { $RouterHost = Read-Host 'Router IPv4' }
if ($RouterHost -notmatch '^[0-9]{1,3}(\.[0-9]{1,3}){3}$' -or
    !([ipaddress]::TryParse($RouterHost, [ref]([ipaddress]$null)))) { throw 'Invalid IPv4' }
. (Join-Path $PSScriptRoot '../v4/router-shell.ps1')
$scriptText = @'
PATH=/opt/bin:/opt/sbin:/opt/usr/bin:/opt/usr/sbin:/bin:/sbin:/usr/bin:/usr/sbin
export PATH
s=/opt/var/adguard-vpn-panel
if [ ! -d "$s" ] && [ -d "$s-v2" ]; then s="$s-v2"; fi
l=$s/cli-update.lock
c=/opt/share/www/cgi-bin
echo BEGIN-UPDATE-AUDIT
echo "state $s"
date +%s
awk '{print "uptime_seconds",$1}' /proc/uptime
df -k /opt /tmp
old=/opt/var/adguard-vpn-panel-v2
if [ -L "$old" ]; then echo legacy_link_present
elif [ -e "$old" ]; then echo legacy_path_present
else echo legacy_path_absent; fi
for item in settings.json favorites.json exclusions/state.json status-cache.json; do
  printf '%s ' "$item"
  if [ ! -f "$s/$item" ]; then echo absent; continue; fi
  jq -ce --arg item "$item" '
    if $item=="favorites.json" then
      select(type=="array" and all(.[];type=="string")) | {count:length}
    elif $item=="settings.json" then
      select((.desktop|type)=="object" and (.mobile|type)=="object") | "valid"
    elif $item=="status-cache.json" then
      select((.connected|type)=="boolean") | {cached_connected:.connected}
    else objects | "valid" end' "$s/$item" 2>/dev/null || echo invalid_or_unreadable
done
case "$(cat "$s/vpn-intent" 2>/dev/null)" in
  active|disabled|suspended) echo intent_valid;;
  *) echo intent_absent_or_invalid;;
esac
for f in /tmp/adguard-panel-rollback.*/panel.tgz; do
  [ ! -f "$f" ] || echo panel_rollback_present
done
df -i /opt /tmp 2>/dev/null || echo inode_counts_unavailable
for f in "$c/vpn.cgi" "$c/cli-update.sh" /opt/share/www/vpn-panel/app.js; do
  [ -f "$f" ] && wc -c "$f"
done
grep -o 'app.js?v=[0-9.]*' /opt/share/www/vpn-panel/index.html | head -1
cli=$(command -v adguardvpn-cli)
if [ -n "$cli" ]; then
  readlink -f "$cli"
  wc -c < "$cli" | awk '{print "cli_bytes",$1,"minimum_available_KiB_per_volume",2*int(($1+1023)/1024)+4096}'
  df -k "$(dirname "$(readlink -f "$cli")")"
  timeout 5 "$cli" --version 2>/dev/null | grep -oE '[0-9]+(\.[0-9]+)+' | head -1
fi
for name in status notice; do
  f=$s/cli-update-$name.json
  echo "$name"
  if [ -f "$f" ]; then
    ls -ln "$f"
    jq -ce 'objects | {job_id,phase,result,old_version,new_version,target_version,version,observed_at} |
      with_entries(select(.value != null))' "$f" 2>/dev/null || echo unreadable_or_invalid
  else echo absent; fi
done
for d in "$l" /tmp/adguard-vpn-panel.lock /tmp/adguard-vpn-panel-v2.lock "$s/exclusions/lock" /tmp/adguard-vpn-panel-cli-rollback; do
  if [ -d "$d" ]; then echo "present $d"; else echo "absent $d"; fi
done
if [ -d "$l" ]; then
  for k in job_id created pid; do
    printf '%s=' "$k"
    head -c 48 "$l/$k" 2>/dev/null | tr -cd '0-9-'
    echo
  done
  p=$(head -c 16 "$l/pid" 2>/dev/null)
  id=$(head -c 48 "$l/job_id" 2>/dev/null)
  case "$p" in ''|*[!0-9]*) echo invalid_pid;;
    *) if [ -r "/proc/$p/cmdline" ]; then
         tr '\000' '\n' < "/proc/$p/cmdline" | awk -v id="$id" '
           $0=="/opt/share/www/cgi-bin/cli-update.sh"{w=1}
           $0==id && id!=""{j=1}
           END{print "worker_path_match",w+0,"job_match",j+0}'
       else echo process_absent_or_unreadable; fi;;
  esac
fi
echo sizes_KiB
for d in "$s" "$s-backups" "$s/cli-update-backups" "$s/cli-update-raw"; do
  if [ -d "$d" ]; then du -sk "$d"; else echo "absent $d"; fi
done
for f in "$s"/cli-update-backups/*.tgz "$s"/cli-update-raw/*/*/backup.stderr; do
  [ -f "$f" ] && ls -ln "$f"
done
for group in cli activity; do
  du -k "$s"/"$group"-*.jsonl 2>/dev/null | awk -v g="$group" '{n+=$1} END{print g,NR,n+0}'
done
h=$(sed -n 's/^export HOME=//p' "$c/vpn.cgi" | head -1)
case "$h" in
  /opt/*)
    profile="$h/.local/share/adguardvpn-cli"
    if [ -d "$profile" ]; then
      du -sk "$profile" | awk '{print "profile",$1}'
      du -k "$profile"/app.log* "$profile"/tunnel.log* 2>/dev/null | awk '{n+=$1} END{print "cli_logs",NR,n+0}'
    else echo profile_missing; fi;;
  *) echo profile_unknown;;
esac
echo END-UPDATE-AUDIT
'@
$result = Invoke-RouterSingleSessionScript -RouterHost $RouterHost -RouterUser $RouterUser -SshPort $SshPort -RemoteScript $scriptText
$inside = $done = $false
foreach ($line in $result.Output) {
  if ($line.Trim() -eq 'BEGIN-UPDATE-AUDIT') { $inside = $true }
  if ($inside) { Write-Output $line }
  if ($line.Trim() -eq 'END-UPDATE-AUDIT') { $done = $true; break }
}
if (!$done -or $result.ExitCode -ne 0) { throw 'Incomplete audit. Check SSH connection, port and Entware shell.' }
