function Get-RouterEntwareShell {
  [CmdletBinding()]
  param(
    [Parameter(Mandatory)] [string]$RouterHost,
    [Parameter(Mandatory)] [int]$SshPort,
    [Parameter(Mandatory)] [string]$RouterUser,
    [string]$SshCommand = 'ssh'
  )

  # Do not send the caller's script during probing: native Keenetic CLI must
  # never receive Entware shell source as input.
  $marker = '__ADGUARD_VPN_PANEL_ENTWARE_SHELL__'
  $probeCommand = "/opt/bin/sh -c `"printf '$marker\n'`""
  $probeOutput = @(& $SshCommand -T -p $SshPort "${RouterUser}@${RouterHost}" $probeCommand 2>&1)
  $probeExitCode = $LASTEXITCODE
  $directShell = $probeExitCode -eq 0 -and ($probeOutput | Where-Object { $_.ToString().Trim() -eq $marker })

  if ($directShell) {
    return [pscustomobject]@{
      Command = '/opt/bin/sh'
      Description = 'direct BusyBox/Entware shell (/opt/bin/sh)'
    }
  }

  return [pscustomobject]@{
    Command = 'exe sh'
    Description = 'native Keenetic CLI via exe sh'
  }
}

function Invoke-RouterEntwareScript {
  [CmdletBinding()]
  param(
    [Parameter(Mandatory)] [string]$RouterHost,
    [Parameter(Mandatory)] [int]$SshPort,
    [Parameter(Mandatory)] [string]$RouterUser,
    [Parameter(Mandatory)] [object]$RouterShell,
    [Parameter(Mandatory)] [string]$RemoteScript,
    [string]$SshCommand = 'ssh'
  )

  $normalizedScript = $RemoteScript.Replace("`r`n", "`n").Replace("`r", "`n")
  $encodedScript = [Convert]::ToBase64String([Text.UTF8Encoding]::new($false).GetBytes($normalizedScript))
  # PowerShell appends CRLF to native-command pipeline input.  The final
  # comment absorbs that CR, while base64 preserves every script byte.
  $transportScript = "/opt/bin/base64 -d <<'ADGUARD_VPN_PANEL_SCRIPT' | /opt/bin/sh`n$encodedScript`nADGUARD_VPN_PANEL_SCRIPT`n#"
  $output = @($transportScript | & $SshCommand -T -p $SshPort "${RouterUser}@${RouterHost}" $RouterShell.Command 2>&1)
  [pscustomobject]@{ Output = $output; ExitCode = $LASTEXITCODE }
}
