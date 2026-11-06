#!/opt/bin/sh
# Read-only check after v2.9.0 deployment. Prints no cached VPN values.
PATH=/opt/bin:/opt/sbin:/bin:/sbin:/usr/bin:/usr/sbin
CRON_DIR=/opt/var/spool/cron/crontabs
NEXT_FILE=/opt/var/adguard-vpn-panel-v2/snapshot-refresh-next
MODE_CACHE=/opt/var/adguard-vpn-panel-v2/mode-cache.json
LOCATIONS_CACHE=/opt/var/adguard-vpn-panel-v2/locations-cache.json
JOB=/opt/share/www/cgi-bin/snapshot-refresh.sh
COMMON=/opt/share/www/cgi-bin/snapshot-refresh-common.sh

printf 'now_epoch=%s\n' "$(date +%s)"
if /opt/bin/busybox crontab -c "$CRON_DIR" -l 2>/dev/null | grep -F 'snapshot-refresh.sh scheduled' | grep -F '# adguard-vpn-panel-v2-snapshot' >/dev/null; then
  printf 'snapshot_cron=present\n'
else
  printf 'snapshot_cron=missing\n'
fi
[ -x "$JOB" ] && printf 'snapshot_worker=executable\n' || printf 'snapshot_worker=missing\n'
[ -r "$COMMON" ] && printf 'snapshot_common=readable\n' || printf 'snapshot_common=missing\n'
deadline="$(cat "$NEXT_FILE" 2>/dev/null || true)"
case "$deadline" in
  ''|*[!0-9]*) printf 'next_due_epoch=unavailable\n' ;;
  *) printf 'next_due_epoch=%s\nseconds_until_due=%s\n' "$deadline" "$((deadline - $(date +%s)))" ;;
esac
for cache in "$MODE_CACHE" "$LOCATIONS_CACHE"; do
  case "$cache" in *mode-cache.json) label=mode ;; *) label=locations ;; esac
  checked="$(jq -r '.checked_at // empty' "$cache" 2>/dev/null || true)"
  case "$checked" in ''|*[!0-9]*) checked=unavailable ;; esac
  printf '%s_checked_epoch=%s\n' "$label" "$checked"
done
