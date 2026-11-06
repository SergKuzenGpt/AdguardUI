#!/opt/bin/sh
# Read-only timing of the v2.8.0 file-backed startup response on the router.
set -eu
url="${1:-http://127.0.0.1:8088/cgi-bin/vpn.cgi}"
case "$url" in http://127.0.0.1:8088/cgi-bin/vpn.cgi|http://localhost:8088/cgi-bin/vpn.cgi) ;; *) printf 'Use the local panel API URL.\n' >&2; exit 2 ;; esac

printf 'Panel snapshot response times (seconds):\n'
count=1
while [ "$count" -le 5 ]; do
  printf '  %s: ' "$count"
  curl --silent --show-error --output /dev/null \
    --write-out 'HTTP %{http_code}; total %{time_total}; bytes %{size_download}\n' \
    --header 'Content-Type: application/json' \
    --data '{"action":"panel.snapshot.get"}' "$url"
  count=$((count + 1))
done

state_dir=/opt/var/adguard-vpn-panel-v2
for name in status-cache.json mode-cache.json locations-cache.json favorites.json settings.json; do
  file="$state_dir/$name"
  if [ -f "$file" ]; then
    printf '%s: present, %s bytes\n' "$name" "$(wc -c < "$file")"
  else
    printf '%s: absent\n' "$name"
  fi
done
