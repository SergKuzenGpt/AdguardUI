$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
. (Join-Path $root 'router-shell.ps1')
$bash = Get-Command bash -ErrorAction SilentlyContinue
$bashPath = if ($bash -and $bash.Source -notmatch '\\WindowsApps\\bash\.exe$') { $bash.Source } elseif (Test-Path -LiteralPath 'C:\Program Files\Git\bin\bash.exe') { 'C:\Program Files\Git\bin\bash.exe' } else { $null }
if (-not $bashPath) { throw 'bash is required to simulate both SSH shell modes.' }

$marker = '__ADGUARD_V3_SHELL_MODE_OK__'
$payload = "printf '%s\n' '$marker'"
$transport = New-RouterSingleSessionTransport -RemoteScript (('#' + ('x' * 1000) + "`n") + $payload) -ShellPath '/usr/bin/sh' -Base64Path '/usr/bin/base64'
$lines = $transport -split "`n"
if ($lines[0] -ne "/usr/bin/base64 -d <<'ADGUARD_V3_INSTALL' | /usr/bin/sh") { throw 'Transport must start inside the confirmed shell.' }
if (@($lines | Where-Object { $_.Length -gt 96 }).Count -ne 0) { throw 'Transport contains a line too long for the Keenetic CLI.' }

$direct = Invoke-RouterSessionProcess -CommandPath $bashPath -Arguments '-s' -RemoteScript $payload -ShellPath '/usr/bin/sh' -Base64Path '/usr/bin/base64'
if (-not $direct.ShellReady -or $direct.ExitCode -ne 0 -or @($direct.Output | Where-Object { $_.ToString().Trim() -eq $marker }).Count -ne 1) {
  throw "Direct Entware shell simulation failed: $($direct.Output -join ' | ')"
}

$nativePath = (Join-Path $PSScriptRoot 'fixtures/native-cli-sim.sh').Replace('\', '/')
$native = Invoke-RouterSessionProcess -CommandPath $bashPath -Arguments ('"' + $nativePath + '"') -RemoteScript $payload -ShellPath '/usr/bin/sh' -Base64Path '/usr/bin/base64'
if (-not $native.ShellReady -or $native.ExitCode -ne 0 -or @($native.Output | Where-Object { $_.ToString().Trim() -eq $marker }).Count -ne 1) {
  throw "Native Keenetic CLI simulation failed: $($native.Output -join ' | ')"
}

$unsupportedPath = (Join-Path $PSScriptRoot 'fixtures/unsupported-cli-sim.sh').Replace('\', '/')
$unsupported = Invoke-RouterSessionProcess -CommandPath $bashPath -Arguments ('"' + $unsupportedPath + '"') -RemoteScript $payload -ShellPath '/usr/bin/sh' -Base64Path '/usr/bin/base64'
if ($unsupported.ShellReady -or @($unsupported.Output | Where-Object { $_.ToString().Contains($marker) }).Count -ne 0) {
  throw 'Unsupported CLI must stop before installer payload.'
}

'Both one-session SSH shell mode fixtures passed'
