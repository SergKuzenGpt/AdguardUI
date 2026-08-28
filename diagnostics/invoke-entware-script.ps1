[CmdletBinding()]
param(
  [Parameter(Mandatory)]
  [string]$ScriptPath,
  [string]$RouterHost = '192.168.7.7',
  [int]$SshPort = 1992,
  [string]$RouterUser = 'admin'
)

$ErrorActionPreference = 'Stop'
$RouterUser = $RouterUser.Trim()
if ($RouterUser -notmatch '^[A-Za-z0-9_-]+$') { throw 'RouterUser may contain only letters, numbers, underscores, and hyphens.' }
$resolvedScript = Resolve-Path -LiteralPath $ScriptPath -ErrorAction Stop
if (-not (Test-Path -LiteralPath $resolvedScript -PathType Leaf)) { throw "Diagnostic script is not a file: $ScriptPath" }

. (Join-Path $PSScriptRoot 'router-shell.ps1')
$routerShell = Get-RouterEntwareShell -RouterHost $RouterHost -SshPort $SshPort -RouterUser $RouterUser
Write-Host "SSH shell: $($routerShell.Description)"

$remoteScript = [IO.File]::ReadAllText($resolvedScript)
$sshResult = Invoke-RouterEntwareScript -RouterHost $RouterHost -SshPort $SshPort -RouterUser $RouterUser -RouterShell $routerShell -RemoteScript $remoteScript
$sshResult.Output | Write-Output
if ($sshResult.ExitCode -ne 0) {
  throw "Diagnostic failed through $($routerShell.Description) (ssh exit code $($sshResult.ExitCode)). Check SSH access and that Entware /opt/bin/sh is available."
}
