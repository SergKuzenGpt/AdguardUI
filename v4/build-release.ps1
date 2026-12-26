param([Parameter(Mandatory)][string]$Tag, [Parameter(Mandatory)][string]$OutputDirectory)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'installer/deploy.ps1')
$package = New-DeployScript -Root $PSScriptRoot -Package
if ($Tag -cnotmatch '^v(0|[1-9][0-9]{0,5})(\.(0|[1-9][0-9]{0,5})){2}$' -or $Tag -cne "v$($package.version)") {
  throw 'Stable tag must match VERSION'
}
$history = Get-Content -Raw (Join-Path $PSScriptRoot 'panel/web/version-history.json') | ConvertFrom-Json
if ($history.current_version -ne $package.version -or $history.releases[0].version -ne $package.version) { throw 'Release history mismatch' }
$dir = [IO.Directory]::CreateDirectory($OutputDirectory).FullName
$package.verifiers = [ordered]@{}
foreach ($arch in 'mipsle','mips','arm','arm64','amd64') {
  $src = Join-Path $PSScriptRoot "verifier/bin/$arch.gz"
  $asset = Join-Path $dir "verify-$arch.gz"
  Copy-Item -LiteralPath $src -Destination $asset -Force
  $package.verifiers[$arch] = (Get-FileHash -LiteralPath $asset -Algorithm SHA256).Hash.ToLowerInvariant()
}
$file = Join-Path $dir 'panel.json'
[IO.File]::WriteAllText($file, ($package | ConvertTo-Json -Compress -Depth 5))
if ((Get-Item $file).Length -gt 2097152) { throw 'Package exceeds protocol limit' }
[IO.File]::WriteAllText((Join-Path $dir 'notes.md'),$history.releases[0].summary)

# The Windows entry point and all its dependencies live together at the ZIP root.
$zipPath = Join-Path $dir "AdguardUI-$Tag.zip"
$stream = [IO.File]::Create($zipPath)
try {
  $archive = [IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create)
  try {
    $probe = Join-Path $PSScriptRoot '../diagnostics/update-resources-readonly.sh'
    [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive,$probe,'diagnostics/update-resources-readonly.sh') | Out-Null
    $parts = @('install-panel-v4.cmd','install-panel-v4.ps1','router-shell.ps1','VERSION','release-public.pem',
      'verifier/LICENSE','README.md','CHANGELOG.md','RELEASING.md','ROADMAP.md')
    foreach ($folder in 'installer','diagnostics','panel','verifier/bin') {
      $parts += Get-ChildItem (Join-Path $PSScriptRoot $folder) -Recurse -File | ForEach-Object {
        [IO.Path]::GetRelativePath($PSScriptRoot,$_.FullName).Replace('\','/')
      }
    }
    foreach ($name in $parts) {
      $src = Join-Path $PSScriptRoot $name
      if ($name.EndsWith('.cmd')) {
        $entry = $archive.CreateEntry($name).Open()
        try {
          $bytes = [Text.Encoding]::ASCII.GetBytes([IO.File]::ReadAllText($src).Replace("`r",'').Replace("`n","`r`n"))
          $entry.Write($bytes,0,$bytes.Length)
        } finally { $entry.Dispose() }
      } else {
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive,$src,$name) | Out-Null
      }
    }
  } finally { $archive.Dispose() }
} finally { $stream.Dispose() }
