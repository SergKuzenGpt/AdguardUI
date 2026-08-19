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
$cliHome = if ($RouterUser -eq 'root') { '/opt/root' } else { "/opt/home/$RouterUser" }
$sourceFiles = [ordered]@{
  'cgi/adguard-vpn-api-v2.cgi' = Join-Path $root 'panel/cgi/adguard-vpn-api.cgi'
  'web/index.html'             = Join-Path $root 'panel/web/index.html'
  'web/app.js'                 = Join-Path $root 'panel/web/app.js'
  'web/style.css'              = Join-Path $root 'panel/web/style.css'
}

foreach ($file in $sourceFiles.Values) {
  if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing source file: $file" }
}

$bash = Get-Command bash -ErrorAction SilentlyContinue
$cgiSource = [IO.File]::ReadAllText($sourceFiles['cgi/adguard-vpn-api-v2.cgi']).Replace("`r`n", "`n").Replace("`r", "`n")
if ($bash) {
  $cgiSource | & $bash.Source -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local CGI syntax check failed.' }
}

$remote = [System.Collections.Generic.List[string]]::new()
$remote.Add('#!/opt/bin/sh')
$remote.Add('set -eu')
$remote.Add('PATH=/opt/bin:/opt/sbin:/bin:/sbin:/usr/bin:/usr/sbin')
$remote.Add('STAGE="$(mktemp -d /tmp/adguard-vpn-panel-v2.XXXXXX)"')
$remote.Add('BACKUP_DIR=/opt/var/adguard-vpn-panel-v2-backups')
$remote.Add('WEB_DIR=/opt/share/www/vpn-panel')
$remote.Add('CGI_FILE=/opt/share/www/cgi-bin/vpn.cgi')
$remote.Add('cleanup() { rm -rf "$STAGE"; }')
$remote.Add('trap cleanup EXIT HUP INT TERM')
$remote.Add('command -v jq >/dev/null 2>&1')
$remote.Add('command -v timeout >/dev/null 2>&1')
$remote.Add('[ -x /opt/bin/adguardvpn-cli ]')
$remote.Add('grep -R "cgi.assign" /opt/etc/lighttpd >/dev/null 2>&1')

foreach ($item in $sourceFiles.GetEnumerator()) {
  if ($item.Key -eq 'cgi/adguard-vpn-api-v2.cgi') {
    $homePattern = '(?m)^export HOME=[^\r\n]*\r?$'
    if (-not [regex]::IsMatch($cgiSource, $homePattern)) { throw 'Could not find the CLI home directory in the v2 CGI.' }
    $cgiPrepared = [regex]::Replace($cgiSource, $homePattern, "export HOME=$cliHome")
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($cgiPrepared)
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
$remote.Add('jq -e . >/dev/null <<EOF')
$remote.Add('{"check":"panel-v2"}')
$remote.Add('EOF')
$remote.Add('mkdir -p "$BACKUP_DIR"')
$remote.Add('STAMP="$(date +%Y%m%d-%H%M%S)"')
$remote.Add('([ -d "$WEB_DIR" ] || [ -f "$CGI_FILE" ]) && tar -czf "$BACKUP_DIR/panel-v2-$STAMP.tgz" "$WEB_DIR" "$CGI_FILE" 2>/dev/null || true')
$remote.Add('mkdir -p "$WEB_DIR/assets" "$(dirname "$CGI_FILE")"')
$remote.Add('cp "$STAGE/web/index.html" "$WEB_DIR/index.html"')
$remote.Add('cp "$STAGE/web/app.js" "$WEB_DIR/app.js"')
$remote.Add('cp "$STAGE/web/style.css" "$WEB_DIR/style.css"')
$remote.Add('cp "$STAGE/cgi/adguard-vpn-api-v2.cgi" "$CGI_FILE"')
$remote.Add('chmod 755 "$WEB_DIR" "$CGI_FILE"')
$remote.Add('chmod 644 "$WEB_DIR/index.html" "$WEB_DIR/app.js" "$WEB_DIR/style.css"')
$remote.Add('ls -1t "$BACKUP_DIR"/panel-v2-*.tgz 2>/dev/null | sed -n "1p" || true')
$remote.Add("echo '__ADGUARD_VPN_PANEL_V2_DEPLOY_COMPLETE__'")

$remoteScript = $remote -join "`n"
$sshOutput = @($remoteScript | & ssh -T -p $SshPort "${RouterUser}@${RouterHost}" 'exe sh' 2>&1)
$sshOutput | ForEach-Object { Write-Host $_ }
if ($LASTEXITCODE -ne 0 -or -not ($sshOutput | Where-Object { $_.ToString() -eq '__ADGUARD_VPN_PANEL_V2_DEPLOY_COMPLETE__' })) {
  throw "Deployment failed or did not complete. Panel v1 was not targeted."
}

Write-Host '===== Panel v2 deployed ====='
Write-Host "URL: http://${RouterHost}:8088/vpn-panel/"
Write-Host 'CGI: /cgi-bin/vpn.cgi'
Write-Host "AdGuard VPN CLI profile: $cliHome"
