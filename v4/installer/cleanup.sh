# Embedded once in the installer, before the first CLI status request.
  set -eu
  current=/opt/var/adguard-vpn-panel
  legacy=/opt/var/adguard-vpn-panel-v2
  gate=/tmp/adguard-vpn-panel.lock
  old_gate=/tmp/adguard-vpn-panel-v2.lock
  state="$current"
  # A power loss can leave the temporary alias. Accept only our exact target
  # and only after acquiring both operation locks.
  alias_left=no
  if [ -L "$legacy" ] && [ "$(readlink "$legacy")" = "$current" ] && [ -d "$current" ] && [ ! -L "$current" ]; then
    alias_left=yes
  fi
  if [ -d "$legacy" ] && [ "$alias_left" = no ]; then
    [ ! -e "$current" ] || { echo 'ERROR: two state directories, refusing to merge.' >&2; exit 8; }
    state="$legacy"
  fi
  for path in /opt/var "$legacy" "$current" "$state/cli-update-backups" "$state/cli-update-raw" /opt/var/adguard-vpn-panel-v1-backups "$legacy-backups" "$current-backups"; do
    if [ "$path" = "$legacy" ] && [ "$alias_left" = yes ]; then continue; fi
    if [ -L "$path" ]; then echo "ERROR: unexpected symlink: $path" >&2; exit 8; fi
    if [ -e "$path" ] && [ ! -d "$path" ]; then echo "ERROR: not a directory: $path" >&2; exit 8; fi
  done
  moved=no
  committed=no
  old_locked=no
  finish_install() {
    rc=$?
    trap - EXIT HUP INT TERM
    set +e
    restored=yes
    if { [ "$moved" = yes ] || [ "$committed" = yes ]; } && [ -L "$legacy" ] && [ "$(readlink "$legacy")" = "$current" ]; then
      rm -f "$legacy" || rc=8
    fi
    if [ "$committed" = no ]; then
      if [ -n "${PANEL_ROLLBACK:-}" ] && [ -f "$PANEL_ROLLBACK/publishing" ]; then
        if [ -s "$PANEL_ROLLBACK/panel.tgz" ]; then
          tar -xzf "$PANEL_ROLLBACK/panel.tgz" -C / || { restored=no; echo 'ERROR: file rollback failed' >&2; }
        fi
        while IFS= read -r added; do
          [ ! -f "$added" ] || rm -f "$added" || restored=no
        done < "$PANEL_ROLLBACK/added"
      fi
      if [ "$moved" = yes ] && [ ! -e "$legacy" ] && [ ! -L "$legacy" ]; then
        mv "$current" "$legacy" || echo 'ERROR: state rollback failed' >&2
      fi
    fi
    if [ "$committed" = no ] && [ -n "${PANEL_ROLLBACK:-}" ]; then
      if [ "$restored" = yes ]; then
        rm -f "$PANEL_ROLLBACK/verifier.gz" "$PANEL_ROLLBACK/panel.tgz" "$PANEL_ROLLBACK/added" "$PANEL_ROLLBACK/publishing"
        rmdir "$PANEL_ROLLBACK" 2>/dev/null || true
      else
        echo "ERROR: incomplete rollback, retained $PANEL_ROLLBACK" >&2
        rc=8
      fi
    fi
    if [ "$old_locked" = yes ]; then rmdir "$old_gate" 2>/dev/null || true; fi
    rmdir "$gate" 2>/dev/null || true
    exit "$rc"
  }
  unset PANEL_ROLLBACK
  mkdir "$gate" 2>/dev/null || { echo 'ERROR: VPN operation busy. Retry installation later.' >&2; exit 8; }
  trap finish_install EXIT
  trap 'exit 8' HUP INT TERM
  mkdir "$old_gate" 2>/dev/null || { echo 'ERROR: previous VPN operation busy.' >&2; exit 8; }
  old_locked=yes
  if [ "$alias_left" = yes ]; then
    [ "$(readlink "$legacy")" = "$current" ] || exit 8
  fi
  if [ -d "$state/self-update/lock" ] || [ -f "$state/self-update/pending" ] || [ -d "$state/cli-update.lock" ] || [ -d "$state/exclusions/lock" ]; then
    echo 'ERROR: update or list lock present. Cleanup cancelled.' >&2
    exit 8
  fi
  cleanup_mode=clean
  # BEGIN historical cleanup
  removed=0
  candidate_kb=0
  discard() {
    [ -f "$1" ] && [ ! -L "$1" ] || return 0
    if [ "$cleanup_mode" = preview ]; then
      size=$(wc -c < "$1" | awk '{print int(($1+1023)/1024)}')
      candidate_kb=$((candidate_kb+size))
    else
      rm -f "$1"
    fi
    removed=$((removed + 1))
  }
  if [ "$cleanup_mode" != preview ]; then
    echo 'Installer cleanup: space before (KiB)'
    df -k /opt
  fi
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
      [ "$cleanup_mode" = preview ] || rmdir "$job" 2>/dev/null || true
    done
    [ "$cleanup_mode" = preview ] || rmdir "$day" 2>/dev/null || true
  done
  # Only the selected profile, never follow a link through a parent.
  if [ -n "${CLI_HOME:-}" ]; then
    logs="$CLI_HOME/.local/share/adguardvpn-cli"
    if [ -d "$logs" ] && [ "$(cd "$logs" && pwd -P)" = "$logs" ]; then
      for file in "$logs"/app.log.* "$logs"/tunnel.log.*; do
        case "${file##*.}" in ''|*[!0-9]*) continue;; esac
        discard "$file"
      done
    fi
  fi
  # Retain the newest scheduler snapshot of each type until the next install.
  for prefix in crontab-root S20adguard-vpn-panel-crond; do
    last=''
    for file in "$current-backups/$prefix"-*; do
      [ -f "$file" ] && [ ! -L "$file" ] || continue
      printf '%s\n' "${file##*/}" | grep -Eq "^$prefix-[0-9]{8}-[0-9]{6}-[0-9]+$" || continue
      [ -z "$last" ] || discard "$last"
      last=$file
    done
  done
  # END historical cleanup
  echo "Installer cleanup: removed $removed files. Space after (KiB)"
  df -k /opt
  df -k /opt | awk 'END {exit !(NF >= 5 && $(NF-2) ~ /^[0-9]+$/ && $(NF-2) > 0)}' ||
    { echo 'ERROR: no usable space on /opt after cleanup.' >&2; exit 8; }
