$ErrorActionPreference = 'Stop'
$root = Join-Path $PSScriptRoot '..'
foreach ($name in @('router-shell.ps1', 'install-panel-v4.ps1', 'installer/prepare.ps1', 'installer/deploy.ps1')) {
  $path = Join-Path $root $name
  $tokens = $null
  $errors = $null
  [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$errors) | Out-Null
  if ($errors.Count -ne 0) { throw "PowerShell syntax failed for ${name}: $($errors[0])" }
}
'Installer PowerShell syntax fixtures passed'
