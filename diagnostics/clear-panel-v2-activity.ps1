[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$RouterHost = '192.168.7.7',
    [int]$SshPort = 1992,
    [string]$User = 'admin'
)

$ErrorActionPreference = 'Stop'
$User = $User.Trim()
if ($User -notmatch '^[A-Za-z0-9_-]+$') { throw 'User may contain only letters, numbers, underscores, and hyphens.' }
. (Join-Path $PSScriptRoot 'router-shell.ps1')

# Deliberately limited to Panel v2 daily CLI journals.  It does not touch
# Panel v1, Panel v2 settings/favourites/assets, or any other router files.
$remoteScript = @'
set -eu
state_dir=/opt/var/adguard-vpn-panel-v2
[ -d "$state_dir" ] || exit 0
found=0
for file in "$state_dir"/activity-????-??-??.jsonl; do
  [ -f "$file" ] || continue
  found=1
  printf 'Removing %s\n' "$file"
  rm -f "$file"
done
[ "$found" -eq 1 ] || printf 'No Panel v2 activity journals found.\n'
'@

if ($PSCmdlet.ShouldProcess("${User}@${RouterHost}:${SshPort}", 'Remove only Panel v2 activity-YYYY-MM-DD.jsonl files')) {
    $routerShell = Get-RouterEntwareShell -RouterHost $RouterHost -SshPort $SshPort -RouterUser $User
    Write-Host "SSH shell: $($routerShell.Description)"
    $sshResult = Invoke-RouterEntwareScript -RouterHost $RouterHost -SshPort $SshPort -RouterUser $User -RouterShell $routerShell -RemoteScript $remoteScript
    $sshResult.Output | ForEach-Object { Write-Host $_ }
    if ($sshResult.ExitCode -ne 0) {
        throw "Router cleanup failed through $($routerShell.Description) (ssh exit code $($sshResult.ExitCode)). Check SSH access and that Entware /opt/bin/sh is available."
    }
}
