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

function Set-PanelVerifierPayload {
  param([string]$ScriptText, [string]$Machine, [string]$ElfHeader)
  $arch = switch -Regex ($Machine) {
    '^mips' {
      # First six ELF bytes include class and byte order.
      if ($ElfHeader -ceq 'f0VMRgEB') { 'mipsle' }
      elseif ($ElfHeader -ceq 'f0VMRgEC') { 'mips' }
      else { throw 'Cannot determine MIPS byte order from Entware BusyBox.' }
    }
    '^(arm64|aarch64)$' { if ($ElfHeader -ceq 'f0VMRgEB') { 'arm' } elseif ($ElfHeader -ceq 'f0VMRgIB') { 'arm64' } else { throw 'Unsupported ARM ELF' } }
    '^armv[5-8].*l$' { if ($ElfHeader -cne 'f0VMRgEB') { throw 'Unsupported ELF class or byte order' }; 'arm' }
    '^x86_64$' { if ($ElfHeader -cne 'f0VMRgIB') { throw 'Unsupported ELF class or byte order' }; 'amd64' }
    default { throw "Unsupported machine: $Machine" }
  }
  $file = Join-Path $PSScriptRoot "verifier/bin/$arch.gz"
  $bytes = [IO.File]::ReadAllBytes($file)
  $stream = [IO.MemoryStream]::new($bytes)
  $gzip = [IO.Compression.GZipStream]::new($stream,[IO.Compression.CompressionMode]::Decompress)
  try {
    $header = [byte[]]::new(20)
    for ($i=0; $i -lt $header.Length; $i++) {
      $byte = $gzip.ReadByte()
      if ($byte -lt 0) { throw 'Truncated verifier header' }
      $header[$i] = $byte
    }
    $machineId = if ($header[5] -eq 2) { 256*$header[18]+$header[19] } else { 256*$header[19]+$header[18] }
    $expected = @{mipsle=8; mips=8; arm=40; arm64=183; amd64=62}
    if ([Convert]::ToBase64String($header,0,6) -cne $ElfHeader -or $machineId -ne $expected[$arch]) {
      throw "Incompatible verifier ELF for $arch"
    }
    $gzip.CopyTo([IO.Stream]::Null)
  } finally { $gzip.Dispose(); $stream.Dispose() }
  $data = [Convert]::ToBase64String($bytes,[Base64FormattingOptions]::InsertLineBreaks).Replace("`r",'')
  return $ScriptText.Replace('__PANEL_ARCH__',$arch).Replace('__PANEL_VERIFY_GZ__',$data)
}

function New-RouterSingleSessionTransport {
  param(
    [Parameter(Mandatory)] [string]$RemoteScript,
    [string]$ShellPath = '/opt/bin/sh',
    [string]$Base64Path = '/opt/bin/base64'
  )
  $normalized = $RemoteScript.Replace([string][char]13 + [char]10, [string][char]10).Replace([string][char]13, [string][char]10)
  $encoded = [Convert]::ToBase64String([Text.UTF8Encoding]::new($false).GetBytes($normalized))
  $lines = [Collections.Generic.List[string]]::new()
  $lines.Add("$Base64Path -d <<'ADGUARD_INSTALL' | $ShellPath")
  for ($offset = 0; $offset -lt $encoded.Length; $offset += 96) {
    $lines.Add($encoded.Substring($offset, [Math]::Min(96, $encoded.Length - $offset)))
  }
  $lines.Add('ADGUARD_INSTALL')
  $lines.Add('#')
  return [string]::Join([char]10, $lines)
}

function Invoke-RouterSessionProcess {
  param(
    [Parameter(Mandatory)] [string]$CommandPath,
    [Parameter(Mandatory)] [string]$Arguments,
    [Parameter(Mandatory)] [string]$RemoteScript,
    [string]$ShellPath = '/opt/bin/sh',
    [string]$Base64Path = '/opt/bin/base64'
  )

  $start = [Diagnostics.ProcessStartInfo]::new()
  $start.FileName = $CommandPath
  $start.Arguments = $Arguments
  $start.UseShellExecute = $false
  $start.CreateNoWindow = $false
  $start.RedirectStandardInput = $true
  $start.RedirectStandardOutput = $true
  # Keep SSH stderr attached to the console so the password and host-key
  # prompts remain visible and OpenSSH can read the password from the console.
  $start.RedirectStandardError = $false
  $start.StandardOutputEncoding = [Text.Encoding]::UTF8
  $process = [Diagnostics.Process]::new()
  $process.StartInfo = $start
  $output = [Collections.Generic.List[string]]::new()
  $ready = $false
  $started = $false
  try {
    if (-not $process.Start()) { throw 'SSH process did not start.' }
    $started = $true
    $nonce = [Guid]::NewGuid().ToString('N')
    $marker = "__ADGUARD_SHELL_READY_${nonce}__"
    $left = '__ADGUARD_SHELL_READY_'
    $right = "${nonce}__"
    $lineTask = $process.StandardOutput.ReadLineAsync()
    for ($attempt = 0; $attempt -lt 40 -and -not $ready -and -not $process.HasExited; $attempt++) {
      # Repeating exec sh is harmless in Entware and covers a command sent
      # before the Keenetic CLI is ready after password authentication.
      $process.StandardInput.Write("exec sh`n")
      $process.StandardInput.Write("[ -x $ShellPath ] && printf '%s%s|%s|%s\n' '$left' '$right' `"`$(uname -m)`" `"`$(dd if=/opt/bin/busybox bs=6 count=1 2>/dev/null | $Base64Path)`"`n")
      $process.StandardInput.Flush()
      $deadline = [DateTime]::UtcNow.AddSeconds(3)
      while (-not $ready -and [DateTime]::UtcNow -lt $deadline) {
        if (-not $lineTask.Wait(100)) {
          if ($process.HasExited) { break }
          continue
        }
        $line = $lineTask.Result
        if ($null -eq $line) { break }
        $output.Add($line)
        if ($line.Contains($marker)) { $ready = $true; break }
        $lineTask = $process.StandardOutput.ReadLineAsync()
      }
    }
    if (-not $ready) {
      throw 'Entware shell did not confirm entry within this SSH session; no installer payload was sent.'
    }
    if ($RemoteScript.Contains('__PANEL_VERIFY_GZ__')) {
      $fields = $line.Substring($line.IndexOf($marker) + $marker.Length).Split('|')
      if ($fields.Length -ne 3) { throw 'Router architecture probe failed' }
      $RemoteScript = Set-PanelVerifierPayload $RemoteScript $fields[1] $fields[2]
    }
    $transport = New-RouterSingleSessionTransport -RemoteScript $RemoteScript -ShellPath $ShellPath -Base64Path $Base64Path
    $process.StandardInput.Write($transport + "`n")
    $process.StandardInput.Close()
    $lineTask = $process.StandardOutput.ReadLineAsync()
    while ($true) {
      $line = $lineTask.GetAwaiter().GetResult()
      if ($null -eq $line) { break }
      $output.Add($line)
      $lineTask = $process.StandardOutput.ReadLineAsync()
    }
    $process.WaitForExit()
    return [pscustomobject]@{ Output = @($output); ExitCode = $process.ExitCode; ShellReady = $true }
  } catch {
    if ($started -and -not $process.HasExited) { $process.Kill() }
    $output.Add("ERROR: $($_.Exception.Message)")
    return [pscustomobject]@{ Output = @($output); ExitCode = 1; ShellReady = $false }
  } finally {
    $process.Dispose()
  }
}

function Invoke-RouterSingleSessionScript {
  [CmdletBinding()]
  param(
    [Parameter(Mandatory)] [string]$RouterHost,
    [Parameter(Mandatory)] [int]$SshPort,
    [Parameter(Mandatory)] [string]$RouterUser,
    [Parameter(Mandatory)] [string]$RemoteScript,
    [string]$SshCommand = 'ssh'
  )

  $ssh = (Get-Command $SshCommand -CommandType Application -ErrorAction Stop).Source
  $arguments = "-o NumberOfPasswordPrompts=1 -o ConnectionAttempts=1 -T -p $SshPort ${RouterUser}@${RouterHost}"
  Invoke-RouterSessionProcess -CommandPath $ssh -Arguments $arguments -RemoteScript $RemoteScript
}
