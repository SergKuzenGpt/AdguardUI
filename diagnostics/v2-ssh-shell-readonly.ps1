param(
  [string]$RouterHost = '192.168.7.7',
  [int]$SshPort = 1992,
  [string]$RouterUser = 'admin'
)

# Read-only reproduction of the shell probes used by v2/router-shell.ps1.
# Prints results only; does not create files or change router configuration.
$marker = '__ADGUARD_VPN_PANEL_ENTWARE_SHELL__'
$probeScript = "printf '%s\n' '$marker'`n#"
$previousErrorActionPreference = $ErrorActionPreference
$ErrorActionPreference = 'Continue'

try {
  foreach ($candidate in @('/opt/bin/sh', 'exe sh')) {
    Write-Host "=== SSH shell probe: $candidate ==="
    $probeOutput = @($probeScript | & ssh -T -p $SshPort "${RouterUser}@${RouterHost}" $candidate 2>&1)
    $probeExitCode = $LASTEXITCODE
    $markerFound = @($probeOutput | Where-Object { $_.ToString().Trim() -eq $marker }).Count -gt 0
    Write-Host "exit code: $probeExitCode; marker found: $markerFound"
    foreach ($line in $probeOutput) {
      $value = $line.ToString()
      Write-Host "output: $value"
      if ($value.Contains($marker)) {
        $codes = @($value.ToCharArray() | ForEach-Object { '{0:X4}' -f [int]$_ }) -join ' '
        Write-Host "output character codes: $codes"
      }
    }
  }
} finally {
  $ErrorActionPreference = $previousErrorActionPreference
}
