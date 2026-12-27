(
PATH=/opt/bin:/opt/sbin:/bin:/sbin:/usr/bin:/usr/sbin
export PATH
date -u
curl -q --version | head -n 1
jq --version
url=https://api.github.com/repos/SergKuzenGpt/AdguardUI/releases/latest
data=$(curl -q -fsSL --proto '=https' --proto-redir '=https' --max-redirs 5 \
  --connect-timeout 10 --max-time 60 --max-filesize 524288 "$url")
rc=$?
echo "curl=$rc bytes=${#data}"
if [ "$rc" != 0 ]; then
  curl -q -sS --max-time 15 -D - -o /dev/null "$url" |
    grep -iE '^(HTTP/|date:|x-ratelimit-(remaining|reset):|retry-after:)'
  exit 0
fi
printf '%s\n' "$data" | jq -c '{tag_name,draft,prerelease,assets:[.assets[]?.name]}'
echo "json=$?"
printf '%s\n' "$data" | jq -ce 'select(.draft==false and .prerelease==false) |
  select(.tag_name | test("^v(0|[1-9][0-9]{0,5})(\\.(0|[1-9][0-9]{0,5})){2}$")) |
  select([.assets[].name] | contains(["panel.json","panel.sig"])) |
  {version:.tag_name[1:], notes:((.body // "")[:3000])}' >/dev/null
echo "filter=$?"
dir=/opt/var/adguard-vpn-panel/self-update
for f in status checked next; do
  if [ -f "$dir/$f" ]; then printf '%s=' "$f"; head -c 64 "$dir/$f"; fi
done
)
