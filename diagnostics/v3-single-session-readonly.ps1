[CmdletBinding()]
param(
  [Parameter(Mandatory)] [string]$RouterHost,
  [int]$SshPort = 1992,
  [string]$RouterUser = 'admin'
)

$ErrorActionPreference = 'Stop'
if ($RouterHost -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { throw 'RouterHost must be an IPv4 address.' }
if ($SshPort -lt 1 -or $SshPort -gt 65535) { throw 'SshPort must be between 1 and 65535.' }
if ($RouterUser -notmatch '^[A-Za-z0-9_-]+$') { throw 'Invalid RouterUser.' }

$routerShellPath = Join-Path $PSScriptRoot '../v3/router-shell.ps1'
. $routerShellPath
$marker = '__ADGUARD_PANEL_SINGLE_SESSION_SHELL__'
$readOnlyScript = "printf '%s\n' '$marker'"
Write-Host "Read-only one-session probe: ${RouterUser}@${RouterHost}:$SshPort"
Write-Host 'This probe runs no installation or configuration commands.'
$result = Invoke-RouterSingleSessionScript -RouterHost $RouterHost -SshPort $SshPort -RouterUser $RouterUser -RemoteScript $readOnlyScript
$clean = @($result.Output | ForEach-Object { $_.ToString() -replace '\x1B\[[0-?]*[ -/]*[@-~]', '' })
$found = @($clean | Where-Object { $_.Trim() -eq $marker }).Count -gt 0
foreach ($line in $clean) { Write-Host $line }
Write-Host "SSH exit code: $($result.ExitCode); shell marker found: $found"
if (-not $found -or $result.ExitCode -ne 0) { throw 'One-session shell probe failed on this router. Inspect the SSH output before installation.' }
Write-Host 'One-session read-only probe passed.'
