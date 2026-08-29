[CmdletBinding()]
param(
  [string]$RouterHost = '192.168.7.7',
  [int]$SshPort = 1992,
  [string]$RouterUser = 'admin'
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
[string]$RouterUser = $RouterUser.Trim()
if ($RouterUser -notmatch '^[A-Za-z0-9_-]+$') { throw 'RouterUser may contain only letters, numbers, underscores, and hyphens.' }
. (Join-Path $PSScriptRoot 'router-shell.ps1')
$routerShell = Get-RouterEntwareShell -RouterHost $RouterHost -SshPort $SshPort -RouterUser $RouterUser
Write-Host "SSH shell: $($routerShell.Description)"
$cliHome = if ($RouterUser -eq 'root') { '/opt/root' } else { "/opt/home/$RouterUser" }
$sourceFiles = [ordered]@{
  'cgi/vpn.cgi'   = Join-Path $root 'panel/cgi/vpn.cgi'
  'web/index.html' = Join-Path $root 'panel/web/index.html'
  'web/app.js'     = Join-Path $root 'panel/web/app.js'
  'web/style.css'  = Join-Path $root 'panel/web/style.css'
}

foreach ($file in $sourceFiles.Values) {
  if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing source file: $file" }
}

$bash = Get-Command bash -ErrorAction SilentlyContinue
$cgiSource = [IO.File]::ReadAllText($sourceFiles['cgi/vpn.cgi']).Replace("`r`n", "`n").Replace("`r", "`n")
if ($bash) {
  $cgiSource | & $bash.Source -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local CGI syntax check failed.' }
}

$remote = [System.Collections.Generic.List[string]]::new()
$remote.Add('#!/opt/bin/sh')
$remote.Add('set -eu')
$remote.Add('PATH=/opt/bin:/opt/sbin:/bin:/sbin:/usr/bin:/usr/sbin')
$remote.Add('STAGE="$(mktemp -d /tmp/adguard-vpn-panel-v1.XXXXXX)"')
$remote.Add('BACKUP_DIR=/opt/var/adguard-vpn-panel-v1-backups')
$remote.Add('WEB_DIR=/opt/share/www/vpn-panel')
$remote.Add('CGI_FILE=/opt/share/www/cgi-bin/vpn.cgi')
$remote.Add('FAVORITES_FILE=/opt/var/vpn-panel-favorites.json')
$remote.Add('cleanup() { rm -rf "$STAGE"; }')
$remote.Add('trap cleanup EXIT HUP INT TERM')
$remote.Add('[ -x /opt/bin/adguardvpn-cli ]')
$remote.Add('[ -x /opt/sbin/lighttpd ]')
$remote.Add('grep -R "cgi.assign" /opt/etc/lighttpd >/dev/null 2>&1')

foreach ($item in $sourceFiles.GetEnumerator()) {
  if ($item.Key -eq 'cgi/vpn.cgi') {
    $homePattern = '(?m)^export HOME="[^\r\n"]*"\r?$'
    if (-not [regex]::IsMatch($cgiSource, $homePattern)) { throw 'Could not find the CLI home directory in vpn.cgi.' }
    $cgiPrepared = [regex]::Replace($cgiSource, $homePattern, "export HOME=`"$cliHome`"")
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($cgiPrepared)
  } else {
    $bytes = [IO.File]::ReadAllBytes($item.Value)
  }
  $encoded = [Convert]::ToBase64String($bytes)
  $remote.Add("mkdir -p `"`$STAGE/$(Split-Path $item.Key -Parent)`"")
  $remote.Add("base64 -d > `"`$STAGE/$($item.Key)`" <<'PANEL_V1_FILE'")
  $remote.Add($encoded)
  $remote.Add('PANEL_V1_FILE')
}

$remote.Add('sh -n "$STAGE/cgi/vpn.cgi"')
$remote.Add('mkdir -p "$BACKUP_DIR"')
$remote.Add('STAMP="$(date +%Y%m%d-%H%M%S)"')
$remote.Add('([ -d "$WEB_DIR" ] || [ -f "$CGI_FILE" ]) && tar -czf "$BACKUP_DIR/panel-v1-$STAMP.tgz" "$WEB_DIR" "$CGI_FILE" 2>/dev/null || true')
$remote.Add('mkdir -p "$WEB_DIR/assets" "$(dirname "$CGI_FILE")" "$(dirname "$FAVORITES_FILE")"')
$remote.Add('[ -e "$FAVORITES_FILE" ] || printf "[]" > "$FAVORITES_FILE"')
$remote.Add('cp "$STAGE/web/index.html" "$WEB_DIR/index.html"')
$remote.Add('cp "$STAGE/web/app.js" "$WEB_DIR/app.js"')
$remote.Add('cp "$STAGE/web/style.css" "$WEB_DIR/style.css"')
$remote.Add('cp "$STAGE/cgi/vpn.cgi" "$CGI_FILE"')
$remote.Add('chmod 755 "$WEB_DIR" "$CGI_FILE"')
$remote.Add('chmod 644 "$WEB_DIR/index.html" "$WEB_DIR/app.js" "$WEB_DIR/style.css"')
$remote.Add('ls -1t "$BACKUP_DIR"/panel-v1-*.tgz 2>/dev/null | sed -n "1p" || true')
$remote.Add("echo '__ADGUARD_VPN_PANEL_V1_DEPLOY_COMPLETE__'")

$remoteScript = $remote -join "`n"
$sshResult = Invoke-RouterEntwareScript -RouterHost $RouterHost -SshPort $SshPort -RouterUser $RouterUser -RouterShell $routerShell -RemoteScript $remoteScript
$sshOutput = $sshResult.Output
$sshOutput | ForEach-Object { Write-Host $_ }
if ($sshResult.ExitCode -ne 0 -or -not ($sshOutput | Where-Object { $_.ToString() -eq '__ADGUARD_VPN_PANEL_V1_DEPLOY_COMPLETE__' })) {
  throw "Deployment failed through $($routerShell.Description) (ssh exit code $($sshResult.ExitCode)) or did not complete. Check SSH access and that Entware /opt/bin/sh is available. Panel v2 was not targeted."
}

Write-Host '===== Panel v1 deployed ====='
Write-Host "URL: http://${RouterHost}:8088/vpn-panel/"
Write-Host 'CGI: /cgi-bin/vpn.cgi'
Write-Host "AdGuard VPN CLI profile: $cliHome"
Write-Host 'The lighttpd configuration, autostart, favorites, settings, background, and favicon were preserved.'
