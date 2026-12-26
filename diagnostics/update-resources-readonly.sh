#!/bin/sh
# Optional short sampling session. No file writes or CLI invocations.
set -eu
samples=${1:-120}
case "$samples" in ''|*[!0-9]*|?????*) exit 64;; esac
[ "$samples" -ge 1 ] && [ "$samples" -le 1800 ] || exit 64
free_kib() {
  df -k "$1" | awk 'END {if (NF>=5 && $(NF-2)~/^[0-9]+$/) print $(NF-2); else print "NA"}'
}
echo 'epoch opt_available_KiB tmp_available_KiB MemAvailable_KiB'
while [ "$samples" -gt 0 ]; do
  ram=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)
  printf '%s %s %s %s\n' "$(date +%s)" "$(free_kib /opt)" "$(free_kib /tmp)" "${ram:-NA}"
  samples=$((samples-1))
  [ "$samples" -eq 0 ] || sleep 1
done
