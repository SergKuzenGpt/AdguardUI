#!/usr/bin/env sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
URL_HELPER="$SCRIPT_DIR/../panel/backend/exclusions-url.sh"
. "$URL_HELPER"

assert_equal() {
  label="$1"; expected="$2"; actual="$3"
  if [ "$actual" != "$expected" ]; then
    printf '%s\nexpected: %s\nactual:   %s\n' "$label" "$expected" "$actual" >&2
    exit 1
  fi
}

while IFS='|' read -r label input expected; do
  [ -n "$label" ] || continue
  actual="$(exclusions_canonical_source_url "$input")"
  assert_equal "$label" "$expected" "$actual"
done <<'EOF'
pinned file|https://gist.githubusercontent.com/user/id/raw/bd0abaa091a14c25450d4ad9c94d7233a648259e/selective.txt|https://gist.githubusercontent.com/user/id/raw/selective.txt
pinned without file|https://gist.githubusercontent.com/user/id/raw/BD0ABAA091A14C25450D4AD9C94D7233A648259E|https://gist.githubusercontent.com/user/id/raw
permanent file|https://gist.githubusercontent.com/user/id/raw/selective.txt|https://gist.githubusercontent.com/user/id/raw/selective.txt
permanent without file|https://gist.githubusercontent.com/user/id/raw|https://gist.githubusercontent.com/user/id/raw
pinned query and fragment|https://gist.githubusercontent.com/user/id/raw/bd0abaa091a14c25450d4ad9c94d7233a648259e/selective.txt?foo=1&_=old&bar=two#part|https://gist.githubusercontent.com/user/id/raw/selective.txt?foo=1&bar=two#part
permanent repeated cache keys|https://gist.githubusercontent.com/user/id/raw/selective.txt?_=one&foo=1&_=two|https://gist.githubusercontent.com/user/id/raw/selective.txt?foo=1
similar host|https://gist.githubusercontent.com.example.org/user/id/raw/bd0abaa091a14c25450d4ad9c94d7233a648259e/file.txt?_=old|https://gist.githubusercontent.com.example.org/user/id/raw/bd0abaa091a14c25450d4ad9c94d7233a648259e/file.txt?_=old
ordinary source|https://example.org/list.txt?_=old&foo=1#part|https://example.org/list.txt?_=old&foo=1#part
non raw Gist path|https://gist.githubusercontent.com/user/id/archive/bd0abaa091a14c25450d4ad9c94d7233a648259e/file.txt|https://gist.githubusercontent.com/user/id/archive/bd0abaa091a14c25450d4ad9c94d7233a648259e/file.txt
EOF

gist_input='https://gist.githubusercontent.com/user/id/raw/bd0abaa091a14c25450d4ad9c94d7233a648259e/list.txt?foo=1&_=old&bar=2#fragment'
first_download="$(exclusions_source_download_url "$gist_input" 'job-general-100-10')"
second_download="$(exclusions_source_download_url "$gist_input" 'job-general-101-11')"
assert_equal 'cache-busted Gist URL' 'https://gist.githubusercontent.com/user/id/raw/list.txt?foo=1&bar=2&_=job-general-100-10#fragment' "$first_download"
[ "$first_download" != "$second_download" ] || { printf 'cache-busting tokens are not unique\n' >&2; exit 1; }
[ "$(printf '%s' "$first_download" | awk -F'_=' '{print NF-1}')" -eq 1 ] || { printf 'cache-busted URL contains multiple _ parameters\n' >&2; exit 1; }

ordinary_input='https://example.org/list.txt?foo=1#fragment'
assert_equal 'ordinary download URL' "$ordinary_input" "$(exclusions_source_download_url "$ordinary_input" token)"

state='{"general_url":"https://gist.githubusercontent.com/user/id/raw/bd0abaa091a14c25450d4ad9c94d7233a648259e/general.txt?_=old","selective_url":"https://example.org/selective.txt?_=keep","schedule":"05:00","last_scheduled_date":null}'
normalized_state="$(exclusions_normalize_state_json "$state")"
printf '%s' "$normalized_state" | jq -e '.general_url == "https://gist.githubusercontent.com/user/id/raw/general.txt" and .selective_url == "https://example.org/selective.txt?_=keep" and .schedule == "05:00"' >/dev/null

printf 'exclusions URL fixtures: OK\n'
