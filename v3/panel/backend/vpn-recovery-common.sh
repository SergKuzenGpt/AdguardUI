#!/opt/bin/sh
# Shared persistent VPN intent and runtime recovery coordination.
VPN_INTENT_FILE="${STATE_DIR:-/opt/var/adguard-vpn-panel-v2}/vpn-intent"
VPN_RECOVERY_DIR="${PANEL_V2_RECOVERY_DIR:-/tmp/adguard-vpn-panel-v2-recovery}"
VPN_OPERATION_LOCK_DIR="${PANEL_V2_LOCK_DIR:-/tmp/adguard-vpn-panel-v2.lock}"
VPN_STATUS_RECOVERY_FILE="${STATE_DIR:-/opt/var/adguard-vpn-panel-v2}/vpn-status-recovery.json"

vpn_intent_read() {
  [ -f "$VPN_INTENT_FILE" ] || { printf 'disabled\n'; return; }
  value="$(cat "$VPN_INTENT_FILE" 2>/dev/null)" || { printf 'disabled\n'; return; }
  case "$value" in active|disabled|suspended) printf '%s\n' "$value" ;; *) printf 'disabled\n' ;; esac
}

vpn_intent_write() {
  case "$1" in active|disabled|suspended) ;; *) return 1 ;; esac
  mkdir -p "$(dirname "$VPN_INTENT_FILE")" || return 1
  intent_tmp="$(mktemp "$(dirname "$VPN_INTENT_FILE")/.vpn-intent.XXXXXX")" || return 1
  if ! { printf '%s\n' "$1" > "$intent_tmp" && chmod 600 "$intent_tmp" && mv -f "$intent_tmp" "$VPN_INTENT_FILE"; }; then
    rm -f "$intent_tmp"
    return 1
  fi
}

vpn_recovery_cancel() {
  [ -d "$VPN_RECOVERY_DIR" ] || return 1
  : > "$VPN_RECOVERY_DIR/cancel" 2>/dev/null || return 1
}

vpn_status_recovery_reset() {
  rm -f "$VPN_STATUS_RECOVERY_FILE"
}
