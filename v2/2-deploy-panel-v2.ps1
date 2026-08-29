[CmdletBinding()]
param(
  [string]$RouterHost = '192.168.7.7',
  [int]$SshPort = 1992,
  [string]$RouterUser = 'admin'
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$RouterUser = $RouterUser.Trim()
if ($RouterUser -notmatch '^[A-Za-z0-9_-]+$') { throw 'RouterUser may contain only letters, numbers, underscores, and hyphens.' }
. (Join-Path $PSScriptRoot 'router-shell.ps1')
$routerShell = Get-RouterEntwareShell -RouterHost $RouterHost -SshPort $SshPort -RouterUser $RouterUser
Write-Host "SSH shell: $($routerShell.Description)"
$cliHome = if ($RouterUser -eq 'root') { '/opt/root' } else { "/opt/home/$RouterUser" }
$sourceFiles = [ordered]@{
  'cgi/adguard-vpn-api-v2.cgi' = Join-Path $root 'panel/cgi/adguard-vpn-api.cgi'
  'backend/exclusions-sync.sh' = Join-Path $root 'panel/backend/exclusions-sync.sh'
  'backend/exclusions-url.sh'  = Join-Path $root 'panel/backend/exclusions-url.sh'
  'web/index.html'             = Join-Path $root 'panel/web/index.html'
  'web/app.js'                 = Join-Path $root 'panel/web/app.js'
  'web/style.css'              = Join-Path $root 'panel/web/style.css'
}

foreach ($file in $sourceFiles.Values) {
  if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing source file: $file" }
}

$bash = Get-Command bash -ErrorAction SilentlyContinue
$bashPath = if ($bash) { $bash.Source } elseif (Test-Path -LiteralPath 'C:\Program Files\Git\bin\bash.exe') { 'C:\Program Files\Git\bin\bash.exe' } else { $null }
$cgiSource = [IO.File]::ReadAllText($sourceFiles['cgi/adguard-vpn-api-v2.cgi']).Replace("`r`n", "`n").Replace("`r", "`n")
$workerSource = [IO.File]::ReadAllText($sourceFiles['backend/exclusions-sync.sh']).Replace("`r`n", "`n").Replace("`r", "`n")
$urlHelperSource = [IO.File]::ReadAllText($sourceFiles['backend/exclusions-url.sh']).Replace("`r`n", "`n").Replace("`r", "`n")
if ($bashPath) {
  $cgiSource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local CGI syntax check failed.' }
  $workerSource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local exclusions worker syntax check failed.' }
  $urlHelperSource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local exclusions URL helper syntax check failed.' }
}

$remote = [System.Collections.Generic.List[string]]::new()
$remote.Add('#!/opt/bin/sh')
$remote.Add('set -eu')
$remote.Add('PATH=/opt/bin:/opt/sbin:/bin:/sbin:/usr/bin:/usr/sbin')
$remote.Add('STAGE="$(mktemp -d /tmp/adguard-vpn-panel-v2.XXXXXX)"')
$remote.Add('BACKUP_DIR=/opt/var/adguard-vpn-panel-v2-backups')
$remote.Add('WEB_DIR=/opt/share/www/vpn-panel')
$remote.Add('CGI_FILE=/opt/share/www/cgi-bin/vpn.cgi')
$remote.Add('WORKER_FILE=/opt/share/www/cgi-bin/exclusions-sync.sh')
$remote.Add('URL_HELPER_FILE=/opt/share/www/cgi-bin/exclusions-url.sh')
$remote.Add('CRON_INIT=/opt/etc/init.d/S20adguard-vpn-panel-crond')
$remote.Add('CRON_DIR=/opt/var/spool/cron/crontabs')
$remote.Add("CRON_BLOCK_BEGIN='# BEGIN adguard-vpn-panel-v2-exclusions'")
$remote.Add("CRON_BLOCK_END='# END adguard-vpn-panel-v2-exclusions'")
$remote.Add("CRON_JOB='* * * * * /opt/share/www/cgi-bin/exclusions-sync.sh scheduled >/dev/null 2>&1 # adguard-vpn-panel-v2-exclusions'")
$remote.Add('cleanup() { rm -rf "$STAGE"; }')
$remote.Add('trap cleanup EXIT HUP INT TERM')
$remote.Add('command -v jq >/dev/null 2>&1')
$remote.Add('command -v timeout >/dev/null 2>&1')
$remote.Add('command -v curl >/dev/null 2>&1')
$remote.Add('[ -x /opt/bin/adguardvpn-cli ]')
$remote.Add('[ -x /opt/bin/sh ] || { echo "ERROR: /opt/bin/sh is unavailable; run 1-prepare-panel-v2.cmd first." >&2; exit 8; }')
$remote.Add('grep -R "cgi.assign" /opt/etc/lighttpd >/dev/null 2>&1')
$remote.Add('[ -x "$CRON_INIT" ] || { echo "ERROR: managed scheduler is not prepared; run 1-prepare-panel-v2.cmd first." >&2; exit 8; }')
$remote.Add('"$CRON_INIT" status >/dev/null 2>&1 || { echo "ERROR: managed scheduler is not running; run 1-prepare-panel-v2.cmd first." >&2; "$CRON_INIT" status >&2 || true; exit 8; }')
$remote.Add('CRON_CONTENT="$(/opt/bin/busybox crontab -c "$CRON_DIR" -l 2>/dev/null)" || { echo "ERROR: panel scheduler crontab is unreadable; run 1-prepare-panel-v2.cmd first." >&2; exit 8; }')
$remote.Add('[ "$(printf "%s\n" "$CRON_CONTENT" | sed -n "1p")" = "$CRON_BLOCK_BEGIN" ] && [ "$(printf "%s\n" "$CRON_CONTENT" | sed -n "2p")" = "SHELL=/opt/bin/sh" ] && [ "$(printf "%s\n" "$CRON_CONTENT" | sed -n "3p")" = "$CRON_JOB" ] && [ "$(printf "%s\n" "$CRON_CONTENT" | sed -n "4p")" = "SHELL=/bin/sh" ] && [ "$(printf "%s\n" "$CRON_CONTENT" | sed -n "5p")" = "$CRON_BLOCK_END" ] && [ "$(printf "%s\n" "$CRON_CONTENT" | grep -Fxc "$CRON_BLOCK_BEGIN")" -eq 1 ] && [ "$(printf "%s\n" "$CRON_CONTENT" | grep -Fxc "$CRON_BLOCK_END")" -eq 1 ] && [ "$(printf "%s\n" "$CRON_CONTENT" | grep -Fc "# adguard-vpn-panel-v2-exclusions")" -eq 1 ] || { echo "ERROR: panel scheduler shell block is missing, damaged, or duplicated; run 1-prepare-panel-v2.cmd first." >&2; exit 8; }')

foreach ($item in $sourceFiles.GetEnumerator()) {
  if ($item.Key -eq 'cgi/adguard-vpn-api-v2.cgi') {
    $homePattern = '(?m)^export HOME=[^\r\n]*\r?$'
    if (-not [regex]::IsMatch($cgiSource, $homePattern)) { throw 'Could not find the CLI home directory in the v2 CGI.' }
    $cgiPrepared = [regex]::Replace($cgiSource, $homePattern, "export HOME=$cliHome")
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($cgiPrepared)
  } elseif ($item.Key -eq 'backend/exclusions-sync.sh') {
    $homePattern = '(?m)^HOME=[^\r\n]*\r?$'
    if (-not [regex]::IsMatch($workerSource, $homePattern)) { throw 'Could not find the CLI home directory in the exclusions worker.' }
    $workerPrepared = [regex]::Replace($workerSource, $homePattern, "HOME=$cliHome")
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($workerPrepared)
  } elseif ($item.Key -eq 'backend/exclusions-url.sh') {
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($urlHelperSource)
  } else {
    $bytes = [IO.File]::ReadAllBytes($item.Value)
  }
  $encoded = [Convert]::ToBase64String($bytes)
  $remote.Add("mkdir -p `"`$STAGE/$(Split-Path $item.Key -Parent)`"")
  $remote.Add("base64 -d > `"`$STAGE/$($item.Key)`" <<'PANEL_V2_FILE'")
  $remote.Add($encoded)
  $remote.Add('PANEL_V2_FILE')
}

$remote.Add('sh -n "$STAGE/cgi/adguard-vpn-api-v2.cgi"')
$remote.Add('sh -n "$STAGE/backend/exclusions-sync.sh"')
$remote.Add('sh -n "$STAGE/backend/exclusions-url.sh"')
$remote.Add('jq -e . >/dev/null <<EOF')
$remote.Add('{"check":"panel-v2"}')
$remote.Add('EOF')
$remote.Add('mkdir -p "$BACKUP_DIR"')
$remote.Add('STAMP="$(date +%Y%m%d-%H%M%S)"')
$remote.Add('([ -d "$WEB_DIR" ] || [ -f "$CGI_FILE" ] || [ -f "$WORKER_FILE" ] || [ -f "$URL_HELPER_FILE" ]) && tar -czf "$BACKUP_DIR/panel-v2-$STAMP.tgz" "$WEB_DIR" "$CGI_FILE" "$WORKER_FILE" "$URL_HELPER_FILE" 2>/dev/null || true')
$remote.Add('mkdir -p "$WEB_DIR/assets" "$(dirname "$CGI_FILE")"')
$remote.Add('cp "$STAGE/web/index.html" "$WEB_DIR/index.html"')
$remote.Add('cp "$STAGE/web/app.js" "$WEB_DIR/app.js"')
$remote.Add('cp "$STAGE/web/style.css" "$WEB_DIR/style.css"')
$remote.Add('cp "$STAGE/backend/exclusions-url.sh" "$URL_HELPER_FILE"')
$remote.Add('cp "$STAGE/cgi/adguard-vpn-api-v2.cgi" "$CGI_FILE"')
$remote.Add('cp "$STAGE/backend/exclusions-sync.sh" "$WORKER_FILE"')
$remote.Add('chmod 755 "$WEB_DIR" "$CGI_FILE"')
$remote.Add('chmod 755 "$WORKER_FILE"')
$remote.Add('chmod 644 "$URL_HELPER_FILE" "$WEB_DIR/index.html" "$WEB_DIR/app.js" "$WEB_DIR/style.css"')
$remote.Add('ls -1t "$BACKUP_DIR"/panel-v2-*.tgz 2>/dev/null | sed -n "1p" || true')
$remote.Add("echo '__ADGUARD_VPN_PANEL_V2_DEPLOY_COMPLETE__'")

$remoteScript = $remote -join "`n"
$sshResult = Invoke-RouterEntwareScript -RouterHost $RouterHost -SshPort $SshPort -RouterUser $RouterUser -RouterShell $routerShell -RemoteScript $remoteScript
$sshOutput = $sshResult.Output
$sshOutput | ForEach-Object { Write-Host $_ }
if ($sshResult.ExitCode -ne 0 -or -not ($sshOutput | Where-Object { $_.ToString() -eq '__ADGUARD_VPN_PANEL_V2_DEPLOY_COMPLETE__' })) {
  throw "Deployment failed through $($routerShell.Description) (ssh exit code $($sshResult.ExitCode)) or did not complete. Check SSH access and that Entware /opt/bin/sh is available. Panel v1 was not targeted."
}

Write-Host '===== Panel v2 deployed ====='
Write-Host "URL: http://${RouterHost}:8088/vpn-panel/"
Write-Host 'CGI: /cgi-bin/vpn.cgi'
Write-Host "AdGuard VPN CLI profile: $cliHome"
