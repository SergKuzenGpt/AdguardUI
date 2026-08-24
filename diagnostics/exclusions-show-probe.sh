#!/opt/bin/sh
# Read-only probe: captures the exact AdGuard VPN CLI output used by the
# exclusions synchronizer. It does not alter VPN, exclusion lists, or files.
PATH=/opt/bin:/opt/sbin:/bin:/sbin:/usr/bin:/usr/sbin
export PATH

CLI=/opt/bin/adguardvpn-cli
[ -x "$CLI" ] || { echo "CLI is unavailable: $CLI" >&2; exit 1; }

for mode in general selective; do
  echo "===== site-exclusions show --for-mode $mode ====="
  "$CLI" site-exclusions show --for-mode "$mode"
  rc=$?
  echo "===== exit=$rc ====="
  echo
done
