[CmdletBinding()]
param(
  [string]$RouterHost,
  [int]$SshPort = 1992,
  [string]$RouterUser = 'admin'
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$RouterUser = $RouterUser.Trim()
if ($RouterUser -notmatch '^[A-Za-z0-9_-]+$') { throw 'RouterUser may contain only letters, numbers, underscores, and hyphens.' }
. (Join-Path $PSScriptRoot 'router-shell.ps1')
$RouterHost = Resolve-RouterHost -RouterHost $RouterHost -SshPort $SshPort
$routerShell = Get-RouterEntwareShell -RouterHost $RouterHost -SshPort $SshPort -RouterUser $RouterUser
Write-Host "SSH shell: $($routerShell.Description)"
$cliHome = if ($RouterUser -eq 'root') { '/opt/root' } else { "/opt/home/$RouterUser" }
$sourceFiles = [ordered]@{
  'cgi/adguard-vpn-api-v2.cgi' = Join-Path $root 'panel/cgi/adguard-vpn-api.cgi'
  'backend/exclusions-sync.sh' = Join-Path $root 'panel/backend/exclusions-sync.sh'
  'backend/exclusions-url.sh'  = Join-Path $root 'panel/backend/exclusions-url.sh'
  'backend/cli-output.sh'      = Join-Path $root 'panel/backend/cli-output.sh'
  'backend/cli-update.sh'      = Join-Path $root 'panel/backend/cli-update.sh'
  'backend/vpn-recovery.sh'    = Join-Path $root 'panel/backend/vpn-recovery.sh'
  'backend/vpn-recovery-common.sh' = Join-Path $root 'panel/backend/vpn-recovery-common.sh'
  'backend/snapshot-refresh.sh' = Join-Path $root 'panel/backend/snapshot-refresh.sh'
  'backend/snapshot-refresh-common.sh' = Join-Path $root 'panel/backend/snapshot-refresh-common.sh'
  'diagnostics/exclusions-sync-verify-readonly.sh' = Join-Path $root 'diagnostics/exclusions-sync-verify-readonly.sh'
  'diagnostics/vpn-recovery-verify-readonly.sh' = Join-Path $root 'diagnostics/vpn-recovery-verify-readonly.sh'
  'web/index.html'             = Join-Path $root 'panel/web/index.html'
  'web/app.js'                 = Join-Path $root 'panel/web/app.js'
  'web/style.css'              = Join-Path $root 'panel/web/style.css'
  'web/version-history.json'   = Join-Path $root 'panel/web/version-history.json'
}

foreach ($file in $sourceFiles.Values) {
  if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing source file: $file" }
}

$bash = Get-Command bash -ErrorAction SilentlyContinue
$bashPath = if ($bash) { $bash.Source } elseif (Test-Path -LiteralPath 'C:\Program Files\Git\bin\bash.exe') { 'C:\Program Files\Git\bin\bash.exe' } else { $null }
$cgiSource = [IO.File]::ReadAllText($sourceFiles['cgi/adguard-vpn-api-v2.cgi']).Replace("`r`n", "`n").Replace("`r", "`n")
$workerSource = [IO.File]::ReadAllText($sourceFiles['backend/exclusions-sync.sh']).Replace("`r`n", "`n").Replace("`r", "`n")
$urlHelperSource = [IO.File]::ReadAllText($sourceFiles['backend/exclusions-url.sh']).Replace("`r`n", "`n").Replace("`r", "`n")
$cliOutputSource = [IO.File]::ReadAllText($sourceFiles['backend/cli-output.sh']).Replace("`r`n", "`n").Replace("`r", "`n")
$cliUpdateSource = [IO.File]::ReadAllText($sourceFiles['backend/cli-update.sh']).Replace("`r`n", "`n").Replace("`r", "`n")
$recoverySource = [IO.File]::ReadAllText($sourceFiles['backend/vpn-recovery.sh']).Replace("`r`n", "`n").Replace("`r", "`n")
$recoveryCommonSource = [IO.File]::ReadAllText($sourceFiles['backend/vpn-recovery-common.sh']).Replace("`r`n", "`n").Replace("`r", "`n")
$verifySource = [IO.File]::ReadAllText($sourceFiles['diagnostics/exclusions-sync-verify-readonly.sh']).Replace("`r`n", "`n").Replace("`r", "`n")
$vpnVerifySource = [IO.File]::ReadAllText($sourceFiles['diagnostics/vpn-recovery-verify-readonly.sh']).Replace("`r`n", "`n").Replace("`r", "`n")
if ($bashPath) {
  $cgiSource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local CGI syntax check failed.' }
  $workerSource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local exclusions worker syntax check failed.' }
  $urlHelperSource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local exclusions URL helper syntax check failed.' }
  $cliOutputSource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local CLI output helper syntax check failed.' }
  $cliUpdateSource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local CLI update worker syntax check failed.' }
  $recoverySource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local VPN recovery worker syntax check failed.' }
  $recoveryCommonSource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local VPN recovery helper syntax check failed.' }
  $verifySource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local exclusions verification syntax check failed.' }
  $vpnVerifySource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local VPN recovery verification syntax check failed.' }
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
$remote.Add('CLI_OUTPUT_HELPER_FILE=/opt/share/www/cgi-bin/cli-output.sh')
$remote.Add('CLI_UPDATE_FILE=/opt/share/www/cgi-bin/cli-update.sh')
$remote.Add('RECOVERY_FILE=/opt/share/www/cgi-bin/vpn-recovery.sh')
$remote.Add('RECOVERY_COMMON_FILE=/opt/share/www/cgi-bin/vpn-recovery-common.sh')
$remote.Add('SNAPSHOT_FILE=/opt/share/www/cgi-bin/snapshot-refresh.sh')
$remote.Add('SNAPSHOT_COMMON_FILE=/opt/share/www/cgi-bin/snapshot-refresh-common.sh')
$remote.Add("CLI_HOME='$cliHome'")
$remote.Add('VERIFY_FILE=/opt/var/adguard-vpn-panel-v2/verify-lists.sh')
$remote.Add('VPN_VERIFY_FILE=/opt/var/adguard-vpn-panel-v2/verify-vpn-recovery.sh')
$remote.Add('CRON_INIT=/opt/etc/init.d/S20adguard-vpn-panel-crond')
$remote.Add('CRON_DIR=/opt/var/spool/cron/crontabs')
$remote.Add("CRON_BLOCK_BEGIN='# BEGIN adguard-vpn-panel-v2-exclusions'")
$remote.Add("CRON_BLOCK_END='# END adguard-vpn-panel-v2-exclusions'")
$remote.Add("CRON_JOB='* * * * * /opt/share/www/cgi-bin/exclusions-sync.sh scheduled >/dev/null 2>&1 # adguard-vpn-panel-v2-exclusions'")
$remote.Add("RECOVERY_CRON_JOB='* * * * * /opt/share/www/cgi-bin/vpn-recovery.sh scheduled >/dev/null 2>&1 # adguard-vpn-panel-v2-recovery'")
$remote.Add("SNAPSHOT_CRON_JOB='* * * * * /opt/share/www/cgi-bin/snapshot-refresh.sh scheduled >/dev/null 2>&1 # adguard-vpn-panel-v2-snapshot'")
$remote.Add('cleanup() { rm -rf "$STAGE"; }')
$remote.Add('trap cleanup EXIT HUP INT TERM')
$remote.Add('command -v jq >/dev/null 2>&1')
$remote.Add('command -v timeout >/dev/null 2>&1')
$remote.Add('command -v curl >/dev/null 2>&1')
$remote.Add('CLI_BIN="$(command -v adguardvpn-cli 2>/dev/null || true)"; [ -n "$CLI_BIN" ] && [ -x "$CLI_BIN" ] || { echo "ERROR: adguardvpn-cli is not on PATH" >&2; exit 8; }')
$remote.Add('if [ -f "$CGI_FILE" ]; then existing_home="$(sed -n ''s/^export HOME=\(.*\)$/\1/p'' "$CGI_FILE" | sed -n ''1p'')"; [ -z "$existing_home" ] || CLI_HOME="$existing_home"; fi')
$remote.Add('case "$CLI_HOME" in /opt/root|/opt/home/?*) ;; *) echo "ERROR: invalid CLI HOME in current panel: $CLI_HOME" >&2; exit 8 ;; esac')
$remote.Add('case "$CLI_HOME" in *[!A-Za-z0-9_./-]*|*..*) echo "ERROR: unsafe CLI HOME: $CLI_HOME" >&2; exit 8 ;; esac')
$remote.Add('echo "CLI profile: $CLI_HOME"')
$remote.Add('[ -x /opt/bin/sh ] || { echo "ERROR: /opt/bin/sh is unavailable; run 1-prepare-panel-v2.cmd first." >&2; exit 8; }')
$remote.Add('grep -R "cgi.assign" /opt/etc/lighttpd >/dev/null 2>&1')
$remote.Add('[ -x "$CRON_INIT" ] || { echo "ERROR: managed scheduler is not prepared; run 1-prepare-panel-v2.cmd first." >&2; exit 8; }')
$remote.Add('"$CRON_INIT" status >/dev/null 2>&1 || { echo "ERROR: managed scheduler is not running; run 1-prepare-panel-v2.cmd first." >&2; "$CRON_INIT" status >&2 || true; exit 8; }')
$remote.Add('CRON_CONTENT="$(/opt/bin/busybox crontab -c "$CRON_DIR" -l 2>/dev/null)" || { echo "ERROR: panel scheduler crontab is unreadable; run 1-prepare-panel-v2.cmd first." >&2; exit 8; }')
$remote.Add('[ "$(printf "%s\n" "$CRON_CONTENT" | sed -n "1p")" = "$CRON_BLOCK_BEGIN" ] && [ "$(printf "%s\n" "$CRON_CONTENT" | sed -n "2p")" = "SHELL=/opt/bin/sh" ] && [ "$(printf "%s\n" "$CRON_CONTENT" | sed -n "3p")" = "$CRON_JOB" ] && [ "$(printf "%s\n" "$CRON_CONTENT" | sed -n "4p")" = "$RECOVERY_CRON_JOB" ] && [ "$(printf "%s\n" "$CRON_CONTENT" | sed -n "5p")" = "$SNAPSHOT_CRON_JOB" ] && [ "$(printf "%s\n" "$CRON_CONTENT" | sed -n "6p")" = "SHELL=/bin/sh" ] && [ "$(printf "%s\n" "$CRON_CONTENT" | sed -n "7p")" = "$CRON_BLOCK_END" ] && [ "$(printf "%s\n" "$CRON_CONTENT" | grep -Fxc "$CRON_BLOCK_BEGIN")" -eq 1 ] && [ "$(printf "%s\n" "$CRON_CONTENT" | grep -Fxc "$CRON_BLOCK_END")" -eq 1 ] && [ "$(printf "%s\n" "$CRON_CONTENT" | grep -Fc "# adguard-vpn-panel-v2-exclusions")" -eq 1 ] && [ "$(printf "%s\n" "$CRON_CONTENT" | grep -Fc "# adguard-vpn-panel-v2-recovery")" -eq 1 ] && [ "$(printf "%s\n" "$CRON_CONTENT" | grep -Fc "# adguard-vpn-panel-v2-snapshot")" -eq 1 ] || { echo "ERROR: panel scheduler shell block is missing, damaged, or duplicated; run 1-prepare-panel-v2.cmd first." >&2; exit 8; }')

foreach ($item in $sourceFiles.GetEnumerator()) {
  if ($item.Key -eq 'cgi/adguard-vpn-api-v2.cgi') {
    $homePattern = '(?m)^export HOME=[^\r\n]*\r?$'
    if (-not [regex]::IsMatch($cgiSource, $homePattern)) { throw 'Could not find the CLI home directory in the v2 CGI.' }
    $cgiPrepared = [regex]::Replace($cgiSource, $homePattern, 'export HOME=__CLI_HOME__')
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($cgiPrepared)
  } elseif ($item.Key -eq 'backend/exclusions-sync.sh') {
    $homePattern = '(?m)^HOME=[^\r\n]*\r?$'
    if (-not [regex]::IsMatch($workerSource, $homePattern)) { throw 'Could not find the CLI home directory in the exclusions worker.' }
    $workerPrepared = [regex]::Replace($workerSource, $homePattern, 'HOME=__CLI_HOME__')
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($workerPrepared)
  } elseif ($item.Key -eq 'backend/exclusions-url.sh') {
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($urlHelperSource)
  } elseif ($item.Key -eq 'backend/cli-output.sh') {
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($cliOutputSource)
  } elseif ($item.Key -eq 'backend/cli-update.sh') {
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($cliUpdateSource)
  } elseif ($item.Key -eq 'backend/vpn-recovery.sh') {
    $homePattern = '(?m)^HOME=[^\r\n]*\r?$'
    if (-not [regex]::IsMatch($recoverySource, $homePattern)) { throw 'Could not find the CLI home directory in the recovery worker.' }
    $recoveryPrepared = [regex]::Replace($recoverySource, $homePattern, 'HOME=__CLI_HOME__')
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($recoveryPrepared)
  } elseif ($item.Key -eq 'backend/vpn-recovery-common.sh') {
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($recoveryCommonSource)
  } elseif ($item.Key -eq 'diagnostics/exclusions-sync-verify-readonly.sh') {
    $verifyPrepared = $verifySource.Replace('export HOME=/opt/home/admin', 'export HOME=__CLI_HOME__')
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($verifyPrepared)
  } elseif ($item.Key -eq 'diagnostics/vpn-recovery-verify-readonly.sh') {
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($vpnVerifySource)
  } else {
    $bytes = [IO.File]::ReadAllBytes($item.Value)
  }
  $encoded = [Convert]::ToBase64String($bytes)
  $remote.Add("mkdir -p `"`$STAGE/$(Split-Path $item.Key -Parent)`"")
  $remote.Add("base64 -d > `"`$STAGE/$($item.Key)`" <<'PANEL_V2_FILE'")
  $remote.Add($encoded)
  $remote.Add('PANEL_V2_FILE')
}

$remote.Add('for file in "$STAGE/cgi/adguard-vpn-api-v2.cgi" "$STAGE/backend/exclusions-sync.sh" "$STAGE/backend/vpn-recovery.sh" "$STAGE/diagnostics/exclusions-sync-verify-readonly.sh"; do sed "s|__CLI_HOME__|$CLI_HOME|g" "$file" > "$file.profile" && mv "$file.profile" "$file" || exit 8; done')
$remote.Add('if ! HOME="$CLI_HOME" XDG_CONFIG_HOME="$CLI_HOME/.config" XDG_DATA_HOME="$CLI_HOME/.local/share" XDG_CACHE_HOME="$CLI_HOME/.cache" "$CLI_BIN" status > "$STAGE/profile-status.stdout" 2> "$STAGE/profile-status.stderr"; then echo "ERROR: CLI profile status failed for $CLI_HOME" >&2; cat "$STAGE/profile-status.stderr" >&2; exit 8; fi')
$remote.Add('if grep -qiE "not logged in|please log in" "$STAGE/profile-status.stdout" "$STAGE/profile-status.stderr"; then echo "ERROR: CLI profile is not logged in: $CLI_HOME" >&2; exit 8; fi')

$remote.Add('sh -n "$STAGE/cgi/adguard-vpn-api-v2.cgi"')
$remote.Add('sh -n "$STAGE/backend/exclusions-sync.sh"')
$remote.Add('sh -n "$STAGE/backend/exclusions-url.sh"')
$remote.Add('sh -n "$STAGE/backend/cli-output.sh"')
$remote.Add('sh -n "$STAGE/backend/cli-update.sh"')
$remote.Add('sh -n "$STAGE/backend/vpn-recovery.sh"')
$remote.Add('sh -n "$STAGE/backend/vpn-recovery-common.sh"')
$remote.Add('sh -n "$STAGE/backend/snapshot-refresh.sh"')
$remote.Add('sh -n "$STAGE/backend/snapshot-refresh-common.sh"')
$remote.Add('sh -n "$STAGE/diagnostics/exclusions-sync-verify-readonly.sh"')
$remote.Add('sh -n "$STAGE/diagnostics/vpn-recovery-verify-readonly.sh"')
$remote.Add('jq -e . >/dev/null <<EOF')
$remote.Add('{"check":"panel-v2"}')
$remote.Add('EOF')
$remote.Add('mkdir -p "$BACKUP_DIR"')
$remote.Add('STAMP="$(date +%Y%m%d-%H%M%S)"')
$remote.Add('set --')
$remote.Add('for path in "$WEB_DIR" "$CGI_FILE" "$WORKER_FILE" "$URL_HELPER_FILE" "$CLI_OUTPUT_HELPER_FILE" "$CLI_UPDATE_FILE" "$RECOVERY_FILE" "$RECOVERY_COMMON_FILE" "$SNAPSHOT_FILE" "$SNAPSHOT_COMMON_FILE" "$VERIFY_FILE" "$VPN_VERIFY_FILE"; do [ ! -e "$path" ] || set -- "$@" "$path"; done')
$remote.Add('[ "$#" -eq 0 ] || tar -czf "$BACKUP_DIR/panel-v2-$STAMP.tgz" "$@"')
$remote.Add('mkdir -p "$WEB_DIR/assets" "$(dirname "$CGI_FILE")" "$(dirname "$VERIFY_FILE")"')
$remote.Add('cp "$STAGE/web/index.html" "$WEB_DIR/index.html"')
$remote.Add('cp "$STAGE/web/app.js" "$WEB_DIR/app.js"')
$remote.Add('cp "$STAGE/web/style.css" "$WEB_DIR/style.css"')
$remote.Add('cp "$STAGE/web/version-history.json" "$WEB_DIR/version-history.json"')
$remote.Add('cp "$STAGE/backend/exclusions-url.sh" "$URL_HELPER_FILE"')
$remote.Add('cp "$STAGE/backend/cli-output.sh" "$CLI_OUTPUT_HELPER_FILE"')
$remote.Add('cp "$STAGE/backend/cli-update.sh" "$CLI_UPDATE_FILE"')
$remote.Add('cp "$STAGE/backend/vpn-recovery.sh" "$RECOVERY_FILE"')
$remote.Add('cp "$STAGE/backend/vpn-recovery-common.sh" "$RECOVERY_COMMON_FILE"')
$remote.Add('cp "$STAGE/backend/snapshot-refresh.sh" "$SNAPSHOT_FILE"')
$remote.Add('cp "$STAGE/backend/snapshot-refresh-common.sh" "$SNAPSHOT_COMMON_FILE"')
$remote.Add('cp "$STAGE/diagnostics/exclusions-sync-verify-readonly.sh" "$VERIFY_FILE"')
$remote.Add('cp "$STAGE/diagnostics/vpn-recovery-verify-readonly.sh" "$VPN_VERIFY_FILE"')
$remote.Add('cp "$STAGE/cgi/adguard-vpn-api-v2.cgi" "$CGI_FILE"')
$remote.Add('cp "$STAGE/backend/exclusions-sync.sh" "$WORKER_FILE"')
$remote.Add('chmod 755 "$WEB_DIR" "$CGI_FILE"')
$remote.Add('chmod 755 "$WORKER_FILE"')
$remote.Add('chmod 755 "$CLI_UPDATE_FILE" "$RECOVERY_FILE" "$SNAPSHOT_FILE"')
$remote.Add('chmod 700 "$VERIFY_FILE" "$VPN_VERIFY_FILE"')
$remote.Add('chmod 644 "$URL_HELPER_FILE" "$CLI_OUTPUT_HELPER_FILE" "$RECOVERY_COMMON_FILE" "$SNAPSHOT_COMMON_FILE" "$WEB_DIR/index.html" "$WEB_DIR/app.js" "$WEB_DIR/style.css" "$WEB_DIR/version-history.json"')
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
Write-Host 'AdGuard VPN CLI profile: see the verified CLI profile reported above.'
