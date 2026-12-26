#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export PANEL_STATE_DIR="$work/state" PANEL_RUNTIME_CLI="$work/mock"
export PANEL_CLI_OUTPUT_HELPER="$PWD/panel/backend/cli-output.sh"
export XDG_DATA_HOME="$work/data" XDG_CONFIG_HOME="$work/config" XDG_CACHE_HOME="$work/cache"
export FIXTURE="$work"
mkdir -p "$PANEL_STATE_DIR" "$XDG_DATA_HOME/adguardvpn-cli"
echo secret > "$XDG_DATA_HOME/adguardvpn-cli/app.log.1"
sed 's|^CGI_LOCK=.*|CGI_LOCK="$FIXTURE/gate"|' panel/backend/cli-update.sh > "$work/update.sh"
cat > "$work/mock" <<'MOCK'
#!/bin/sh
case "$1" in
  --version) echo "AdGuard VPN CLI v$(cat "$FIXTURE/version")";;
  status) echo 'VPN is disconnected';;
  site-exclusions) echo "Exclusions for $(echo "$4" | tr a-z A-Z) mode:"; echo private.example;;
  update)
    test -f "$PWD/rollback/general.txt" && test -f "$PWD/rollback/selective.txt" || exit 3
    test "$(ls "$PWD/rollback" | wc -l)" -eq 3 || exit 4
    echo called >> "$FIXTURE/calls"
    if [ -f "$FIXTURE/fail" ]; then
      mv "$FIXTURE/mock" "$FIXTURE/broken"
      exit 5
    fi
    echo '1.9.10' > "$FIXTURE/version";;
  *) exit 6;;
esac
MOCK
chmod +x "$work/mock"
run() {
  mkdir "$PANEL_STATE_DIR/cli-update.lock"
  echo '123-45' > "$PANEL_STATE_DIR/cli-update.lock/job_id"
  echo '{"version":"1.9.4"}' > "$PANEL_STATE_DIR/cli-update-notice.json"
  sh "$work/update.sh" run 123-45
}
echo 1.9.3 > "$work/version"
status=$PANEL_STATE_DIR/cli-update-status.json
run || { cat "$status"; exit 1; }
jq -e '.result=="success" and .new_version=="1.9.10" and .backup==null' "$status" >/dev/null
test ! -e "$work/rollback"
test ! -e "$PANEL_STATE_DIR/cli-update-raw"
test ! -e "$PANEL_STATE_DIR/cli-update-backups"
! grep -q 'private.example' "$PANEL_STATE_DIR"/*.jsonl
run
test "$(wc -l < "$work/calls")" -eq 1
test ! -f "$PANEL_STATE_DIR/cli-update-notice.json"
echo 1.9.3 > "$work/version"
touch "$work/fail"
if run; then exit 1; fi
jq -e '.result=="error" and .backup==null and (.message|contains("кодом 5"))' "$status" >/dev/null
test ! -d "$work/mock.panel-recovery"
rm "$work/fail"
run
jq -e '.result=="success"' "$status" >/dev/null
test ! -d "$PANEL_STATE_DIR/cli-update.lock"
test -s "$XDG_DATA_HOME/adguardvpn-cli/app.log.1"
# A lost worker and missing executable, with no RAM backup after reboot.
tx="$work/mock.panel-recovery"
mkdir "$tx"
echo '1.9.10' > "$tx/pending"
: > "$tx/location"
mv "$work/mock" "$tx/old"
recover() {
  mkdir "$PANEL_STATE_DIR/cli-update.lock"
  echo '123-46' > "$PANEL_STATE_DIR/cli-update.lock/job_id"
  sh "$work/update.sh" recover 123-46
}
mv "$tx/old" "$tx/held"
if recover; then exit 1; fi
test -s "$tx/pending"
mv "$tx/held" "$tx/old"
recover
test -x "$work/mock"
test ! -d "$tx"
jq -e '.phase=="interrupted" and .result=="error"' "$status" >/dev/null
echo 'CLI transaction fixtures passed'
