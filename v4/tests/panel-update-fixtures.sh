#!/bin/sh
# All destinations and network requests are redirected into a disposable tree.
set -eu
worker=$(dirname "$0")/../panel/backend/panel-update.sh
if grep -Eq '(test|match|capture|sub|gsub|scan|splits)[[:space:]]*\(' "$worker"; then
  echo 'Entware jq lacks Oniguruma' >&2
  exit 1
fi
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
sed -n '/# BEGIN historical cleanup/,/# END historical cleanup/p' "$(dirname "$0")/../installer/cleanup.sh" > "$root/clean"
sed "/# __PANEL_CLEANUP__/r $root/clean" "$worker" > "$root/template"
cp "$1" "$root/package"
cp "$(dirname "$1")/verify-amd64.gz" "$root/verify.gz"
cd "$root"
mkdir bin
if [ -n "${WINDOWS_JQ:-}" ]; then
  gzip -c "$WINDOWS_VERIFIER" > verify.gz
  cp "$WINDOWS_JQ" bin/native-jq.exe
  printf '%s\n' '#!/bin/sh' 'if [ "$2" = dir ]; then export MSYS2_ARG_CONV_EXCL="*"; fi
exec "$TEST_ROOT/bin/native-jq.exe" -b "$@"' > bin/jq
  chmod +x bin/jq
fi
export TEST_ROOT="$root"
PATH="$root/bin:$PATH"
export PATH
openssl genrsa -out private 2048 2>/dev/null
key=$(openssl rsa -in private -pubout 2>/dev/null | base64 | tr -d '\r\n')
jq -r '.layout[]' package > layout
ver=$(jq -r .version package)
jq --arg dir "$root" -r '.layout[] | split("/opt/") | join($dir+"/opt/")' package > local-layout
jq -n --arg ver "$ver" '{tag_name:("v"+$ver),body:"test",draft:false,prerelease:false,assets:[{name:"panel.json"},{name:"panel.sig"}]}' > latest
sed -e 's/^PATH=.*/PATH=$PATH/' -e "s|/opt/share/|$root/opt/share/|g;s|/opt/var/|$root/opt/var/|g" -e "s|/tmp/adguard|$root/adguard|g" \
    -e 's|CLI_HOME=$home|CLI_HOME=$TEST_ROOT/profile|;s|df -k /opt|df -k .|g' -e "s|__PUBLIC_KEY__|$key|" -e 's/__BIND__/192.0.2.1/' template |
  awk '/^layout=/{print "layout=$(cat \"$TEST_ROOT/local-layout\")"; next}1' > update
! grep -q '^state=/opt' update || exit 1
# Exercise the installed successor, with paths redirected to the sandbox.
sed 's/^host=.*/host=__BIND__:8088/' update > candidate
echo '# successor' >> candidate
base64 < candidate | tr -d '\r\n' > encoded-worker
jq --rawfile paths local-layout --rawfile worker encoded-worker --arg hash "$(sha256sum verify.gz | cut -d' ' -f1)" '
  .layout=($paths|split("\n")|map(select(length>0))) |
  .files["backend/panel-update.sh"]=$worker | .verifiers.amd64=$hash' package > panel.json
cp panel.json valid
openssl dgst -sha256 -sign private -out panel.sig panel.json
while read -r name mode path; do
  case "$path" in "$root"/opt/*) ;; *) exit 1 ;; esac
  mkdir -p "$(dirname "$path")"
  case "$name" in
    backend/panel-verify) gunzip -c verify.gz > "$path"; chmod 700 "$path"; continue ;;
    backend/panel-update.sh) cp update "$path"; continue ;;
  esac
  jq -r --arg name "$name" '.files[$name]' package > encoded
  base64 -d < encoded | sed "s/$ver/4.2.0/g;s|__CLI_HOME__|/opt/root|g" > "$path"
done < local-layout
cat > bin/curl <<'SH'
#!/bin/sh
set -eu
while [ $# -gt 0 ]; do
  case "$1" in
    -o) shift; out=$1 ;;
    -D) shift; headers=$1 ;;
    https://api.github.com/*/latest)
      echo api >> "$TEST_ROOT/calls"
      if [ -f "$TEST_ROOT/limit" ]; then cp "$TEST_ROOT/limit" "$headers"; exit 22; fi
      src=latest ;;
    https://github.com/*/latest)
      echo redirect >> "$TEST_ROOT/calls"
      cp "$TEST_ROOT/redirect" "$out"; exit ;;
    */panel.json) src=panel.json ;;
    */verify-amd64.gz) src=verify.gz ;;
    */panel.sig) src=panel.sig ;;
    */vpn-panel/) src=opt/share/www/vpn-panel/index.html ;;
    *panel-health) [ ! -f "$TEST_ROOT/fail" ] || exit 22
      jq -r .current_version "$TEST_ROOT/opt/share/www/vpn-panel/version-history.json"; exit ;;
  esac
  shift
done
cp "$TEST_ROOT/$src" "$out"
SH
chmod +x bin/curl
state=opt/var/adguard-vpn-panel
dir=$state/self-update
echo keep > "$state/settings.json"
storage() {
  REQUEST_METHOD=POST HTTP_HOST=192.0.2.1:8088 HTTP_ORIGIN=http://192.0.2.1:8088 HTTP_X_PANEL_UPDATE=1 HTTP_X_PANEL_VERSION="${2:-}" sh update "$1" | tail -n +4
}
logs=$root/profile/.local/share/adguardvpn-cli
mkdir -p "$logs"
echo active > "$logs/app.log"
echo rotated > "$logs/app.log.1"
echo unrelated > "$logs/app.log.bak"
sh update panel-clean | tail -n +4 | jq -e '.error=="denied"' >/dev/null
storage panel-storage | jq -e '.candidates==1 and .total>0 and .free>=0' >/dev/null
test -f "$logs/app.log.1"
mkdir "$state/cli-update.lock"
storage panel-clean | jq -e '.error=="busy"' >/dev/null
rmdir "$state/cli-update.lock"
storage panel-clean | jq -e '.candidates==0 and .freed>=0' >/dev/null
test ! -f "$logs/app.log.1"
test -f "$logs/app.log.bak"
test -f "$logs/app.log"
echo old > "$logs/tunnel.log.2"
sh update panel-install | tail -n +4 | jq -e '.error=="denied"' >/dev/null
sh update panel-health | tail -n +4 | grep -qx 4.2.0
# A newer release supersedes an earlier offer without installing it.
cp latest newest
jq '.tag_name="v4.2.1"' newest > latest
sh update tick
sh update panel-status | tail -n +4 | jq -e '.release.version=="4.2.1" and .current=="4.2.0"' >/dev/null
mv newest latest
rm -f "$dir/cooldown"
sh update check
if sh update install 4.2.1; then exit 1; fi
grep -qx invalid "$dir/status"
sh update panel-status | tail -n +4 | jq -e --arg v "$ver" '.release.version==$v and .current=="4.2.0"' >/dev/null
cp latest good-latest
for bad in v04.1.1 v4.1 v4.1.1-beta v4.1.1.1 v4.1.1000000 v4.1.+1 v4..1; do
  jq --arg bad "$bad" '.tag_name=$bad' good-latest > latest
  rm -f "$dir/cooldown"
  if sh update check; then exit 1; fi
  grep -qx metadata "$dir/status"
done
mv good-latest latest
rm -f "$dir/cooldown"
reset=$(($(date +%s)+600))
printf 'HTTP/2 403\r\nX-RateLimit-Remaining: 0\r\nx-ratelimit-reset: %s\r\n' "$reset" > limit
printf 'HTTP/2 302\r\nLocation: https://github.com/SergKuzenGpt/AdguardUI/releases/tag/v%s\r\n' "$ver" > redirect
: > calls
sh update check
sh update check
sh update tick
[ "$(cat "$dir/api-reset")" = "$reset" ]
[ "$(wc -l < calls)" -eq 2 ]
jq -e --arg v "$ver" '.version==$v and .source=="redirect"' "$dir/release" >/dev/null
for bad in "https://example.org/releases/tag/v9.0.0" "https://github.com/SergKuzenGpt/AdguardUI/releases/tag/v1.0.1-beta"; do
  rm -f "$dir/cooldown"
  printf 'HTTP/2 302\nlocation: %s\n' "$bad" > redirect
  if sh update check; then exit 1; fi
  grep -qx limited "$dir/status"
  [ "$(cat "$dir/next")" = "$reset" ]
done
[ "$(grep -c api calls)" -eq 1 ]
echo 1 > "$dir/api-reset"
rm -f "$dir/cooldown"
printf 'HTTP/2 403\n' > limit
if sh update check; then exit 1; fi
grep -qx network "$dir/status"
rm -f "$dir/cooldown"
printf 'HTTP/2 429\nRetry-After: 120\n' > limit
if sh update check; then exit 1; fi
grep -qx limited "$dir/status"
[ "$(cat "$dir/api-reset")" -gt "$(date +%s)" ]
rm -f "$dir/cooldown" "$dir/api-reset" limit
sh update check
mv latest hidden-latest
sh update tick
mv hidden-latest latest
if sh update install 4.2.0; then exit 1; fi
grep -qx invalid "$dir/status"
echo x >> panel.json
if sh update install "$ver" 2>/dev/null; then exit 1; fi
grep -qx signature "$dir/status"
test ! -f "$logs/tunnel.log.2"
cp valid panel.json
cp verify.gz original.gz
echo x >> verify.gz
if sh update install "$ver"; then exit 1; fi
grep -qx signature "$dir/status"
mv original.gz verify.gz
touch fail
if sh update install "$ver"; then exit 1; fi
grep -qx restored "$dir/status"
rm fail
sh update install "$ver"
grep -q '^export HOME=/opt/root' opt/share/www/cgi-bin/vpn.cgi
sh update panel-status | tail -n +4 | jq -e --arg v "$ver" '.previous=="4.2.0" and .current==$v' >/dev/null
grep -q '^# successor' "$state/panel-update.sh"
cp "$dir/previous/web/app.js" original-js
echo tamper >> "$dir/previous/web/app.js"
if sh "$state/panel-update.sh" rollback 4.2.0; then exit 1; fi
grep -qx invalid "$dir/status"
cp original-js "$dir/previous/web/app.js"
sh "$state/panel-update.sh" rollback 4.2.0
sh update panel-status | tail -n +4 | jq -e --arg v "$ver" '.previous==$v and .current=="4.2.0"' >/dev/null
cp -R "$dir/previous" "$dir/saved"
mkdir "$dir/lock"
echo $$ > "$dir/lock/pid"
echo old-boot > "$dir/lock/boot"
echo restore > "$dir/pending"
cmp update "$state/panel-update.sh"
echo broken > opt/share/www/cgi-bin/vpn.cgi
echo broken > "$state/panel-update.sh"
sh "$dir/saved/backend/panel-update.sh" tick
grep -q '^# successor' "$state/panel-update.sh"
grep -q '^export HOME=/opt/root' opt/share/www/cgi-bin/vpn.cgi
grep -qx keep "$state/settings.json"
[ ! -d "$dir/work" ] && [ ! -d "$dir/saved" ] && [ ! -f "$dir/pending" ] || exit 1
storage panel-storage | jq -e --arg v "$ver" '.previous==$v' >/dev/null
storage panel-clean | jq -e --arg v "$ver" '.previous==$v' >/dev/null
storage panel-drop-previous 9.9.9 >/dev/null
test -f "$dir/previous/checksums"
storage panel-drop-previous "$ver" | jq -e '.previous==""' >/dev/null
test ! -d "$dir/previous"
grep -qx keep "$state/settings.json"
echo 'Panel update fixtures passed'
