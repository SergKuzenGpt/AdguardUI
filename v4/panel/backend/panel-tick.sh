#!/opt/bin/sh
# Keep recovery reachable even when the candidate CGI or snapshot worker is broken.
[ "$1" = probe ] && { echo panel-tick-v1; exit 0; }
[ "$1" = scheduled ] || exit 1
state=/opt/var/adguard-vpn-panel
worker="$state/panel-update.sh"
journal="$state/self-update"
# During an interrupted publication use the worker that created the journal.
if [ -f "$journal/pending" ] && [ -f "$journal/saved/backend/panel-update.sh" ]; then
  worker="$journal/saved/backend/panel-update.sh"
fi
/opt/bin/sh "$worker" tick </dev/null >/dev/null 2>&1 &
[ ! -f "$state/self-update/pending" ] || exit 0
exec /opt/bin/sh /opt/share/www/cgi-bin/snapshot-worker.sh scheduled
