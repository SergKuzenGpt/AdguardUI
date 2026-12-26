# Embedded once in the installer, before the first CLI status request.
(
  set -eu
  state=/opt/var/adguard-vpn-panel-v2
  gate=/tmp/adguard-vpn-panel-v2.lock
  for path in /opt/var "$state" "$state/cli-update-backups" "$state/cli-update-raw" /opt/var/adguard-vpn-panel-v1-backups "$state-backups"; do
    if [ -L "$path" ]; then echo "ERROR: unexpected symlink: $path" >&2; exit 8; fi
  done
  mkdir "$gate" 2>/dev/null || { echo 'ERROR: VPN operation busy. Retry installation later.' >&2; exit 8; }
  trap 'rmdir "$gate" 2>/dev/null || true' EXIT
  trap 'exit 8' HUP INT TERM
  if [ -d "$state/cli-update.lock" ] || [ -d "$state/exclusions/lock" ]; then
    echo 'ERROR: update or list lock present. Cleanup cancelled.' >&2
    exit 8
  fi
  removed=0
  discard() {
    [ -f "$1" ] && [ ! -L "$1" ] || return 0
    rm -f "$1"
    removed=$((removed + 1))
  }
  echo 'Installer cleanup: space before (KiB)'
  df -k /opt
  for v in v1 v2; do
    for file in /opt/var/adguard-vpn-panel-"$v"-backups/panel-"$v"-*.tgz; do
      [ -f "$file" ] || continue
      name=${file##*/}
      case "$name" in *[!a-z0-9.-]*) continue;; esac
      printf '%s\n' "$name" | grep -Eq '^panel-v[12]-[0-9]{8}-[0-9]{6}\.tgz$' || continue
      discard "$file"
    done
  done
  for file in "$state"/cli-update-backups/cli-*.tgz*; do
    [ -f "$file" ] || continue
    name=${file##*/}
    case "$name" in *[!a-z0-9.-]*) continue;; esac
    printf '%s\n' "$name" | grep -Eq '^cli-[0-9]{8}-[0-9]{6}-[0-9]+-[0-9]+\.tgz(\.(general\.txt|selective\.txt|state\.json))?$' || continue
    discard "$file"
  done
  for day in "$state"/cli-update-raw/????-??-??; do
    [ -d "$day" ] && [ ! -L "$day" ] || continue
    case "${day##*/}" in *[!0-9-]*) continue;; esac
    printf '%s\n' "${day##*/}" | grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' || continue
    for job in "$day"/*-*; do
      [ -d "$job" ] && [ ! -L "$job" ] || continue
      case "${job##*/}" in *[!0-9-]*) continue;; esac
      printf '%s\n' "${job##*/}" | grep -Eq '^[0-9]+-[0-9]+$' || continue
      for file in "$job"/*.stdout "$job"/*.stderr; do
        name=${file##*/}
        case "${name%.*}" in
          backup|backup-check|old-version|new-version|before-status|after-status|before-general|before-selective|after-general|after-selective|update|reconnect|restored-status|recovery-status|recovery-connect|recovery-check) discard "$file";;
        esac
      done
      rmdir "$job" 2>/dev/null || true
    done
    rmdir "$day" 2>/dev/null || true
  done
  echo "Installer cleanup: removed $removed files. Space after (KiB)"
  df -k /opt
  df -k /opt | awk 'END {exit !(NF >= 5 && $(NF-2) ~ /^[0-9]+$/ && $(NF-2) > 0)}' ||
    { echo 'ERROR: no usable space on /opt after cleanup.' >&2; exit 8; }
)
