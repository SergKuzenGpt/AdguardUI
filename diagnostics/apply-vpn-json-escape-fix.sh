#!/opt/bin/sh
# Replaces only json_escape() in the audited vpn.cgi.
# This script changes the router. Run it only after reviewing its output.

PATH=/opt/bin:/opt/sbin:/opt/usr/bin:/opt/usr/sbin:/bin:/sbin:/usr/bin:/usr/sbin
export PATH

SOURCE='/opt/share/www/cgi-bin/vpn.cgi'
EXPECTED_SHA='d5d15fcf06c7dc5d79ed56095fd9c3637aa90d001a3526822b02920e69e77b28'
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="/opt/var/vpn.cgi.backup-$STAMP"
FUNCTION_FILE="/tmp/vpn-panel-json-escape.$$.sh"
NEW_FILE="/tmp/vpn.cgi.new.$$"

cleanup() {
  rm -f "$FUNCTION_FILE" "$NEW_FILE"
}

fail() {
  echo "ERROR: $1" >&2
  cleanup
  exit 1
}

trap cleanup EXIT HUP INT TERM

[ -f "$SOURCE" ] || fail "CGI file not found: $SOURCE"
[ -x /opt/bin/sh ] || fail 'Entware shell not found: /opt/bin/sh'

CURRENT_SHA="$(sha256sum "$SOURCE" | awk '{print $1}')"
echo "Current SHA-256: $CURRENT_SHA"
[ "$CURRENT_SHA" = "$EXPECTED_SHA" ] || fail 'CGI differs from the audited version; stop and run runtime audit again.'

cat > "$FUNCTION_FILE" <<'EOF'
json_escape() {
  awk '
    function escape_json(s,    i, c, out) {
      out = ""
      for (i = 1; i <= length(s); i++) {
        c = substr(s, i, 1)
        if (c == "\\") out = out "\\\\"
        else if (c == "\"") out = out "\\\""
        else if (c == "\r") out = out "\\r"
        else if (c == "\t") out = out "\\t"
        else if (c == sprintf("%c", 8)) out = out "\\b"
        else if (c == sprintf("%c", 12)) out = out "\\f"
        else out = out c
      }
      return out
    }

    {
      if (NR > 1) printf "\\n"
      printf "%s", escape_json($0)
    }'
}
EOF

awk -v replacement="$FUNCTION_FILE" '
  $0 == "json_escape() {" {
    while ((getline line < replacement) > 0) print line
    close(replacement)
    skipping = 1
    found = 1
    next
  }
  skipping && $0 == "}" {
    skipping = 0
    next
  }
  !skipping { print }
  END {
    if (!found || skipping) exit 42
  }
' "$SOURCE" > "$NEW_FILE" || fail 'Could not build replacement CGI.'

/opt/bin/sh -n "$NEW_FILE" || fail 'Replacement CGI has invalid shell syntax.'
grep -F 'function escape_json' "$NEW_FILE" >/dev/null 2>&1 || fail 'Replacement json_escape() was not inserted.'

cp "$SOURCE" "$BACKUP" || fail "Could not create backup: $BACKUP"
chmod 700 "$BACKUP" || fail "Could not protect backup: $BACKUP"
chmod 755 "$NEW_FILE" || fail 'Could not set CGI permissions.'
mv "$NEW_FILE" "$SOURCE" || fail 'Could not install replacement CGI.'

echo "Installed JSON escaping fix. Backup: $BACKUP"
echo 'No lighttpd restart is required; CGI is loaded for each request.'
echo 'Next: run diagnostics/test-cgi-json.ps1 from Windows.'
