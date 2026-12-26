#!/opt/bin/sh
# Only the running version selects targets and verifies the next release.
set -eu
umask 077
PATH=/opt/bin:/opt/sbin:/bin:/sbin:/usr/bin:/usr/sbin
export PATH
state=/opt/var/adguard-vpn-panel
web=/opt/share/www/vpn-panel
host=__BIND__:8088
key='__PUBLIC_KEY__'
layout='__LAYOUT__'
repo=SergKuzenGpt/AdguardUI
mkdir -p "$state/self-update"
cd "$state/self-update"
version() { jq -er '.current_version | strings' "$1/version-history.json"; }
write() { printf '%s\n' "$2" > "$1.tmp" && mv -f "$1.tmp" "$1"; }
readfile() { cat "$1" 2>/dev/null || true; }
headers() { printf 'Content-Type: application/json\r\nCache-Control: no-store\r\n\r\n'; }
action=$1
case "$action" in
  panel-health)
    printf 'Content-Type: text/plain\r\nCache-Control: no-store\r\n\r\n'
    version "$web"; exit ;;
  panel-status)
    headers
    prev=$(version previous/web 2>/dev/null || true)
    busy=false
    if [ -d lock ] || [ -f pending ]; then busy=true; fi
    jq -n --arg current "$(version "$web")" --arg previous "$prev" \
      --arg status "$(readfile status)" --arg checked "$(readfile checked)" \
      --argjson busy "$busy" --argjson release "$(cat release 2>/dev/null || echo null)" \
      '{current:$current, previous:$previous, status:$status, checked:$checked, busy:$busy, release:$release}'
    exit ;;
  panel-install|panel-rollback|panel-check)
    headers
    if [ "${REQUEST_METHOD:-}" != POST ] || [ "${HTTP_ORIGIN:-}" != "http://$host" ] ||
       [ "${HTTP_HOST:-}" != "$host" ] || [ "${HTTP_X_PANEL_UPDATE:-}" != 1 ]; then
      echo '{"error":"denied"}'; exit
    fi
    if [ -d lock ] || [ -f pending ]; then echo '{"error":"busy"}'; exit; fi
    /opt/bin/sh "$0" "${action#panel-}" "${HTTP_X_PANEL_VERSION:-}" </dev/null >/dev/null 2>&1 &
    echo '{"accepted":true}'
    exit ;;
  tick|check|install|rollback) ;;
  *) exit 64 ;;
esac

now=$(date +%s)
boot=$(readfile /proc/sys/kernel/random/boot_id)
if [ "$action" = tick ]; then
  if [ -d lock ]; then
    pid=$(readfile lock/pid)
    if [ -z "$pid" ]; then
      [ -f lock/observed ] || { touch lock/observed; exit 0; }
    elif [ "$(readfile lock/boot)" = "$boot" ] && kill -0 "$pid" 2>/dev/null; then exit 0; fi
    rm -rf lock
    write status interrupted
  elif [ ! -f pending ] && [ ! -d work ] && [ ! -d saved ] &&
       [ "$now" -lt "$(readfile next || true)" ] 2>/dev/null; then exit 0; fi
fi
mkdir lock 2>/dev/null || exit 0
echo "$boot" > lock/boot
echo $$ > lock/pid
failure=failed
fingerprint() (
  cd "$1" || exit 1
  tool="$state/panel-verify"
  if [ -f ../pending ]; then tool=./backend/panel-verify; fi
  set --
  while read -r name mode path; do
    set -- "$@" "$name"
  done < ../layout
  "$tool" sum "$@"
)
publish() {
  while read -r name mode path; do
    [ ! -L "$path" ] && [ ! -d "$path" ] && [ -f "$1/$name" ] || return 1
    [ ! -L "$path.panel-new" ] && [ ! -d "$path.panel-new" ] || return 1
    cp "$1/$name" "$path.panel-new" && chmod "$mode" "$path.panel-new" &&
      cmp -s "$1/$name" "$path.panel-new" && mv -f "$path.panel-new" "$path" || return 1
  done < layout
}
recover() {
  if [ -f pending ]; then
    if [ "$(cat pending)" = commit ]; then
      if [ -d saved ]; then
        rm -rf previous && mv saved previous || return 1
      fi
      failure=done
    else
      fingerprint saved > saved/verify || return 1
      cmp -s saved/verify saved/checksums || return 1
      publish saved || return 1
      failure=restored
    fi
    sync
    rm -f pending || return 1
    sync
  fi
  rm -rf saved work
}
finish() {
  trap - EXIT
  if ! recover; then failure=recovery; fi
  write status "$failure" || true
  rm -rf lock
}
trap finish EXIT
trap 'exit 1' INT TERM HUP
write layout "$layout"
if [ -f pending ]; then exit 0; fi
if [ "$action" = tick ] && [ -f next ] && [ "$now" -lt "$(cat next)" ]; then
  failure=interrupted
  exit 0
fi
rm -rf work saved
mkdir work
current=$(version "$web")
fetch() {
  curl -q -fsSL --proto '=https' --proto-redir '=https' --max-redirs 5 \
    --connect-timeout 20 --retry 2 --retry-max-time 360 --max-time 180 --max-filesize "$2" -o "$3" "$1"
  [ "$(wc -c < "$3")" -le "$2" ]
}
if [ "$action" = tick ] || [ "$action" = check ]; then
  write next "$((now+3600))"
  failure=no_key
  [ -n "$key" ] || { write next "$((now+86400))"; exit 1; }
  failure=network
  fetch "https://api.github.com/repos/$repo/releases/latest" 524288 work/latest
  failure=metadata
  # Entware jq may have no Oniguruma. Validate ASCII digits without regex.
  jq -ce 'def component:
      length >= 1 and length <= 6 and (length == 1 or .[0:1] != "0")
      and (explode | all(. >= 48 and . <= 57));
    select(.draft==false and .prerelease==false) |
    select(.tag_name | startswith("v") and (.[1:] | split(".") | length == 3 and all(component))) |
    select([.assets[].name] | contains(["panel.json","panel.sig"])) |
    {version:.tag_name[1:], notes:((.body // "")[:3000])}' work/latest > work/release
  [ -s work/release ]
  mv work/release release
  write checked "$now"
  write next "$((now+86400))"
  failure=checked
  exit 0
fi

failure=space
# df already accounts for previous, work and any compressed files.
space_for() {
  failure=space
  df -k "$1" | awk -v need="$2" 'END {exit !(NF>=5 && $(NF-2) ~ /^[0-9]+$/ && $(NF-2)>=need+256)}'
}
space_for . 0
mkdir -p saved/cgi saved/backend saved/web saved/diagnostics
if [ "$action" = install ]; then
  failure=invalid
  [ -n "$key" ]
  target=$(jq -er --arg old "$current" '
    def parts: split(".") | map(tonumber);
    .version | select((parts) > ($old|parts))' release)
  [ "$target" = "${2:-}" ]
  url="https://github.com/$repo/releases/download/v$target/panel"
  failure=network
  fetch "$url.sig" 1024 work/sig
  fetch "$url.json" 2097152 work/package
  failure=signature
  printf '%s' "$key" | base64 -d > work/key
  verifier="$state/panel-verify"
  "$verifier" work/key work/sig work/package
  arch=$("$verifier" arch)
  case "$arch" in mipsle|mips|arm|arm64|amd64) ;; *) exit 1 ;; esac
  failure=invalid
  jq -e --arg v "$target" --rawfile paths layout '
    .format==1 and .version==$v and ((.layout|join("\n"))+"\n"==$paths)
    and (.files|keys)==(.layout|map(split(" ")[0])|map(select(.!="backend/panel-verify"))|sort)' work/package >/dev/null
  home=$(sed -n 's/^export HOME=//p' /opt/share/www/cgi-bin/vpn.cgi)
  case "$home" in /opt/root|/opt/home/?*) ;; *) exit 1 ;; esac
  case "$home" in *[!A-Za-z0-9_./-]*|*..*) exit 1 ;; esac
  # Use the same allowlist as SSH, under the operation gate, before staging.
  failure=busy
  (
    mkdir /tmp/adguard-vpn-panel.lock || exit 1
    trap 'rmdir /tmp/adguard-vpn-panel.lock' EXIT
    [ ! -d "$state/cli-update.lock" ] && [ ! -d "$state/exclusions/lock" ] || exit 1
    current=$state
    CLI_HOME=$home
    for path in /opt/var "$state" "$state/cli-update-backups" "$state/cli-update-raw" /opt/var/adguard-vpn-panel-v1-backups /opt/var/adguard-vpn-panel-v2-backups "$current-backups"; do
      [ ! -L "$path" ] || exit 1
    done
    # __PANEL_CLEANUP__
  )
  failure=invalid
  mkdir work/cgi work/backend work/web work/diagnostics
  expected=$(jq -er --arg a "$arch" '.verifiers[$a] | select(type == "string" and length == 64 and (explode | all((. >= 48 and . <= 57) or (. >= 97 and . <= 102))))' work/package)
  failure=network
  fetch "https://github.com/$repo/releases/download/v$target/verify-$arch.gz" 2097152 work/verify.gz
  failure=signature
  actual=$("$verifier" sum work/verify.gz)
  [ "${actual%% *}" = "$expected" ]
  if command -v gunzip >/dev/null; then
    gunzip -c work/verify.gz > work/backend/panel-verify
  else
    /opt/bin/busybox gunzip -c work/verify.gz > work/backend/panel-verify
  fi
  chmod 700 work/backend/panel-verify
  [ "$(work/backend/panel-verify arch)" = "$arch" ]
  work/backend/panel-verify work/key work/sig work/package
  failure=invalid
  while read -r name mode path; do
    [ "$name" != backend/panel-verify ] || continue
    jq -er --arg n "$name" '.files[$n]' work/package > work/data
    base64 -d < work/data > work/raw
    case "$name" in
      backend/panel-update.sh) sed "s|^host=.*|host=$host|" work/raw > "work/$name" ;;
      *) sed "s|__CLI_HOME__|$home|g" work/raw > "work/$name" ;;
    esac
    case "$name" in *.sh|*.cgi) sh -n "work/$name" ;; esac
  done < layout
  rm -f work/package work/verify.gz work/data work/raw
  source=work
else
  failure=invalid
  target=$(version previous/web)
  [ "$target" = "${2:-}" ]
  fingerprint previous > work/checksums
  cmp -s work/checksums previous/checksums
  source=previous
fi
[ "$(version "$source/web")" = "$target" ]
grep -Fq "AdGuard VPN Panel v$target<" "$source/web/index.html"
grep -Fq "const PANEL_VERSION = '$target';" "$source/web/app.js"
grep -Fq 'panel-health' "$source/cgi/adguard-vpn-api.cgi"
[ "$(sh "$source/backend/panel-tick.sh" probe)" = panel-tick-v1 ]
grep -Fq 'saved/backend/panel-update.sh' "$source/backend/panel-tick.sh"
grep -Fxq "host=$host" "$source/backend/panel-update.sh"
# One rollback copy plus the largest atomic replacement and positive growth.
saved_kb=0
growth=0
largest=0
while read -r name mode path; do
  old=$(( ($(wc -c < "$path")+1023)/1024 ))
  new=$(( ($(wc -c < "$source/$name")+1023)/1024 ))
  saved_kb=$((saved_kb+old+4))
  if [ "$new" -gt "$old" ]; then growth=$((growth+new-old)); fi
  if [ "$new" -gt "$largest" ]; then largest=$new; fi
done < layout
space_for . "$((saved_kb+growth+largest))"
failure=busy
[ ! -d "$state/cli-update.lock" ] && [ ! -d "$state/exclusions/lock" ] &&
  [ ! -d /tmp/adguard-vpn-panel.lock ] || exit 1
failure=failed
while read -r name mode path; do
  [ -f "$path" ] && [ ! -L "$path" ] && [ ! -e "$path.panel-new" ] && [ ! -L "$path.panel-new" ] || exit 1
  cp "$path" "saved/$name"
  cmp -s "$path" "saved/$name"
done < layout
fingerprint saved > saved/checksums
sync
write pending restore
sync
publish "$source"
[ "$(sh /opt/share/www/cgi-bin/snapshot-refresh.sh probe)" = panel-tick-v1 ]
[ "$("$state/panel-verify" arch)" = "$(saved/backend/panel-verify arch)" ]
curl -q -fsS --noproxy '*' --max-time 10 "http://$host/vpn-panel/" -o work/index
cmp -s work/index "$web/index.html"
[ "$(curl -q -fsS --noproxy '*' --max-time 10 "http://$host/cgi-bin/vpn.cgi?panel-health")" = "$target" ]
sync
write pending commit
sync
