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
. (Join-Path $PSScriptRoot 'router-shell.ps1')
$routerShell = Get-RouterEntwareShell -RouterHost $RouterHost -SshPort $SshPort -RouterUser $RouterUser
Write-Host "SSH shell: $($routerShell.Description)"

$remote = @'
#!/opt/bin/sh
set -eu
PATH=/opt/bin:/opt/sbin:/bin:/sbin:/usr/bin:/usr/sbin
ROUTER_BIND="__ROUTER_BIND__"
CONFIG=/opt/etc/lighttpd/lighttpd.conf
INIT=/opt/etc/init.d/S80lighttpd
FAVORITES=/opt/var/vpn-panel-favorites.json
CONFIG_CREATED=false
INIT_CREATED=false

command -v opkg >/dev/null 2>&1
[ -x /opt/bin/adguardvpn-cli ] || { echo 'ERROR: adguardvpn-cli is not installed.' >&2; exit 2; }

MISSING_PACKAGES=''
[ -x /opt/sbin/lighttpd ] || MISSING_PACKAGES="$MISSING_PACKAGES lighttpd"
opkg list-installed 2>/dev/null | grep -q '^lighttpd-mod-cgi ' || MISSING_PACKAGES="$MISSING_PACKAGES lighttpd-mod-cgi"

if [ -n "$MISSING_PACKAGES" ]; then
  echo "Installing missing packages:$MISSING_PACKAGES"
  opkg update
  opkg install $MISSING_PACKAGES
else
  echo 'Required lighttpd and CGI packages are already available.'
fi

mkdir -p /opt/etc/lighttpd /opt/share/www/cgi-bin /opt/share/www/vpn-panel/assets /opt/var /opt/etc/init.d
[ -e "$FAVORITES" ] || printf '[]' > "$FAVORITES"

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
if [ "$CONFIG_CREATED" = true ] || [ "$INIT_CREATED" = true ]; then
  echo 'ACTION REQUIRED: from the native Keenetic CLI, run: system configuration save'
else
  echo 'No new Keenetic configuration files were created; system configuration save is not required.'
fi

echo '===== Panel v1 preparation complete ====='
echo 'Next: run 2-deploy-panel-v1.cmd or 2-deploy-panel-v1.ps1.'
'@

$remote = $remote.Replace('__ROUTER_BIND__', $RouterHost)
# The here-string follows the local Windows line-ending convention.  Some
# Entware /opt/bin/sh builds treat the trailing CR in `set -eu\r` as an
# invalid option, so always send the remote script with Unix line endings.
$remote = $remote.Replace("`r`n", "`n").Replace("`r", "`n")
$sshResult = Invoke-RouterEntwareScript -RouterHost $RouterHost -SshPort $SshPort -RouterUser $RouterUser -RouterShell $routerShell -RemoteScript $remote
$sshResult.Output | ForEach-Object { Write-Host $_ }
if ($sshResult.ExitCode -ne 0) { throw "Preparation failed through $($routerShell.Description) (ssh exit code $($sshResult.ExitCode)). Check SSH access and that Entware /opt/bin/sh is available. No panel files were deployed." }
