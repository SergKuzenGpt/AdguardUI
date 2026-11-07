#!/opt/bin/sh
# Shared schedule for snapshot refreshes, independent of browser tabs.
SNAPSHOT_REFRESH_STATE_DIR="${PANEL_V2_STATE_DIR:-/opt/var/adguard-vpn-panel-v2}"
SNAPSHOT_REFRESH_NEXT_FILE="${PANEL_V2_SNAPSHOT_NEXT_FILE:-$SNAPSHOT_REFRESH_STATE_DIR/snapshot-refresh-next}"
SNAPSHOT_REFRESH_LOCK_DIR="${PANEL_V2_SNAPSHOT_SCHEDULE_LOCK:-/tmp/adguard-vpn-panel-v2-snapshot-schedule.lock}"

snapshot_refresh_next() {
  value="$(cat "$SNAPSHOT_REFRESH_NEXT_FILE" 2>/dev/null || true)"
  case "$value" in ''|*[!0-9]*) return 1 ;; esac
  printf '%s\n' "$value"
}

# $1: delay in seconds; $2: optional expected previous deadline.
snapshot_refresh_schedule() (
  delay="$1"
  expected="${2:-}"
  mkdir -p "$SNAPSHOT_REFRESH_STATE_DIR" || exit 1
  attempts=0
  until mkdir "$SNAPSHOT_REFRESH_LOCK_DIR" 2>/dev/null; do
    attempts=$((attempts + 1))
    [ "$attempts" -lt 40 ] || exit 1
    sleep 0.05
  done
  trap 'rmdir "$SNAPSHOT_REFRESH_LOCK_DIR" 2>/dev/null || true' EXIT HUP INT TERM
  if [ -n "$expected" ]; then
    current="$(snapshot_refresh_next 2>/dev/null || true)"
    [ "$current" = "$expected" ] || exit 2
  fi
  next=$(( $(date +%s) + delay ))
  temporary="$(mktemp "$SNAPSHOT_REFRESH_STATE_DIR/.snapshot-refresh-next.XXXXXX")" || exit 1
  if ! { printf '%s\n' "$next" > "$temporary" && chmod 600 "$temporary" && mv -f "$temporary" "$SNAPSHOT_REFRESH_NEXT_FILE"; }; then
    rm -f "$temporary"
    exit 1
  fi
)
