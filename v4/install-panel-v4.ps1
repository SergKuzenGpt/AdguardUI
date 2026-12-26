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
if ($SshPort -lt 1 -or $SshPort -gt 65535) { throw 'SshPort must be between 1 and 65535.' }
. (Join-Path $root 'router-shell.ps1')
. (Join-Path $root 'installer/prepare.ps1')
. (Join-Path $root 'installer/deploy.ps1')
$RouterHost = Resolve-RouterHost -RouterHost $RouterHost -SshPort $SshPort
$ipAddress = $null
if (-not [System.Net.IPAddress]::TryParse($RouterHost, [ref]$ipAddress) -or $ipAddress.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) {
  throw 'RouterHost must be an IPv4 address because it is used as server.bind in lighttpd.conf.'
}
$version = [IO.File]::ReadAllText((Join-Path $root 'VERSION')).Trim()
if ($version -notmatch '^4\.\d+\.\d+$') { throw "Invalid v4 release version: $version" }
$prepare = New-PrepareScript -RouterHost $RouterHost -Root $root
$deploy = New-DeployScript -RouterUser $RouterUser -Root $root
$cliHome = if ($RouterUser -eq 'root') { '/opt/root' } else { "/opt/home/$RouterUser" }
function Encode-RemoteScript([string]$script) {
  return [Convert]::ToBase64String([Text.UTF8Encoding]::new($false).GetBytes($script.Replace([string][char]13 + [char]10, [string][char]10).Replace([string][char]13, [string][char]10)))
}
$preflight = @'
PATH=/opt/bin:/opt/sbin:/bin:/sbin:/usr/bin:/usr/sbin
for marker in /opt/var/adguard-vpn-panel/self-update/lock /opt/var/adguard-vpn-panel/self-update/pending; do
  [ ! -e "$marker" ] || { echo 'Panel update or recovery in progress. Retry after completion.' >&2; exit 8; }
done
CLI_HOME='__CLI_HOME__'
CLI_BIN="$(command -v adguardvpn-cli 2>/dev/null || true)"
[ -n "$CLI_BIN" ] && [ -x "$CLI_BIN" ] || { echo 'ERROR: adguardvpn-cli is not installed or not on PATH.' >&2; exit 8; }
if [ -f /opt/share/www/cgi-bin/vpn.cgi ]; then
  existing_home="$(sed -n 's/^export HOME=\(.*\)$/\1/p' /opt/share/www/cgi-bin/vpn.cgi | sed -n '1p')"
  [ -z "$existing_home" ] || CLI_HOME="$existing_home"
fi
case "$CLI_HOME" in /opt/root|/opt/home/?*) ;; *) echo 'ERROR: invalid CLI profile path.' >&2; exit 8 ;; esac
case "$CLI_HOME" in *[!A-Za-z0-9_./-]*|*..*) echo 'ERROR: unsafe CLI profile path.' >&2; exit 8 ;; esac
__INSTALL_CLEANUP__
CLI_STATUS="$(HOME="$CLI_HOME" XDG_CONFIG_HOME="$CLI_HOME/.config" XDG_DATA_HOME="$CLI_HOME/.local/share" XDG_CACHE_HOME="$CLI_HOME/.cache" "$CLI_BIN" status 2>&1)" || { echo 'ERROR: CLI profile status failed.' >&2; exit 8; }
if printf '%s\n' "$CLI_STATUS" | grep -qiE 'not logged in|please log in'; then echo 'ERROR: CLI profile is not logged in.' >&2; exit 8; fi
'@
$cleanup = [IO.File]::ReadAllText((Join-Path $root 'installer/cleanup.sh')).Replace("`r", '')
$migration = [IO.File]::ReadAllText((Join-Path $root 'installer/migrate.sh')).Replace("`r", '')
$preflight = $preflight.Replace('__CLI_HOME__', $cliHome).Replace('__INSTALL_CLEANUP__', $cleanup)
$remote = [string]::Join([char]10, @(
  '#!/opt/bin/sh',
  'set -eu',
  $preflight,
  "/opt/bin/base64 -d <<'ADGUARD_PREPARE' | /opt/bin/sh",
  (Encode-RemoteScript $prepare),
  'ADGUARD_PREPARE',
  'PANEL_ROLLBACK="$(mktemp -d /tmp/adguard-panel-rollback.XXXXXX)"',
  'export PANEL_ROLLBACK',
  'export PANEL_ARCH=__PANEL_ARCH__',
  '/opt/bin/base64 -d > "$PANEL_ROLLBACK/verifier.gz" <<''PANEL_BINARY''',
  '__PANEL_VERIFY_GZ__',
  'PANEL_BINARY',
  $migration,
  "/opt/bin/base64 -d <<'ADGUARD_DEPLOY' | /opt/bin/sh",
  (Encode-RemoteScript $deploy),
  'ADGUARD_DEPLOY',
  '/opt/sbin/lighttpd -tt -f /opt/etc/lighttpd/lighttpd.conf',
  '/opt/etc/init.d/S80lighttpd status',
  '/opt/etc/init.d/S20adguard-vpn-panel-crond status',
  ('curl -fsS --max-time 10 "http://' + $RouterHost + ':8088/vpn-panel/" | grep -F "AdGuard VPN Panel v' + $version + '" >/dev/null'),
  ('curl -fsS --max-time 10 "http://' + $RouterHost + ':8088/vpn-panel/version-history.json" | grep -F "\"current_version\": \"' + $version + '\"" >/dev/null'),
  ('[ "$(curl -fsS --max-time 10 "http://' + $RouterHost + ':8088/cgi-bin/vpn.cgi?panel-health")" = "' + $version + '" ]'),
  'committed=yes',
  'rm -f "$PANEL_ROLLBACK/panel.tgz" "$PANEL_ROLLBACK/added" "$PANEL_ROLLBACK/publishing"',
  'rmdir "$PANEL_ROLLBACK"',
  "echo '__ADGUARD_PANEL_INSTALL_COMPLETE__'"
))
Write-Host "Installing AdGuard VPN Panel v$version at $RouterHost through one SSH session..."
$result = Invoke-RouterSingleSessionScript -RouterHost $RouterHost -SshPort $SshPort -RouterUser $RouterUser -RemoteScript $remote
$clean = @($result.Output | ForEach-Object { $_.ToString() -replace '\x1B\[[0-?]*[ -/]*[@-~]', '' })
foreach ($line in $clean) { Write-Host $line }
$complete = @($clean | Where-Object { $_.Trim() -eq '__ADGUARD_PANEL_INSTALL_COMPLETE__' }).Count -gt 0
if ($result.ExitCode -ne 0 -or -not $complete) { throw "Installation did not complete (SSH exit code $($result.ExitCode)). Check the output; SSH will not reconnect automatically." }
Write-Host "===== AdGuard VPN Panel v$version installed and verified ====="
if (@($clean | Where-Object { $_.Trim() -eq 'ACTION REQUIRED: from the native Keenetic CLI, run: system configuration save' }).Count -gt 0) {
  Write-Host 'ACTION REQUIRED: from the native Keenetic CLI, run: system configuration save'
}

Write-Host "URL: http://${RouterHost}:8088/vpn-panel/"
