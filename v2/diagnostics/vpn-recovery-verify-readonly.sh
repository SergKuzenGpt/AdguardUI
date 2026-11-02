#!/opt/bin/sh
# Read-only post-deploy check for Panel v2 VPN recovery.
PATH=/opt/bin:/opt/sbin:/bin:/sbin:/usr/bin:/usr/sbin
STATE_DIR=/opt/var/adguard-vpn-panel-v2
INTENT_FILE="$STATE_DIR/vpn-intent"
CRON_INIT=/opt/etc/init.d/S20adguard-vpn-panel-crond
CRON_DIR=/opt/var/spool/cron/crontabs
WORKER=/opt/share/www/cgi-bin/vpn-recovery.sh
COMMON=/opt/share/www/cgi-bin/vpn-recovery-common.sh
printf 'checked_at=%s\n' "$(date '+%Y-%m-%d %H:%M:%S %Z')"
"$CRON_INIT" status 2>&1 || true
printf 'cron_jobs:\n'
/opt/bin/busybox crontab -c "$CRON_DIR" -l 2>/dev/null | grep -F 'adguard-vpn-panel-v2-' || true
for file in "$WORKER" "$COMMON"; do
  if [ -r "$file" ]; then printf 'present=%s\n' "$file"; else printf 'missing=%s\n' "$file"; fi
done
if [ -f "$INTENT_FILE" ]; then
  intent="$(cat "$INTENT_FILE" 2>/dev/null)"
  case "$intent" in active|disabled|suspended) printf 'intent=%s\n' "$intent" ;; *) printf 'intent=INVALID\n' ;; esac
else
  printf 'intent=missing (effective: disabled)\n'
fi
printf 'recovery_processes:\n'
ps | grep '[v]pn-recovery.sh' || true
printf 'recent_recovery_events:\n'
for file in "$STATE_DIR"/activity-????-??-??.jsonl; do
  [ -f "$file" ] || continue
  jq -r 'select(.kind == "event" and (.event | strings | startswith("vpn.recovery."))) | [.timestamp_ms, .event, .result, .label] | @tsv' "$file" 2>/dev/null || true
done | tail -n 20
