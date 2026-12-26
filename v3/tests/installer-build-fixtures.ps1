$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$source = [IO.File]::ReadAllText((Join-Path $root 'install-panel-v3.ps1'))
$replacements = [ordered]@{
  '$root = $PSScriptRoot' = '$root = "' + $root + '"'
  '$RouterHost = Resolve-RouterHost -RouterHost $RouterHost -SshPort $SshPort' = '$RouterHost = "192.0.2.1"'
  '$result = Invoke-RouterSingleSessionScript -RouterHost $RouterHost -SshPort $SshPort -RouterUser $RouterUser -RemoteScript $remote' = '$script:capturedRemote = $remote; $result = [pscustomobject]@{ Output = @("__ADGUARD_PANEL_V3_INSTALL_COMPLETE__"); ExitCode = 0 }'
}
foreach ($replacement in $replacements.GetEnumerator()) {
  if (-not $source.Contains($replacement.Key)) { throw "Installer test anchor missing: $($replacement.Key)" }
  $source = $source.Replace($replacement.Key, $replacement.Value)
}
& ([scriptblock]::Create($source)) -RouterHost '192.0.2.1' -RouterUser 'admin' -SshPort 1992 | Out-Null
if (-not $script:capturedRemote) { throw 'Combined remote script was not assembled.' }
if (($script:capturedRemote.Split([string[]]@('Installer cleanup: space before'), [StringSplitOptions]::None)).Length -ne 2 -or
    $script:capturedRemote.IndexOf('Installer cleanup: space before') -gt $script:capturedRemote.IndexOf('CLI_STATUS=')) { throw 'Expected one cleanup before CLI status.' }
if ($script:capturedRemote -notmatch 'http://192\.0\.2\.1:8088/vpn-panel/') { throw 'Panel HTTP verification is missing.' }
$version = [IO.File]::ReadAllText((Join-Path $root 'VERSION')).Trim()
if ($script:capturedRemote -notmatch ('current_version.*' + [regex]::Escape($version))) { throw 'Release history HTTP verification is missing.' }
if ($script:capturedRemote -notmatch 'ADGUARD_V3_PREPARE' -or $script:capturedRemote -notmatch 'ADGUARD_V3_DEPLOY') { throw 'Preparation or deployment stage is missing.' }
$bash = Get-Command bash -ErrorAction SilentlyContinue
$bashPath = if ($bash -and $bash.Source -notmatch '\\WindowsApps\\bash\.exe$') { $bash.Source } elseif (Test-Path -LiteralPath 'C:\Program Files\Git\bin\bash.exe') { 'C:\Program Files\Git\bin\bash.exe' } else { $null }
if (-not $bashPath) { throw 'bash is required to validate generated shell syntax.' }
$script:capturedRemote | & $bashPath -n -
if ($LASTEXITCODE -ne 0) { throw 'Combined remote shell syntax failed.' }
$failureSource = $source.Replace('Output = @("__ADGUARD_PANEL_V3_INSTALL_COMPLETE__"); ExitCode = 0', 'Output = @("SSH disconnected"); ExitCode = 255')
if ($failureSource -eq $source) { throw 'Failed to set up disconnected SSH fixture.' }
$failedAsExpected = $false
try {
  & ([scriptblock]::Create($failureSource)) -RouterHost '192.0.2.1' -RouterUser 'admin' -SshPort 1992 | Out-Null
} catch {
  $failedAsExpected = $_.Exception.Message -match 'SSH exit code 255'
}
if (-not $failedAsExpected) { throw 'Disconnected SSH session was reported as a successful installation.' }
'Combined installer build fixtures passed'
