[CmdletBinding()]
param(
  [Parameter(Mandatory)]
  [string]$RouterHost,
  [int]$SshPort = 1992,
  [string]$RouterUser = 'admin'
)

$ErrorActionPreference = 'Stop'
$RouterUser = $RouterUser.Trim()
if ($RouterUser -notmatch '^[A-Za-z0-9_-]+$') { throw 'RouterUser may contain only letters, numbers, underscores, and hyphens.' }

$ipAddress = $null
if (-not [System.Net.IPAddress]::TryParse($RouterHost, [ref]$ipAddress) -or $ipAddress.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) {
  throw 'RouterHost must be an IPv4 address because it is used as server.bind in lighttpd.conf.'
}

$root = $PSScriptRoot
$cronInitPath = Join-Path $root 'panel/backend/adguard-vpn-panel-crond'
if (-not (Test-Path -LiteralPath $cronInitPath -PathType Leaf)) { throw "Missing scheduler init script: $cronInitPath" }
$cronTabHelperPath = Join-Path $root 'panel/backend/adguard-vpn-panel-crontab'
if (-not (Test-Path -LiteralPath $cronTabHelperPath -PathType Leaf)) { throw "Missing scheduler crontab helper: $cronTabHelperPath" }
$cronInitSource = [IO.File]::ReadAllText($cronInitPath).Replace("`r`n", "`n").Replace("`r", "`n")
$cronTabHelperSource = [IO.File]::ReadAllText($cronTabHelperPath).Replace("`r`n", "`n").Replace("`r", "`n")
$bash = Get-Command bash -ErrorAction SilentlyContinue
$bashPath = if ($bash) { $bash.Source } elseif (Test-Path -LiteralPath 'C:\Program Files\Git\bin\bash.exe') { 'C:\Program Files\Git\bin\bash.exe' } else { $null }
if ($bashPath) {
  $cronInitSource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local scheduler init script syntax check failed.' }
  $cronTabHelperSource | & $bashPath -n -
  if ($LASTEXITCODE -ne 0) { throw 'Local scheduler crontab helper syntax check failed.' }
}
$cronInitEncoded = [Convert]::ToBase64String([Text.UTF8Encoding]::new($false).GetBytes($cronInitSource))
$cronTabHelperEncoded = [Convert]::ToBase64String([Text.UTF8Encoding]::new($false).GetBytes($cronTabHelperSource))

$remote = @'
#!/opt/bin/sh
set -eu
PATH=/opt/bin:/opt/sbin:/bin:/sbin:/usr/bin:/usr/sbin
ROUTER_BIND="__ROUTER_BIND__"
CONFIG=/opt/etc/lighttpd/lighttpd.conf
INIT=/opt/etc/init.d/S80lighttpd
CRON_INIT=/opt/etc/init.d/S20adguard-vpn-panel-crond
CRON_DIR=/opt/var/spool/cron/crontabs
BACKUP_DIR=/opt/var/adguard-vpn-panel-v2-backups
STATE_DIR=/opt/var/adguard-vpn-panel-v2
CONFIG_CREATED=false
INIT_CREATED=false
CRON_INIT_CREATED=false

command -v opkg >/dev/null 2>&1
[ -x /opt/bin/adguardvpn-cli ] || { echo 'ERROR: adguardvpn-cli is not installed.' >&2; exit 2; }

MISSING_PACKAGES=''
[ -x /opt/sbin/lighttpd ] || MISSING_PACKAGES="$MISSING_PACKAGES lighttpd"
opkg list-installed 2>/dev/null | grep -q '^lighttpd-mod-cgi ' || MISSING_PACKAGES="$MISSING_PACKAGES lighttpd-mod-cgi"
command -v jq >/dev/null 2>&1 || MISSING_PACKAGES="$MISSING_PACKAGES jq"
command -v timeout >/dev/null 2>&1 || MISSING_PACKAGES="$MISSING_PACKAGES coreutils-timeout"
command -v curl >/dev/null 2>&1 || MISSING_PACKAGES="$MISSING_PACKAGES curl"

if [ -n "$MISSING_PACKAGES" ]; then
  echo "Installing missing packages:$MISSING_PACKAGES"
  opkg update
  opkg install $MISSING_PACKAGES
else
  echo 'Required lighttpd, CGI, jq, timeout, and curl packages are already available.'
fi

command -v jq >/dev/null 2>&1 || { echo 'ERROR: jq installation failed.' >&2; exit 4; }
command -v timeout >/dev/null 2>&1 || { echo 'ERROR: coreutils-timeout installation failed.' >&2; exit 5; }
command -v curl >/dev/null 2>&1 || { echo 'ERROR: curl installation failed.' >&2; exit 6; }
[ -x /opt/bin/busybox ] || { echo 'ERROR: /opt/bin/busybox is unavailable.' >&2; exit 7; }
[ -x /opt/bin/sh ] || { echo 'ERROR: /opt/bin/sh is unavailable.' >&2; exit 7; }
/opt/bin/busybox --list | grep -Fx crond >/dev/null || { echo 'ERROR: BusyBox crond applet is unavailable.' >&2; exit 7; }
/opt/bin/busybox --list | grep -Fx crontab >/dev/null || { echo 'ERROR: BusyBox crontab applet is unavailable.' >&2; exit 7; }

mkdir -p /opt/etc/lighttpd /opt/share/www/cgi-bin /opt/share/www/vpn-panel/assets /opt/var "$STATE_DIR" /opt/etc/init.d "$CRON_DIR" "$BACKUP_DIR"

# Keep unrelated user cron jobs intact; the deployed worker decides whether the
# current minute matches the configurable time.
CRON_TMP="$(mktemp /tmp/adguard-vpn-panel-v2.cron.XXXXXX)"
CRON_CANDIDATE="$(mktemp /tmp/adguard-vpn-panel-v2.crond.XXXXXX)"
CRON_HELPER="$(mktemp /tmp/adguard-vpn-panel-v2.crontab.XXXXXX)"
base64 -d > "$CRON_CANDIDATE" <<'PANEL_V2_CROND'
__CRON_INIT_BASE64__
PANEL_V2_CROND
base64 -d > "$CRON_HELPER" <<'PANEL_V2_CRONTAB'
__CRON_TAB_HELPER_BASE64__
PANEL_V2_CRONTAB
chmod 755 "$CRON_CANDIDATE"
chmod 755 "$CRON_HELPER"
/opt/bin/sh -n "$CRON_CANDIDATE"
/opt/bin/sh -n "$CRON_HELPER"

STAMP="$(date +%Y%m%d-%H%M%S)-$$"
CRON_TAB_BACKUP="$BACKUP_DIR/crontab-root-$STAMP"
/opt/bin/busybox crontab -c "$CRON_DIR" -l > "$CRON_TAB_BACKUP" 2>/dev/null || : > "$CRON_TAB_BACKUP"
CRON_INIT_BACKUP=''
CRON_INIT_EXISTED=false
if [ -f "$CRON_INIT" ]; then
  CRON_INIT_EXISTED=true
  if ! cmp -s "$CRON_CANDIDATE" "$CRON_INIT"; then
    CRON_INIT_BACKUP="$BACKUP_DIR/S20adguard-vpn-panel-crond-$STAMP"
    cp "$CRON_INIT" "$CRON_INIT_BACKUP"
  fi
fi

CRON_WAS_RUNNING=false
CRON_STATUS="$("$CRON_CANDIDATE" status 2>&1)" && CRON_STATUS_RC=0 || CRON_STATUS_RC=$?
if [ "$CRON_STATUS_RC" -eq 0 ]; then
  CRON_WAS_RUNNING=true
elif printf '%s\n' "$CRON_STATUS" | grep -F 'Refusing to interfere with an unmanaged crond process:' >/dev/null; then
  echo 'ERROR: an unmanaged crond process is running; it was not changed.' >&2
  printf '%s\n' "$CRON_STATUS" >&2
  rm -f "$CRON_TMP" "$CRON_CANDIDATE" "$CRON_HELPER"
  exit 8
fi

rollback_scheduler() {
  echo 'Rolling back scheduler configuration...' >&2
  "$CRON_CANDIDATE" stop >/dev/null 2>&1 || true
  /opt/bin/busybox crontab -c "$CRON_DIR" "$CRON_TAB_BACKUP" >/dev/null 2>&1 || true
  if [ "$CRON_INIT_EXISTED" = true ]; then
    [ -n "$CRON_INIT_BACKUP" ] && cp "$CRON_INIT_BACKUP" "$CRON_INIT" || true
  else
    rm -f "$CRON_INIT"
  fi
  [ "$CRON_WAS_RUNNING" = true ] && "$CRON_CANDIDATE" start >/dev/null 2>&1 || true
}

configure_scheduler() {
  if [ ! -f "$CRON_INIT" ]; then
    CRON_INIT_CREATED=true
  fi
  if ! cmp -s "$CRON_CANDIDATE" "$CRON_INIT" 2>/dev/null; then
    CRON_INSTALL_TMP="$(mktemp /opt/etc/init.d/.S20adguard-vpn-panel-crond.XXXXXX)" || return 1
    cp "$CRON_CANDIDATE" "$CRON_INSTALL_TMP" || { rm -f "$CRON_INSTALL_TMP"; return 1; }
    chmod 755 "$CRON_INSTALL_TMP" || { rm -f "$CRON_INSTALL_TMP"; return 1; }
    mv "$CRON_INSTALL_TMP" "$CRON_INIT" || { rm -f "$CRON_INSTALL_TMP"; return 1; }
  fi
  "$CRON_HELPER" build "$CRON_TAB_BACKUP" "$CRON_TMP" || return 1
  /opt/bin/busybox crontab -c "$CRON_DIR" "$CRON_TMP" || return 1
  "$CRON_INIT" restart || return 1
  "$CRON_INIT" status || return 1
  "$CRON_HELPER" verify "$CRON_DIR/root" || return 1
}

if ! configure_scheduler; then
  rollback_scheduler
  rm -f "$CRON_TMP" "$CRON_CANDIDATE" "$CRON_HELPER"
  echo 'ERROR: BusyBox scheduler configuration failed and was rolled back.' >&2
  exit 8
fi
rm -f "$CRON_TMP" "$CRON_CANDIDATE" "$CRON_HELPER"
echo "Scheduler backup: $CRON_TAB_BACKUP"
[ -z "$CRON_INIT_BACKUP" ] || echo "Scheduler init backup: $CRON_INIT_BACKUP"

if [ -f "$CONFIG" ]; then
  if grep -R 'cgi.assign' /opt/etc/lighttpd >/dev/null 2>&1; then
    echo "Keeping existing lighttpd CGI configuration: $CONFIG"
  else
    echo "ERROR: existing $CONFIG has no CGI configuration; it was not replaced." >&2
    echo 'Add cgi.assign for .cgi manually, then run this script again.' >&2
    exit 3
  fi
else
  echo "Creating lighttpd configuration: $CONFIG"
  cat > "$CONFIG" <<EOF
server.bind = "$ROUTER_BIND"
server.port = 8088
server.document-root = "/opt/share/www"

index-file.names = ( "index.html" )

server.modules = (
  "mod_access",
  "mod_cgi"
)

mimetype.assign = (
  ".html" => "text/html; charset=utf-8",
  ".css"  => "text/css",
  ".js"   => "application/javascript",
  ".json" => "application/json",
  ".png"  => "image/png",
  ".jpg"  => "image/jpeg",
  ".jpeg" => "image/jpeg",
  ".webp" => "image/webp"
)

cgi.assign = (
  ".cgi" => "/opt/bin/sh"
)
EOF
  CONFIG_CREATED=true
fi

if [ ! -f "$INIT" ]; then
  echo "Creating lighttpd init script: $INIT"
  cat > "$INIT" <<'EOF'
#!/opt/bin/sh

LIGHTTPD_BIN="/opt/sbin/lighttpd"
LIGHTTPD_CONF="/opt/etc/lighttpd/lighttpd.conf"

is_running() {
  pidof lighttpd >/dev/null 2>&1
}

start() {
  if is_running; then
    echo "lighttpd already running"
    return 0
  fi
  [ -x "$LIGHTTPD_BIN" ] || { echo "lighttpd binary not found: $LIGHTTPD_BIN"; return 1; }
  [ -f "$LIGHTTPD_CONF" ] || { echo "lighttpd config not found: $LIGHTTPD_CONF"; return 1; }
  "$LIGHTTPD_BIN" -f "$LIGHTTPD_CONF"
}

stop() {
  if is_running; then
    killall lighttpd 2>/dev/null
    sleep 1
  fi
}

restart() { stop; start; }

status() {
  if is_running; then echo "lighttpd is running"; pidof lighttpd; else echo "lighttpd is stopped"; return 1; fi
}

case "$1" in
  start) start ;;
  stop) stop ;;
  restart) restart ;;
  status) status ;;
  *) echo "Usage: $0 {start|stop|restart|status}"; exit 1 ;;
esac
EOF
  chmod 755 "$INIT"
  INIT_CREATED=true
else
  echo "Keeping existing lighttpd init script: $INIT"
fi

"$INIT" restart
"$INIT" status
if [ "$CONFIG_CREATED" = true ] || [ "$INIT_CREATED" = true ] || [ "$CRON_INIT_CREATED" = true ]; then
  echo 'ACTION REQUIRED: from the native Keenetic CLI, run: system configuration save'
else
  echo 'No new Keenetic configuration files were created; system configuration save is not required.'
fi

echo '===== Panel v2 preparation complete ====='
echo 'Installed and verified: lighttpd, lighttpd-mod-cgi, jq, coreutils-timeout, curl, and managed BusyBox crond.'
echo 'Next: run 2-deploy-panel-v2.cmd or 2-deploy-panel-v2.ps1.'
'@

$remote = $remote.Replace('__ROUTER_BIND__', $RouterHost).Replace('__CRON_INIT_BASE64__', $cronInitEncoded).Replace('__CRON_TAB_HELPER_BASE64__', $cronTabHelperEncoded)
# The here-string follows the local Windows line-ending convention.  Some
# Entware /opt/bin/sh builds treat the trailing CR in `set -eu\r` as an
# invalid option, so always send the remote script with Unix line endings.
$remote = $remote.Replace("`r`n", "`n").Replace("`r", "`n")
$remote | & ssh -T -p $SshPort "${RouterUser}@${RouterHost}" 'exe sh'
if ($LASTEXITCODE -ne 0) { throw "Preparation failed (ssh exit code $LASTEXITCODE). No panel files were deployed." }
