#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# Substitute only literal roots, never run the production paths in fixtures.
sed 's|/opt/|./opt/|g;s|/tmp/|./tmp/|g;s|df -k /opt|df -k .|g;s|-C / |-C . |g' installer/cleanup.sh > "$work/test.sh"
case "$(uname)" in
  MINGW*|MSYS*) sed '/^  ln -s /d;/^  \[ -L /d' installer/migrate.sh >> "$work/test.sh";;
  *) cat installer/migrate.sh >> "$work/test.sh";;
esac
cat >> "$work/test.sh" <<'EOF'
if [ "${FAIL:-0}" = 1 ]; then
  PANEL_ROLLBACK=tmp/rollback
  mkdir "$PANEL_ROLLBACK"
  echo original > opt/application
  tar -czf "$PANEL_ROLLBACK/panel.tgz" opt/application
  echo opt/added > "$PANEL_ROLLBACK/added"
  touch "$PANEL_ROLLBACK/publishing"
  touch opt/added
  echo replaced > opt/application
fi
EOF
printf '\n%s\n' 'if [ "${FAIL:-0}" = 1 ]; then exit 9; fi' 'committed=yes' >> "$work/test.sh"
cd "$work"
mkdir tmp opt opt/var
export CLI_HOME="$(pwd -P)/profile"
logs="$CLI_HOME/.local/share/adguardvpn-cli"
mkdir -p "$logs" opt/var/adguard-vpn-panel-backups
touch "$logs/app.log.1" "$logs/tunnel.log.2" "$logs/app.log" "$logs/app.log.1.keep"
touch opt/var/adguard-vpn-panel-backups/crontab-root-20261226-210705-17207
touch opt/var/adguard-vpn-panel-backups/crontab-root-20261227-210705-17208
state=opt/var/adguard-vpn-panel-v2
b=$state/cli-update-backups
raw=$state/cli-update-raw/2026-12-24/123-45
mkdir -p "$b" "$raw" "$state/cli-update.lock"
archive=$b/cli-20261224-193146-123-45.tgz
touch "$archive" "$archive.state.json" "$archive.general.txt" "$archive.selective.txt"
touch "$b/cli-20261027-215126-123-45.tgz.general.txt" "$raw/backup.stderr"
touch "$archive.keep" "$raw/user.stdout" "$state/settings.json" "$state/favorites.json"
for v in v1 v2; do
  d=opt/var/adguard-vpn-panel-$v-backups
  mkdir "$d"
  touch "$d/panel-$v-20261224-193146.tgz" "$d/personal.tgz" "$d/crontab-root-20261224-193146-42"
done
if sh test.sh > first.log 2>&1; then exit 1; fi
test -f "$archive"
test ! -d tmp/adguard-vpn-panel-v2.lock
rmdir "$state/cli-update.lock"
mkdir -p outside/111-22
touch outside/111-22/backup.stderr
case "$(uname)" in MINGW*|MSYS*) ;; *) ln -s "$PWD/outside" "$state/cli-update-raw/2026-12-25";; esac
printf '%s\n' 'user settings' > "$state/settings.json"
current=opt/var/adguard-vpn-panel
mkdir "$current"
if sh test.sh > conflict.log 2>&1; then exit 1; fi
test -f "$archive"
rmdir "$current"
if FAIL=1 sh test.sh > second.log; then exit 1; else test "$?" -eq 9; fi
test ! -d "$current"
test ! -f opt/added
grep -q original opt/application
grep -q 'user settings' "$state/settings.json"
test -f outside/111-22/backup.stderr
grep -q 'removed 11 files' second.log
test ! -f "$archive"
for file in "$archive.keep" "$raw/user.stdout" "$state/settings.json" "$state/favorites.json" opt/var/*-backups/personal.tgz opt/var/*-backups/crontab-root-*; do
  test -f "$file"
done
sh test.sh > third.log
grep -q 'removed 0 files' third.log
test ! -e "$state"
grep -q 'user settings' "$current/settings.json"
touch "$current/cli-update-backups/cli-20261225-193146-456-78.tgz"
sh test.sh > fourth.log
grep -q 'removed 1 files' fourth.log
sh test.sh > fifth.log
grep -q 'removed 0 files' fifth.log
grep -q 'user settings' "$current/settings.json"
test ! -e "$logs/app.log.1" && test ! -e "$logs/tunnel.log.2"
test -f "$logs/app.log" && test -f "$logs/app.log.1.keep"
test ! -e opt/var/adguard-vpn-panel-backups/crontab-root-20261226-210705-17207
test -e opt/var/adguard-vpn-panel-backups/crontab-root-20261227-210705-17208
echo 'Installer cleanup fixtures passed'
