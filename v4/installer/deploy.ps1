function New-DeployScript {
  param([string]$RouterUser, [string]$Root, [switch]$Package)
  $root = $Root
$cliHome = if ($RouterUser -eq 'root') { '/opt/root' } else { "/opt/home/$RouterUser" }
$installFiles = [ordered]@{
  'cgi/adguard-vpn-api.cgi' = @{ Source = Join-Path $root 'panel/cgi/adguard-vpn-api.cgi'; Target = '/opt/share/www/cgi-bin/vpn.cgi'; Mode = 755 }
  'backend/exclusions-sync.sh' = @{ Source = Join-Path $root 'panel/backend/exclusions-sync.sh'; Target = '/opt/share/www/cgi-bin/exclusions-sync.sh'; Mode = 755 }
  'backend/exclusions-url.sh' = @{ Source = Join-Path $root 'panel/backend/exclusions-url.sh'; Target = '/opt/share/www/cgi-bin/exclusions-url.sh'; Mode = 644 }
  'backend/cli-output.sh' = @{ Source = Join-Path $root 'panel/backend/cli-output.sh'; Target = '/opt/share/www/cgi-bin/cli-output.sh'; Mode = 644 }
  'backend/cli-update.sh' = @{ Source = Join-Path $root 'panel/backend/cli-update.sh'; Target = '/opt/share/www/cgi-bin/cli-update.sh'; Mode = 755 }
  'backend/vpn-recovery.sh' = @{ Source = Join-Path $root 'panel/backend/vpn-recovery.sh'; Target = '/opt/share/www/cgi-bin/vpn-recovery.sh'; Mode = 755 }
  'backend/vpn-recovery-common.sh' = @{ Source = Join-Path $root 'panel/backend/vpn-recovery-common.sh'; Target = '/opt/share/www/cgi-bin/vpn-recovery-common.sh'; Mode = 644 }
  'backend/snapshot-refresh.sh' = @{ Source = Join-Path $root 'panel/backend/snapshot-refresh.sh'; Target = '/opt/share/www/cgi-bin/snapshot-worker.sh'; Mode = 755 }
  'backend/panel-tick.sh' = @{ Source = Join-Path $root 'panel/backend/panel-tick.sh'; Target = '/opt/share/www/cgi-bin/snapshot-refresh.sh'; Mode = 755 }
  'backend/snapshot-refresh-common.sh' = @{ Source = Join-Path $root 'panel/backend/snapshot-refresh-common.sh'; Target = '/opt/share/www/cgi-bin/snapshot-refresh-common.sh'; Mode = 644 }
  'diagnostics/exclusions-sync-verify-readonly.sh' = @{ Source = Join-Path $root 'diagnostics/exclusions-sync-verify-readonly.sh'; Target = '/opt/var/adguard-vpn-panel/verify-lists.sh'; Mode = 700 }
  'diagnostics/vpn-recovery-verify-readonly.sh' = @{ Source = Join-Path $root 'diagnostics/vpn-recovery-verify-readonly.sh'; Target = '/opt/var/adguard-vpn-panel/verify-vpn-recovery.sh'; Mode = 700 }
  'backend/panel-update.sh' = @{ Source = Join-Path $root 'panel/backend/panel-update.sh'; Target = '/opt/var/adguard-vpn-panel/panel-update.sh'; Mode = 700 }
  'web/index.html' = @{ Source = Join-Path $root 'panel/web/index.html'; Target = '/opt/share/www/vpn-panel/index.html'; Mode = 644 }
  'web/app.js' = @{ Source = Join-Path $root 'panel/web/app.js'; Target = '/opt/share/www/vpn-panel/app.js'; Mode = 644 }
  'web/style.css' = @{ Source = Join-Path $root 'panel/web/style.css'; Target = '/opt/share/www/vpn-panel/style.css'; Mode = 644 }
  'web/version-history.json' = @{ Source = Join-Path $root 'panel/web/version-history.json'; Target = '/opt/share/www/vpn-panel/version-history.json'; Mode = 644 }
}

$installFiles['backend/panel-verify'] = @{ Target = '/opt/var/adguard-vpn-panel/panel-verify'; Mode = 700 }
$payload = [ordered]@{}
$layout = foreach ($entry in $installFiles.GetEnumerator()) {
  "$($entry.Key) $($entry.Value.Mode) $($entry.Value.Target)"
}
$sourceFiles = [ordered]@{}
foreach ($item in $installFiles.GetEnumerator()) { if ($item.Key -ne 'backend/panel-verify') { $sourceFiles[$item.Key] = $item.Value.Source } }

foreach ($file in $sourceFiles.Values) {
  if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing source file: $file" }
}

$bash = Get-Command bash -ErrorAction SilentlyContinue
$bashPath = if ($bash -and $bash.Source -notmatch '\\WindowsApps\\bash\.exe$') { $bash.Source } elseif (Test-Path -LiteralPath 'C:\Program Files\Git\bin\bash.exe') { 'C:\Program Files\Git\bin\bash.exe' } else { $null }
$cgiSource = [IO.File]::ReadAllText($sourceFiles['cgi/adguard-vpn-api.cgi']).Replace("`r`n", "`n").Replace("`r", "`n")
$workerSource = [IO.File]::ReadAllText($sourceFiles['backend/exclusions-sync.sh']).Replace("`r`n", "`n").Replace("`r", "`n")
$urlHelperSource = [IO.File]::ReadAllText($sourceFiles['backend/exclusions-url.sh']).Replace("`r`n", "`n").Replace("`r", "`n")
$cliOutputSource = [IO.File]::ReadAllText($sourceFiles['backend/cli-output.sh']).Replace("`r`n", "`n").Replace("`r", "`n")
$cliUpdateSource = [IO.File]::ReadAllText($sourceFiles['backend/cli-update.sh']).Replace("`r`n", "`n").Replace("`r", "`n")
$recoverySource = [IO.File]::ReadAllText($sourceFiles['backend/vpn-recovery.sh']).Replace("`r`n", "`n").Replace("`r", "`n")
$recoveryCommonSource = [IO.File]::ReadAllText($sourceFiles['backend/vpn-recovery-common.sh']).Replace("`r`n", "`n").Replace("`r", "`n")
$verifySource = [IO.File]::ReadAllText($sourceFiles['diagnostics/exclusions-sync-verify-readonly.sh']).Replace("`r`n", "`n").Replace("`r", "`n")
$vpnVerifySource = [IO.File]::ReadAllText($sourceFiles['diagnostics/vpn-recovery-verify-readonly.sh']).Replace("`r`n", "`n").Replace("`r", "`n")
if ($bashPath) {
  $cgiSource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local CGI syntax check failed.' }
  $workerSource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local exclusions worker syntax check failed.' }
  $urlHelperSource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local exclusions URL helper syntax check failed.' }
  $cliOutputSource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local CLI output helper syntax check failed.' }
  $cliUpdateSource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local CLI update worker syntax check failed.' }
  $recoverySource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local VPN recovery worker syntax check failed.' }
  $recoveryCommonSource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local VPN recovery helper syntax check failed.' }
  $verifySource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local exclusions verification syntax check failed.' }
  $vpnVerifySource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local VPN recovery verification syntax check failed.' }
}

$remote = [System.Collections.Generic.List[string]]::new()
$remote.Add('#!/opt/bin/sh')
$remote.Add('set -eu')
$remote.Add('PATH=/opt/bin:/opt/sbin:/bin:/sbin:/usr/bin:/usr/sbin')
$remote.Add('STAGE="$(mktemp -d /tmp/adguard-vpn-panel.XXXXXX)"')
$remote.Add('WEB_DIR=/opt/share/www/vpn-panel')
$remote.Add('CGI_FILE=/opt/share/www/cgi-bin/vpn.cgi')
$remote.Add('WORKER_FILE=/opt/share/www/cgi-bin/exclusions-sync.sh')
$remote.Add('URL_HELPER_FILE=/opt/share/www/cgi-bin/exclusions-url.sh')
$remote.Add('CLI_OUTPUT_HELPER_FILE=/opt/share/www/cgi-bin/cli-output.sh')
$remote.Add('CLI_UPDATE_FILE=/opt/share/www/cgi-bin/cli-update.sh')
$remote.Add('RECOVERY_FILE=/opt/share/www/cgi-bin/vpn-recovery.sh')
$remote.Add('RECOVERY_COMMON_FILE=/opt/share/www/cgi-bin/vpn-recovery-common.sh')
$remote.Add('SNAPSHOT_FILE=/opt/share/www/cgi-bin/snapshot-refresh.sh')
$remote.Add('SNAPSHOT_COMMON_FILE=/opt/share/www/cgi-bin/snapshot-refresh-common.sh')
$remote.Add("CLI_HOME='$cliHome'")
$remote.Add('VERIFY_FILE=/opt/var/adguard-vpn-panel/verify-lists.sh')
$remote.Add('VPN_VERIFY_FILE=/opt/var/adguard-vpn-panel/verify-vpn-recovery.sh')
$remote.Add('CRON_INIT=/opt/etc/init.d/S20adguard-vpn-panel-crond')
$remote.Add('CRON_DIR=/opt/var/spool/cron/crontabs')
$remote.Add("CRON_BLOCK_BEGIN='# BEGIN adguard-vpn-panel-exclusions'")
$remote.Add("CRON_BLOCK_END='# END adguard-vpn-panel-exclusions'")
$remote.Add("CRON_JOB='* * * * * /opt/share/www/cgi-bin/exclusions-sync.sh scheduled >/dev/null 2>&1 # adguard-vpn-panel-exclusions'")
$remote.Add("RECOVERY_CRON_JOB='* * * * * /opt/share/www/cgi-bin/vpn-recovery.sh scheduled >/dev/null 2>&1 # adguard-vpn-panel-recovery'")
$remote.Add("SNAPSHOT_CRON_JOB='* * * * * /opt/share/www/cgi-bin/snapshot-refresh.sh scheduled >/dev/null 2>&1 # adguard-vpn-panel-snapshot'")
$remote.Add('cleanup() { if [ -n "${pending_file:-}" ]; then rm -f "$pending_file"; fi; rm -rf "$STAGE"; }')
$remote.Add('trap cleanup EXIT')
$remote.Add("trap 'exit 8' HUP INT TERM")
$remote.Add('command -v jq >/dev/null 2>&1')
$remote.Add('command -v timeout >/dev/null 2>&1')
$remote.Add('command -v curl >/dev/null 2>&1')
$remote.Add('CLI_BIN="$(command -v adguardvpn-cli 2>/dev/null || true)"; [ -n "$CLI_BIN" ] && [ -x "$CLI_BIN" ] || { echo "ERROR: adguardvpn-cli is not on PATH" >&2; exit 8; }')
$remote.Add('if [ -f "$CGI_FILE" ]; then existing_home="$(sed -n ''s/^export HOME=\(.*\)$/\1/p'' "$CGI_FILE" | sed -n ''1p'')"; [ -z "$existing_home" ] || CLI_HOME="$existing_home"; fi')
$remote.Add('case "$CLI_HOME" in /opt/root|/opt/home/?*) ;; *) echo "ERROR: invalid CLI HOME in current panel: $CLI_HOME" >&2; exit 8 ;; esac')
$remote.Add('case "$CLI_HOME" in *[!A-Za-z0-9_./-]*|*..*) echo "ERROR: unsafe CLI HOME: $CLI_HOME" >&2; exit 8 ;; esac')
$remote.Add('echo "CLI profile: $CLI_HOME"')
$remote.Add('[ -x /opt/bin/sh ] || { echo "ERROR: /opt/bin/sh is unavailable; installer preparation did not complete." >&2; exit 8; }')
$remote.Add('grep -R "cgi.assign" /opt/etc/lighttpd >/dev/null 2>&1')
$remote.Add('[ -x "$CRON_INIT" ] || { echo "ERROR: managed scheduler is not prepared; installer preparation did not complete." >&2; exit 8; }')
$remote.Add('"$CRON_INIT" status >/dev/null 2>&1 || { echo "ERROR: managed scheduler is not running; installer preparation did not complete." >&2; "$CRON_INIT" status >&2 || true; exit 8; }')
$remote.Add('CRON_CONTENT="$(/opt/bin/busybox crontab -c "$CRON_DIR" -l 2>/dev/null)" || { echo "ERROR: panel scheduler crontab is unreadable; installer preparation did not complete." >&2; exit 8; }')
$remote.Add('[ "$(printf "%s\n" "$CRON_CONTENT" | sed -n "1p")" = "$CRON_BLOCK_BEGIN" ] && [ "$(printf "%s\n" "$CRON_CONTENT" | sed -n "2p")" = "SHELL=/opt/bin/sh" ] && [ "$(printf "%s\n" "$CRON_CONTENT" | sed -n "3p")" = "$CRON_JOB" ] && [ "$(printf "%s\n" "$CRON_CONTENT" | sed -n "4p")" = "$RECOVERY_CRON_JOB" ] && [ "$(printf "%s\n" "$CRON_CONTENT" | sed -n "5p")" = "$SNAPSHOT_CRON_JOB" ] && [ "$(printf "%s\n" "$CRON_CONTENT" | sed -n "6p")" = "SHELL=/bin/sh" ] && [ "$(printf "%s\n" "$CRON_CONTENT" | sed -n "7p")" = "$CRON_BLOCK_END" ] && [ "$(printf "%s\n" "$CRON_CONTENT" | grep -Fxc "$CRON_BLOCK_BEGIN")" -eq 1 ] && [ "$(printf "%s\n" "$CRON_CONTENT" | grep -Fxc "$CRON_BLOCK_END")" -eq 1 ] && [ "$(printf "%s\n" "$CRON_CONTENT" | grep -Fc "# adguard-vpn-panel-exclusions")" -eq 1 ] && [ "$(printf "%s\n" "$CRON_CONTENT" | grep -Fc "# adguard-vpn-panel-recovery")" -eq 1 ] && [ "$(printf "%s\n" "$CRON_CONTENT" | grep -Fc "# adguard-vpn-panel-snapshot")" -eq 1 ] || { echo "ERROR: panel scheduler shell block is missing, damaged, or duplicated; installer preparation did not complete." >&2; exit 8; }')

foreach ($item in $sourceFiles.GetEnumerator()) {
  if ($item.Key -eq 'cgi/adguard-vpn-api.cgi') {
    $homePattern = '(?m)^export HOME=[^\r\n]*\r?$'
    if (-not [regex]::IsMatch($cgiSource, $homePattern)) { throw 'Could not find the CLI home directory in the CGI.' }
    $cgiPrepared = [regex]::Replace($cgiSource, $homePattern, 'export HOME=__CLI_HOME__')
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($cgiPrepared)
  } elseif ($item.Key -eq 'backend/exclusions-sync.sh') {
    $homePattern = '(?m)^HOME=[^\r\n]*\r?$'
    if (-not [regex]::IsMatch($workerSource, $homePattern)) { throw 'Could not find the CLI home directory in the exclusions worker.' }
    $workerPrepared = [regex]::Replace($workerSource, $homePattern, 'HOME=__CLI_HOME__')
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($workerPrepared)
  } elseif ($item.Key -eq 'backend/exclusions-url.sh') {
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($urlHelperSource)
  } elseif ($item.Key -eq 'backend/cli-output.sh') {
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($cliOutputSource)
  } elseif ($item.Key -eq 'backend/cli-update.sh') {
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($cliUpdateSource)
  } elseif ($item.Key -eq 'backend/vpn-recovery.sh') {
    $homePattern = '(?m)^HOME=[^\r\n]*\r?$'
    if (-not [regex]::IsMatch($recoverySource, $homePattern)) { throw 'Could not find the CLI home directory in the recovery worker.' }
    $recoveryPrepared = [regex]::Replace($recoverySource, $homePattern, 'HOME=__CLI_HOME__')
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($recoveryPrepared)
  } elseif ($item.Key -eq 'backend/vpn-recovery-common.sh') {
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($recoveryCommonSource)
  } elseif ($item.Key -eq 'diagnostics/exclusions-sync-verify-readonly.sh') {
    $verifyPrepared = $verifySource.Replace('export HOME=/opt/home/admin', 'export HOME=__CLI_HOME__')
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($verifyPrepared)
  } elseif ($item.Key -eq 'diagnostics/vpn-recovery-verify-readonly.sh') {
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($vpnVerifySource)
  } else {
    $text = [IO.File]::ReadAllText($item.Value).Replace("`r`n","`n")
    if ($item.Key -eq 'backend/panel-update.sh') {
      $bind = if ($Package) { '__BIND__' } else { $RouterHost }
      $keyPath = Join-Path $root 'release-public.pem'
      $key = if (Test-Path -LiteralPath $keyPath) { [Convert]::ToBase64String([IO.File]::ReadAllBytes($keyPath)) } else { '' }
      if (!$key) { throw 'Missing release-public.pem' }
      $clean = [IO.File]::ReadAllText((Join-Path $root 'installer/cleanup.sh')).Replace("`r",'')
      $fragment = [regex]::Match($clean,'(?s)# BEGIN historical cleanup.*?# END historical cleanup')
      if (!$fragment.Success) { throw 'Missing historical cleanup section' }
      $text = $text.Replace('# __PANEL_CLEANUP__',$fragment.Value)
      $text = $text.Replace('__PUBLIC_KEY__',$key).Replace('__BIND__',$bind).Replace('__LAYOUT__',($layout -join "`n"))
    }
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($text)
  }
  $encoded = [Convert]::ToBase64String($bytes)
  if ($Package) { $payload[$item.Key] = $encoded; continue }
  $remote.Add("mkdir -p `"`$STAGE/$(Split-Path $item.Key -Parent)`"")
  $remote.Add("base64 -d > `"`$STAGE/$($item.Key)`" <<'PANEL_FILE'")
  $remote.Add($encoded)
  $remote.Add('PANEL_FILE')
}

if ($Package) {
  return [ordered]@{ format=1; version=[IO.File]::ReadAllText((Join-Path $root 'VERSION')).Trim(); layout=$layout; files=$payload }
}
$remote.Add('if command -v gunzip >/dev/null; then gunzip -c "$PANEL_ROLLBACK/verifier.gz"; else /opt/bin/busybox gunzip -c "$PANEL_ROLLBACK/verifier.gz"; fi > "$STAGE/backend/panel-verify"')
$remote.Add('rm -f "$PANEL_ROLLBACK/verifier.gz"')
$remote.Add('chmod 700 "$STAGE/backend/panel-verify"')
$remote.Add('[ "$("$STAGE/backend/panel-verify" arch)" = "$PANEL_ARCH" ] || { echo "Incompatible verifier" >&2; exit 8; }')
$remote.Add('sh -n "$STAGE/backend/panel-tick.sh"')
$remote.Add('sh -n "$STAGE/backend/panel-update.sh"')
$remote.Add('[ ! -f /opt/var/adguard-vpn-panel/self-update/pending ] || { echo "Panel recovery pending" >&2; exit 8; }')
$remote.Add('for file in "$STAGE/cgi/adguard-vpn-api.cgi" "$STAGE/backend/exclusions-sync.sh" "$STAGE/backend/vpn-recovery.sh" "$STAGE/diagnostics/exclusions-sync-verify-readonly.sh"; do sed "s|__CLI_HOME__|$CLI_HOME|g" "$file" > "$file.profile" && mv "$file.profile" "$file" || exit 8; done')
$remote.Add('if ! HOME="$CLI_HOME" XDG_CONFIG_HOME="$CLI_HOME/.config" XDG_DATA_HOME="$CLI_HOME/.local/share" XDG_CACHE_HOME="$CLI_HOME/.cache" "$CLI_BIN" status > "$STAGE/profile-status.stdout" 2> "$STAGE/profile-status.stderr"; then echo "ERROR: CLI profile status failed for $CLI_HOME" >&2; cat "$STAGE/profile-status.stderr" >&2; exit 8; fi')
$remote.Add('if grep -qiE "not logged in|please log in" "$STAGE/profile-status.stdout" "$STAGE/profile-status.stderr"; then echo "ERROR: CLI profile is not logged in: $CLI_HOME" >&2; exit 8; fi')

$remote.Add('sh -n "$STAGE/cgi/adguard-vpn-api.cgi"')
$remote.Add('sh -n "$STAGE/backend/exclusions-sync.sh"')
$remote.Add('sh -n "$STAGE/backend/exclusions-url.sh"')
$remote.Add('sh -n "$STAGE/backend/cli-output.sh"')
$remote.Add('sh -n "$STAGE/backend/cli-update.sh"')
$remote.Add('sh -n "$STAGE/backend/vpn-recovery.sh"')
$remote.Add('sh -n "$STAGE/backend/vpn-recovery-common.sh"')
$remote.Add('sh -n "$STAGE/backend/snapshot-refresh.sh"')
$remote.Add('sh -n "$STAGE/backend/snapshot-refresh-common.sh"')
$remote.Add('sh -n "$STAGE/diagnostics/exclusions-sync-verify-readonly.sh"')
$remote.Add('sh -n "$STAGE/diagnostics/vpn-recovery-verify-readonly.sh"')
$remote.Add('jq -e . "$STAGE/web/version-history.json" >/dev/null')
$remote.Add('ALL_CURRENT=true')
foreach ($item in $installFiles.GetEnumerator()) {
  $remote.Add('cmp -s "$STAGE/' + $item.Key + '" "' + $item.Value.Target + '" || ALL_CURRENT=false')
  if ($item.Value.Mode -ne 644) { $remote.Add('[ -x "' + $item.Value.Target + '" ] || ALL_CURRENT=false') }
}
$remote.Add('if [ "$ALL_CURRENT" = true ]; then echo "Panel files are already current; skipping backup and publication."; echo "__ADGUARD_VPN_PANEL_DEPLOY_COMPLETE__"; exit 0; fi')
$remote.Add('set --')
$remote.Add(': > "$PANEL_ROLLBACK/added"')
foreach ($item in $installFiles.GetEnumerator()) {
  $remote.Add('path="' + $item.Value.Target + '"')
  $remote.Add('[ ! -L "$path" ] || { echo "ERROR: symlink at $path" >&2; exit 8; }')
  $remote.Add('if [ -f "$path" ]; then set -- "$@" "$path"; elif [ -e "$path" ]; then exit 8; else printf "%s\n" "$path" >> "$PANEL_ROLLBACK/added"; fi')
}
$remote.Add('if [ "$#" -gt 0 ]; then tar -czf "$PANEL_ROLLBACK/panel.tgz" "$@"; echo "Temporary rollback until verification: $PANEL_ROLLBACK/panel.tgz"; fi')
$remote.Add('mkdir -p "$WEB_DIR/assets" "$(dirname "$CGI_FILE")" "$(dirname "$VERIFY_FILE")"')
$remote.Add(': > "$PANEL_ROLLBACK/publishing"')
foreach ($item in $installFiles.GetEnumerator()) {
  $remote.Add('pending_file="$(mktemp "' + $item.Value.Target + '.XXXXXX")"')
  $remote.Add('cp "$STAGE/' + $item.Key + '" "$pending_file"')
  $remote.Add('chmod ' + $item.Value.Mode + ' "$pending_file"')
  $remote.Add('cmp -s "$STAGE/' + $item.Key + '" "$pending_file" && mv -f "$pending_file" "' + $item.Value.Target + '" || exit 8')
  $remote.Add('pending_file=')
  $remote.Add('cmp -s "$STAGE/' + $item.Key + '" "' + $item.Value.Target + '" || { echo "ERROR: installed file differs from staged source: ' + $item.Key + '" >&2; exit 8; }')
}
$remote.Add('chmod 755 "$WEB_DIR"')
$remote.Add("echo '__ADGUARD_VPN_PANEL_DEPLOY_COMPLETE__'")

$remoteScript = $remote -join "`n"
  return $remoteScript
}
