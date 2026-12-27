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
# Reject damaged timestamps and stale values after a clock correction.
deadline() {
  value=$(readfile "$1")
  case "$value" in ''|*[!0-9]*|???????????*) return 1;; esac
  [ "$value" -gt "$now" ] && [ "$value" -le "$((now+$2))" ]
}
profile_home() (
  home=$(sed -n 's/^export HOME=//p' /opt/share/www/cgi-bin/vpn.cgi)
  case "$home" in /opt/root|/opt/home/?*) ;; *) exit 1 ;; esac
  case "$home" in *[!A-Za-z0-9_./-]*|*..*) exit 1 ;; esac
  printf '%s\n' "$home"
)

storage_usage() {
  df -k "$state" | awk 'END {
    if (NF<5 || $(NF-4)!~/^[0-9]+$/ || $(NF-2)!~/^[0-9]+$/ || $(NF-4)+0<=0) exit 1
    print $(NF-4),$(NF-2)
  }'
}

storage_task() (
  set -eu
  gate=/tmp/adguard-vpn-panel.lock
  mkdir "$gate" 2>/dev/null || { echo '{"error":"busy"}'; exit 1; }
  trap 'rmdir "$gate" 2>/dev/null || true' EXIT
  trap 'exit 1' HUP TERM INT
  if [ -f pending ] || [ -d "$state/cli-update.lock" ] || [ -d "$state/exclusions/lock" ] ||
     { [ "$1" != install ] && [ -d lock ]; }; then
    echo '{"error":"busy"}'; exit 1
  fi
  before=$(storage_usage)
  before=${before##* }
  if [ "$1" = panel-drop-previous ]; then
    for sub in backend web cgi diagnostics; do [ ! -L "previous/$sub" ] || exit 1; done
    [ -d previous ] && [ ! -L previous ] && [ ! -L previous/web ] &&
      [ -f previous/checksums ] && [ ! -L previous/checksums ] &&
      [ -n "${HTTP_X_PANEL_VERSION:-}" ] &&
      [ "$(version previous/web)" = "$HTTP_X_PANEL_VERSION" ] || exit 1
    # Delete only known components of this confirmed rollback snapshot.
    printf '%s\n' "$layout" | while read -r name mode path; do
      case "$name" in backend/*|web/*|cgi/*|diagnostics/*) ;; *) exit 1;; esac
      [ ! -L "previous/${name%%/*}" ] || exit 1
      rm -f "previous/$name"
    done
    rm -f previous/checksums previous/verify
    for sub in backend web cgi diagnostics; do rmdir "previous/$sub" 2>/dev/null || true; done
    rmdir previous 2>/dev/null || true
  fi
  home=$(profile_home)
  current=$state
  CLI_HOME=$home
  for path in /opt/var "$state" "$state/cli-update-backups" "$state/cli-update-raw" /opt/var/adguard-vpn-panel-v1-backups /opt/var/adguard-vpn-panel-v2-backups "$current-backups"; do
    [ ! -L "$path" ] || exit 1
  done
  cleanup_mode=preview
  case "$1" in install|panel-clean) cleanup_mode=clean;; esac
  {
    :
    # __PANEL_CLEANUP__
  } >/dev/null
  [ "$1" != install ] || exit 0
  [ "$1" = panel-storage ] || sync
  usage=$(storage_usage)
  previous_version=$(version previous/web 2>/dev/null || true)
  jq -cn --arg previous "$previous_version" --argjson before "$before" \
    --argjson total "${usage% *}" --argjson free "${usage##* }" --argjson candidates "$candidate_kb" \
    '{total:$total,free:$free,candidates:$candidates,previous:$previous,freed:([0,$free-$before]|max)}'
)

action=$1
now=$(date +%s)
case "$action" in
  panel-health)
    printf 'Content-Type: text/plain\r\nCache-Control: no-store\r\n\r\n'
    version "$web"; exit ;;
  panel-status)
    headers
    prev=$(version previous/web 2>/dev/null || true)
    busy=false
    if [ -d lock ] || [ -f pending ]; then busy=true; fi
    reset=''
    if deadline api-reset 86400; then reset=$value; fi
    jq -n --arg reset "$reset" --arg cooldown "$(readfile cooldown)" --arg current "$(version "$web")" --arg previous "$prev" \
      --arg status "$(readfile status)" --arg checked "$(readfile checked)" \
      --argjson busy "$busy" --argjson release "$(cat release 2>/dev/null || echo null)" \
      '{api_reset:$reset,cooldown:$cooldown,current:$current, previous:$previous, status:$status, checked:$checked, busy:$busy, release:$release}'
    exit ;;
  panel-install|panel-rollback|panel-check|panel-storage|panel-clean|panel-drop-previous)
    headers
    if [ "${REQUEST_METHOD:-}" != POST ] || [ "${HTTP_ORIGIN:-}" != "http://$host" ] ||
       [ "${HTTP_HOST:-}" != "$host" ] || [ "${HTTP_X_PANEL_UPDATE:-}" != 1 ]; then
      echo '{"error":"denied"}'; exit
    fi
    if [ -d lock ] || [ -f pending ]; then echo '{"error":"busy"}'; exit; fi
    case "$action" in
      panel-storage|panel-clean|panel-drop-previous)
        storage_task "$action"
        exit ;;
    esac
    /opt/bin/sh "$0" "${action#panel-}" "${HTTP_X_PANEL_VERSION:-}" </dev/null >/dev/null 2>&1 &
    echo '{"accepted":true}'
    exit ;;
  tick|check|install|rollback) ;;
  *) exit 64 ;;
esac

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
if [ "$action" = check ] && [ ! -f pending ] && deadline cooldown 60; then
  rmdir lock
  exit 0
fi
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
current=$(version "$web")
if [ "$action" = install ]; then
  failure=invalid
  [ -n "$key" ]
  target=$(jq -er --arg old "$current" '
    def parts: split(".") | map(tonumber);
    .version | select((parts) > ($old|parts))' release)
  [ "$target" = "${2:-}" ]
  failure=busy
  storage_task install >/dev/null
  failure=space
  home=$(profile_home)
fi
mkdir work
fetch() {
  curl -q -fsSL --proto '=https' --proto-redir '=https' --max-redirs 5 \
    --connect-timeout 20 --retry 2 --retry-max-time 360 --max-time 180 --max-filesize "$2" -o "$3" "$1"
  [ "$(wc -c < "$3")" -le "$2" ]
}
# Only inspect the final response, including when a proxy adds CONNECT headers.
header() {
  awk -v key="$1" '{
    if (substr($0,length($0),1)=="\r") $0=substr($0,1,length($0)-1)
    if ($1 ~ /^HTTP\//) { result=""; if (key=="status") result=$2 }
    if (tolower($1)==key ":" && NF==2) result=$2
  } END {print result}' "$2"
}
query_release() {
  write cooldown "$((now+60))"
  failure=network
  if ! deadline api-reset 86400; then
    rm -f api-reset
    # Avoid curl retrying 429 before the router has recorded the limit.
    if curl -q -fsSL --proto '=https' --proto-redir '=https' --max-redirs 5 \
      --connect-timeout 20 --max-time 180 --max-filesize 524288 -D work/headers \
      -o work/latest "https://api.github.com/repos/$repo/releases/latest"; then
      [ "$(wc -c < work/latest)" -le 524288 ]
      return 0
    fi
    [ -s work/headers ] || exit 1
    code=$(header status work/headers)
    retry=$(header retry-after work/headers)
    case "$retry" in ''|*[!0-9]*|??????*) retry=0;; esac
    case "$code" in
      429) ;;
      403) [ "$(header x-ratelimit-remaining work/headers)" = 0 ] || [ "$retry" -gt 0 ] || exit 1 ;;
      *) exit 1 ;;
    esac
    reset=$(header x-ratelimit-reset work/headers)
    case "$reset" in ''|*[!0-9]*|???????????*) reset=0;; esac
    if [ "$reset" -le "$now" ] || [ "$reset" -gt "$((now+86400))" ]; then reset=$now; fi
    if [ "$retry" -le 86400 ] && [ "$reset" -lt "$((now+retry))" ]; then reset=$((now+retry)); fi
    if [ "$reset" = "$now" ]; then reset=$((now+3600)); fi
    write api-reset "$reset"
  fi
  failure=limited
  write next "$(cat api-reset)"
  curl -q -fsSI --proto '=https' --connect-timeout 20 --max-time 45 \
    -o work/redirect "https://github.com/$repo/releases/latest"
  case "$(header status work/redirect)" in 301|302|303|307|308) ;; *) exit 1;; esac
  prefix="https://github.com/$repo/releases/tag/"
  location=$(header location work/redirect)
  case "$location" in "$prefix"v*) ;; *) exit 1;; esac
  tag=${location#"$prefix"}
  # The redirect proves only the version. Never use it as a download URL.
  printf '%s\n' "$tag" | grep -Eq '^v(0|[1-9][0-9]{0,5})(\.(0|[1-9][0-9]{0,5})){2}$' || exit 1
  jq -cn --arg v "${tag#v}" '{version:$v,notes:"",source:"redirect"}' > work/release
}

if [ "$action" = tick ] || [ "$action" = check ]; then
  write next "$((now+3600))"
  failure=no_key
  [ -n "$key" ] || { write next "$((now+86400))"; exit 1; }
  query_release
  if [ ! -f work/release ]; then
    failure=metadata
    # Entware jq may have no Oniguruma. Validate ASCII digits without regex.
    jq -ce 'def component:
        length >= 1 and length <= 6 and (length == 1 or .[0:1] != "0")
        and (explode | all(. >= 48 and . <= 57));
      select(.draft==false and .prerelease==false) |
      select(.tag_name | startswith("v") and (.[1:] | split(".") | length == 3 and all(component))) |
      select([.assets[].name] | contains(["panel.json","panel.sig"])) |
      {version:.tag_name[1:], notes:((.body // "")[:3000])}' work/latest > work/release
  fi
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
