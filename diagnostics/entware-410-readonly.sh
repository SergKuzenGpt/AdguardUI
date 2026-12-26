(
PATH=/opt/bin:/opt/sbin:/bin:/sbin:/usr/bin:/usr/sbin
export PATH
date -u
for tool in wget curl openssl; do command -v "$tool" || echo "missing: $tool"; done
curl -q --version | head -n 1
opkg list-installed | grep -E '^(openssl-util|libopenssl[^ ]*|ca-bundle|ca-certificates|wget[^ ]*) '
opkg list openssl-util | head -n 1
file=/opt/share/www/vpn-panel/version-history.json
if [ -r "$file" ]; then jq -r '.current_version' "$file"; fi
for scheme in http https; do
  for index in Packages.gz keenetic/Packages.gz; do
    url="$scheme://bin.entware.net/mipselsf-k3.4/$index"
    echo "$url"
    curl -q -sS --connect-timeout 5 --max-time 15 -o /dev/null -w 'HTTP %{http_code} IP %{remote_ip} bytes %{size_download}\n' "$url"
    echo "curl exit=$?"
  done
done
echo "GitHub API"
curl -q -sS --connect-timeout 5 --max-time 15 -o /dev/null -w 'HTTP %{http_code}\n' https://api.github.com/repos/SergKuzenGpt/AdguardUI
echo "curl exit=$?"
)
