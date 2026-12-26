#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# Substitute only literal roots, never run the production paths in fixtures.
sed 's|/opt/|./opt/|g;s|/tmp/|./tmp/|g;s|df -k /opt|df -k .|g' installer/cleanup.sh > "$work/test.sh"
cd "$work"
mkdir tmp opt opt/var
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
sh test.sh > second.log
test -f outside/111-22/backup.stderr
grep -q 'removed 8 files' second.log
test ! -f "$archive"
for file in "$archive.keep" "$raw/user.stdout" "$state/settings.json" "$state/favorites.json" opt/var/*-backups/personal.tgz opt/var/*-backups/crontab-root-*; do
  test -f "$file"
done
sh test.sh > third.log
grep -q 'removed 0 files' third.log
echo 'Installer cleanup fixtures passed'
