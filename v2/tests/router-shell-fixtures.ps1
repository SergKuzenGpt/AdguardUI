$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../router-shell.ps1')

$script:probeMode = 'direct'
$script:seenCommands = @()
function MockRouterSsh {
  param(
    [switch]$T,
    [int]$p,
    [Parameter(Position = 0)] [string]$Destination,
    [Parameter(Position = 1)] [string]$Command,
    [Parameter(ValueFromPipeline = $true)] [string]$InputLine
  )
  begin { $script:seenCommands += $Command; $probeInput = '' }
  process { $probeInput += $InputLine }
  end {
    $accepted = ($script:probeMode -eq 'direct' -and $Command -eq '/opt/bin/sh') -or
      ($script:probeMode -eq 'native' -and $Command -eq 'exe sh')
    if ($accepted -and $probeInput.Contains('__ADGUARD_VPN_PANEL_ENTWARE_SHELL__')) {
      $global:LASTEXITCODE = 0
      if ($script:probeMode -eq 'native') {
        "$([char]27)[K__ADGUARD_VPN_PANEL_ENTWARE_SHELL__"
      } else {
        '__ADGUARD_VPN_PANEL_ENTWARE_SHELL__'
      }
    } else {
      $global:LASTEXITCODE = 127
    }
  }
}

$direct = Get-RouterEntwareShell -RouterHost 192.0.2.1 -SshPort 222 -RouterUser root -SshCommand MockRouterSsh
if ($direct.Command -ne '/opt/bin/sh' -or @($script:seenCommands).Count -ne 1) { throw 'Direct shell detection failed.' }

$script:probeMode = 'native'
$script:seenCommands = @()
$native = Get-RouterEntwareShell -RouterHost 192.0.2.1 -SshPort 222 -RouterUser admin -SshCommand MockRouterSsh
if ($native.Command -ne 'exe sh' -or @($script:seenCommands).Count -ne 2) { throw 'Keenetic shell detection failed.' }

$script:probeMode = 'none'
$script:seenCommands = @()
$failed = $false
try {
  Get-RouterEntwareShell -RouterHost 192.0.2.1 -SshPort 222 -RouterUser root -SshCommand MockRouterSsh | Out-Null
} catch {
  $failed = $_.Exception.Message -like '*did not provide a working Entware shell*'
}
if (-not $failed -or @($script:seenCommands).Count -ne 2) { throw 'Unavailable shell must stop before deployment.' }

'Router shell fixtures passed'
