function Test-RouterSshEndpoint {
  param([Parameter(Mandatory)] [string]$HostAddress, [Parameter(Mandatory)] [int]$Port)
  $client = [Net.Sockets.TcpClient]::new()
  try {
    $pending = $client.BeginConnect($HostAddress, $Port, $null, $null)
    if (-not $pending.AsyncWaitHandle.WaitOne(900)) { return $false }
    $client.EndConnect($pending)
    $stream = $client.GetStream()
    $stream.ReadTimeout = 1500
    $buffer = [byte[]]::new(128)
    $count = $stream.Read($buffer, 0, $buffer.Length)
    return $count -ge 4 -and [Text.Encoding]::ASCII.GetString($buffer, 0, $count).StartsWith('SSH-')
  } catch { return $false }
  finally { $client.Close() }
}

function Resolve-RouterHost {
  [CmdletBinding()]
  param([string]$RouterHost, [int]$SshPort = 1992)

  if ($RouterHost) {
    if (-not (Test-RouterSshEndpoint -HostAddress $RouterHost -Port $SshPort)) {
      throw "No SSH endpoint responds at ${RouterHost}:$SshPort. Check the address and port."
    }
    Write-Host "Verified router SSH candidate: ${RouterHost}:$SshPort"
    return $RouterHost
  }

  $candidates = [Collections.Generic.List[string]]::new()
  foreach ($config in @(Get-NetIPConfiguration -ErrorAction SilentlyContinue)) {
    foreach ($gateway in @($config.IPv4DefaultGateway)) {
      if ($gateway -and $gateway.NextHop -and -not $candidates.Contains($gateway.NextHop)) { $candidates.Add($gateway.NextHop) }
    }
  }
  foreach ($neighbor in @(Get-NetNeighbor -AddressFamily IPv4 -ErrorAction SilentlyContinue)) {
    if ($neighbor.State -notin @('Reachable', 'Stale', 'Delay', 'Probe')) { continue }
    if ($neighbor.IPAddress -and -not $candidates.Contains($neighbor.IPAddress)) { $candidates.Add($neighbor.IPAddress) }
  }

  $verified = [Collections.Generic.List[string]]::new()
  foreach ($candidate in @($candidates | Select-Object -First 64)) {
    $address = $null
    if (-not [Net.IPAddress]::TryParse($candidate, [ref]$address) -or $address.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetwork) { continue }
    if ($address.IsIPv6LinkLocal -or $candidate -match '^(0\.|127\.|169\.254\.|22[4-9]\.|23[0-9]\.|24[0-9]\.|25[0-5]\.)') { continue }
    if (Test-RouterSshEndpoint -HostAddress $candidate -Port $SshPort) { $verified.Add($candidate) }
  }
  if ($verified.Count -eq 0) { throw "No router SSH candidate was found on port $SshPort. Run again with -RouterHost <IPv4>." }
  if ($verified.Count -eq 1) {
    Write-Host "Verified router SSH candidate: $($verified[0]):$SshPort"
    return $verified[0]
  }
  Write-Host 'Several SSH candidates were found:'
  for ($i = 0; $i -lt $verified.Count; $i++) { Write-Host "  $($i + 1). $($verified[$i]):$SshPort" }
  $choice = Read-Host "Choose address (1-$($verified.Count))"
  $number = 0
  if (-not [int]::TryParse($choice, [ref]$number) -or $number -lt 1 -or $number -gt $verified.Count) { throw 'Invalid router address selection.' }
  return $verified[$number - 1]
}

function Get-RouterEntwareShell {
  [CmdletBinding()]
  param(
    [Parameter(Mandatory)] [string]$RouterHost,
    [Parameter(Mandatory)] [int]$SshPort,
    [Parameter(Mandatory)] [string]$RouterUser,
    [string]$SshCommand = 'ssh'
  )

  # Probe the exact command and stdin transport that deployment will use.
  # Never send the caller's deployment script during shell detection.
  $marker = '__ADGUARD_VPN_PANEL_ENTWARE_SHELL__'
  $probeScript = "printf '%s\n' '$marker'`n#"
  $previousErrorActionPreference = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    foreach ($candidate in @(
      [pscustomobject]@{ Command = '/opt/bin/sh'; Description = 'direct BusyBox/Entware shell (/opt/bin/sh)' },
      [pscustomobject]@{ Command = 'exe sh'; Description = 'native Keenetic CLI via exe sh' }
    )) {
      $probeOutput = @($probeScript | & $SshCommand -T -p $SshPort "${RouterUser}@${RouterHost}" $candidate.Command 2>&1)
      $probeExitCode = $LASTEXITCODE
      # Keenetic CLI may prefix stdout with an ANSI erase-line sequence (ESC[K).
      $cleanOutput = @($probeOutput | ForEach-Object { $_.ToString() -replace '\x1B\[[0-?]*[ -/]*[@-~]', '' })
      if ($probeExitCode -eq 0 -and @($cleanOutput | Where-Object { $_.Trim() -eq $marker }).Count -gt 0) {
        return $candidate
      }
    }
  } finally {
    $ErrorActionPreference = $previousErrorActionPreference
  }
  throw "SSH did not provide a working Entware shell through /opt/bin/sh or Keenetic 'exe sh' at ${RouterUser}@${RouterHost}:$SshPort. Check the router login, Entware, and SSH shell type."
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
  $previousErrorActionPreference = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $output = @($transportScript | & $SshCommand -T -p $SshPort "${RouterUser}@${RouterHost}" $RouterShell.Command 2>&1)
  } finally {
    $ErrorActionPreference = $previousErrorActionPreference
  }
  [pscustomobject]@{ Output = $output; ExitCode = $LASTEXITCODE }
}
