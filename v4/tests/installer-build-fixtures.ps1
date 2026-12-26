$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$source = [IO.File]::ReadAllText((Join-Path $root 'install-panel-v4.ps1'))
$replacements = [ordered]@{
  '$root = $PSScriptRoot' = '$root = "' + $root + '"'
  '$RouterHost = Resolve-RouterHost -RouterHost $RouterHost -SshPort $SshPort' = '$RouterHost = "192.0.2.1"'
  '$result = Invoke-RouterSingleSessionScript -RouterHost $RouterHost -SshPort $SshPort -RouterUser $RouterUser -RemoteScript $remote' = '$script:capturedRemote = $remote; $result = [pscustomobject]@{ Output = @("__ADGUARD_PANEL_INSTALL_COMPLETE__"); ExitCode = 0 }'
}
foreach ($replacement in $replacements.GetEnumerator()) {
  if (-not $source.Contains($replacement.Key)) { throw "Installer test anchor missing: $($replacement.Key)" }
  $source = $source.Replace($replacement.Key, $replacement.Value)
}
& ([scriptblock]::Create($source)) -RouterHost '192.0.2.1' -RouterUser 'admin' -SshPort 1992 | Out-Null
if ($script:capturedRemote -notmatch 'vpn.cgi\?panel-health') { throw 'Panel health check missing' }
. (Join-Path $root 'installer/deploy.ps1')
$RouterHost='192.0.2.1'
$deploy = New-DeployScript -RouterUser admin -Root $root
$match = [regex]::Match($deploy, 'backend/panel-update.sh" <<''PANEL_FILE''\n([A-Za-z0-9+/=]+)')
if (!$match.Success) { throw 'Update bootstrap not staged' }
$worker = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($match.Groups[1].Value))
if ($worker -match '__BIND__|__LAYOUT__|__PUBLIC_KEY__' -or !$worker.Contains('host=192.0.2.1:8088') -or !$worker.Contains('web/app.js 644 /opt/share/www/vpn-panel/app.js')) { throw 'Invalid updater template' }
$key = [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $root 'release-public.pem')))
if (!$worker.Contains($key)) { throw 'Trusted release key missing' }
if (-not $script:capturedRemote) { throw 'Combined remote script was not assembled.' }
if (($script:capturedRemote.Split([string[]]@('Installer cleanup: space before'), [StringSplitOptions]::None)).Length -ne 2 -or
    $script:capturedRemote.IndexOf('Installer cleanup: space before') -gt $script:capturedRemote.IndexOf('CLI_STATUS=')) { throw 'Expected one cleanup before CLI status.' }
if ($script:capturedRemote -notmatch 'http://192\.0\.2\.1:8088/vpn-panel/') { throw 'Panel HTTP verification is missing.' }
$version = [IO.File]::ReadAllText((Join-Path $root 'VERSION')).Trim()
if ($script:capturedRemote -notmatch ('current_version.*' + [regex]::Escape($version))) { throw 'Release history HTTP verification is missing.' }
if ($script:capturedRemote -notmatch 'ADGUARD_PREPARE' -or $script:capturedRemote -notmatch 'ADGUARD_DEPLOY') { throw 'Preparation or deployment stage is missing.' }
$bash = Get-Command bash -ErrorAction SilentlyContinue
$bashPath = if ($bash -and $bash.Source -notmatch '\\WindowsApps\\bash\.exe$') { $bash.Source } elseif (Test-Path -LiteralPath 'C:\Program Files\Git\bin\bash.exe') { 'C:\Program Files\Git\bin\bash.exe' } else { $null }
if (-not $bashPath) { throw 'bash is required to validate generated shell syntax.' }
. (Join-Path $root 'router-shell.ps1')
foreach ($case in @('mips f0VMRgEC mips','aarch64 f0VMRgEB arm','aarch64 f0VMRgIB arm64','x86_64 f0VMRgIB amd64')) {
  $machine,$header,$arch = $case.Split(' ')
  if ((Set-PanelVerifierPayload '__PANEL_ARCH__' $machine $header) -cne $arch) { throw "Wrong verifier for $case" }
}
foreach ($case in @('mips f0VMRgIB','armv7l f0VMRgEC','x86_64 f0VMRgEB')) {
  $machine,$header = $case.Split(' ')
  $rejected=$false
  try { Set-PanelVerifierPayload '__PANEL_ARCH__' $machine $header | Out-Null } catch { $rejected=$true }
  if (!$rejected) { throw "Expected incompatible ELF rejection for $case" }
}
$expanded = Set-PanelVerifierPayload $script:capturedRemote 'mips' 'f0VMRgEB'
if (!$expanded.Contains('export PANEL_ARCH=mipsle') -or $expanded.Contains('__PANEL_VERIFY_GZ__')) { throw 'MIPS little-endian payload missing' }
$encodedVerifier = ($expanded.Split([string[]]@("<<'PANEL_BINARY'`n"),[StringSplitOptions]::None)[1] -split "`nPANEL_BINARY`n")[0]
$compressed = [IO.MemoryStream]::new([Convert]::FromBase64String($encodedVerifier))
$gz = [IO.Compression.GZipStream]::new($compressed,[IO.Compression.CompressionMode]::Decompress)
try {
  $elf = [byte[]]::new(20)
  for ($i = 0; $i -lt 20; $i++) { $elf[$i] = $gz.ReadByte() }
  if ([Convert]::ToBase64String($elf,0,6) -cne 'f0VMRgEB' -or $elf[18] -ne 8) { throw 'Expected MIPSLE ELF' }
} finally { $gz.Dispose(); $compressed.Dispose() }
$expanded | & $bashPath -n -
if ($LASTEXITCODE -ne 0) { throw 'Combined remote shell syntax failed.' }
$failureSource = $source.Replace('Output = @("__ADGUARD_PANEL_INSTALL_COMPLETE__"); ExitCode = 0', 'Output = @("SSH disconnected"); ExitCode = 255')
if ($failureSource -eq $source) { throw 'Failed to set up disconnected SSH fixture.' }
$failedAsExpected = $false
try {
  & ([scriptblock]::Create($failureSource)) -RouterHost '192.0.2.1' -RouterUser 'admin' -SshPort 1992 | Out-Null
} catch {
  $failedAsExpected = $_.Exception.Message -match 'SSH exit code 255'
}
if (-not $failedAsExpected) { throw 'Disconnected SSH session was reported as a successful installation.' }
'Combined installer build fixtures passed'
