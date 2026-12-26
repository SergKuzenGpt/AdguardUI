$ErrorActionPreference = 'Stop'
$env:CGO_ENABLED = '0'
$env:GOOS = 'linux'
$env:GOMIPS = 'softfloat'
$env:GOARM = '5,softfloat'
$env:GOTOOLCHAIN = 'local'
foreach ($arch in 'mipsle','mips','arm','arm64','amd64') {
  $env:GOARCH = $arch
  $dest = Join-Path $PSScriptRoot "bin/$arch.gz"
  $tmp = [IO.Path]::GetTempFileName()
  try {
    go build -trimpath -buildvcs=false -ldflags '-s -w -buildid=' -o $tmp (Join-Path $PSScriptRoot 'main.go')
    if ($LASTEXITCODE) { throw "Build failed: $arch" }
    $bytes = [IO.File]::ReadAllBytes($tmp)
    $stream = [IO.File]::Create($dest)
    try {
      $gz = [IO.Compression.GZipStream]::new($stream,[IO.Compression.CompressionLevel]::Optimal)
      try { $gz.Write($bytes,0,$bytes.Length) } finally { $gz.Dispose() }
    } finally { $stream.Dispose() }
    Write-Output "$arch $($bytes.Length)"
  } finally { [IO.File]::Delete($tmp) }
}
