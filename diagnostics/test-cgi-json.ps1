[CmdletBinding()]
param(
  [string]$RouterAddress = '192.168.7.7',
  [ValidateRange(1, 65535)]
  [int]$Port = 8088,
  [ValidateRange(1, 120)]
  [int]$TimeoutSec = 30
)

$ErrorActionPreference = 'Stop'
$baseUrl = "http://${RouterAddress}:$Port/cgi-bin/vpn.cgi"
$tests = @(
  @{ Name = 'status'; Query = 'action=status'; ExpectedOk = $true },
  @{ Name = 'mode_get'; Query = 'action=mode_get'; ExpectedOk = $true },
  @{ Name = 'locations_get'; Query = 'action=locations_get'; ExpectedOk = $true },
  @{ Name = 'bootstrap'; Query = 'action=bootstrap'; ExpectedOk = $true },
  @{ Name = 'unknown action'; Query = 'action=codex_invalid_action'; ExpectedOk = $false; ExpectedCode = 'INVALID_ACTION' },
  @{ Name = 'multiline, quote, and backslash error escaping'; Method = 'Post'; Body = 'action=codex%0A%22%5C'; ExpectedOk = $false; ExpectedCode = 'INVALID_ACTION' },
  @{ Name = 'GET rejected for favorites_add'; Query = 'action=favorites_add'; ExpectedOk = $false; ExpectedCode = 'METHOD_NOT_ALLOWED' }
)

$failures = 0

foreach ($test in $tests) {
  $method = if ($test.Method) { $test.Method } else { 'Get' }
  $uri = if ($test.Query) { "$baseUrl`?$($test.Query)" } else { $baseUrl }
  try {
    $request = @{
      Uri = $uri
      Method = $method
      TimeoutSec = $TimeoutSec
      UseBasicParsing = $true
    }
    if ($test.Body) {
      $request.Body = $test.Body
      $request.ContentType = 'application/x-www-form-urlencoded'
    }
    $response = Invoke-WebRequest @request
    $contentType = [string]$response.Headers['Content-Type']
    $payload = $response.Content | ConvertFrom-Json

    if ($contentType -notmatch '^application/json') {
      throw "Content-Type is '$contentType', expected application/json"
    }
    if ([bool]$payload.ok -ne [bool]$test.ExpectedOk) {
      throw "ok=$($payload.ok), expected $($test.ExpectedOk)"
    }
    if ($test.ExpectedCode -and $payload.error.code -ne $test.ExpectedCode) {
      throw "error.code=$($payload.error.code), expected $($test.ExpectedCode)"
    }

    $summary = if ($payload.ok) {
      "ok action=$($payload.action)"
    } else {
      "error action=$($payload.action) code=$($payload.error.code)"
    }
    Write-Output "PASS $($test.Name): $summary"
  } catch {
    $failures++
    Write-Output "FAIL $($test.Name): $($_.Exception.Message)"
  }
}

if ($failures -gt 0) {
  Write-Output "CGI JSON check finished with $failures failure(s)."
  exit 1
}

Write-Output 'CGI JSON check: PASS'
