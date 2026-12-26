#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
sed -n '/^elf_target() {/,/^case "${1:-}" in/{ /^case /d; p; }' panel/backend/cli-update.sh > "$work/functions"
cd "$work"
. ./functions
WORK_DIR=$PWD
log_event() { :; }
fail() { exit 8; }
df() { printf 'long-device\n 56424 32680 %s 61%% /opt\n' "$available"; }
for available in 20824 26816 127052; do require_space /opt 15996; done
for available in 2948 15995 invalid; do
  if (require_space /opt 15996); then exit 1; fi
done
# Real MIPSEL archive and unpacked executable sizes, in bytes.
available=127052
require_space /tmp "$(((5763885+1023)/1024+512))"
available=20824
require_space /opt "$(((16400692+1023)/1024+256))"
available=15996
require_space /opt 15996
available=26816
STATE_DIR=$PWD
WORK_DIR=$PWD
TX=$PWD/tx
BACKUP=$PWD/backup
CLI_REAL=$PWD/installed
TARGET_VERSION=1.9.4
dir=adguardvpn-cli-1.9.4-linux-mipsel
mkdir tx backup "$dir"
printf '\177ELF\001\001\001\000\000\000\000\000\000\000\000\000\002\000\010\000' > backup/adguardvpn-cli
printf '\177ELF\001\002\001\000\000\000\000\000\000\000\000\000\000\002\000\010' > wrong
printf '\001\000\000\000\340\137\061\000\064\000\000\000\074\076\372\000\005\020\000\160' >> backup/adguardvpn-cli
cp backup/adguardvpn-cli wrong-flags
printf X | dd of=wrong-flags bs=1 seek=39 conv=notrunc 2>/dev/null
test "$(elf_target wrong)" = mips
test "$(elf_target backup/adguardvpn-cli)" = mipsel
if elf_target /dev/null; then exit 1; fi
printf '%s\n' '#!/bin/sh' 'sha256sum "$2"' > panel-verify
chmod +x panel-verify
timeout() { echo 'AdGuard VPN CLI v1.9.4'; }
fetch_https() {
  case "$1" in
    https://api.github.com/*/v1.9.4) cp meta "$3";;
    https://github.com/*/"$dir.tar.gz") cp archive "$3";;
    *) return 1;;
  esac
}
package() {
  cp "$1" "$dir/adguardvpn-cli"
  tar -czf archive "$dir"
  hash=$(sha256sum archive | cut -d' ' -f1)
  printf '{"tag_name":"v1.9.4","draft":false,"prerelease":false,"assets":[{"name":"%s.tar.gz","size":%s,"digest":"sha256:%s"}]}\n' "$dir" "$(wc -c < archive)" "$hash" > meta
}
echo original > installed
package wrong
if official_archive; then exit 1; fi
grep -qx original installed
package wrong-flags
if official_archive; then exit 1; fi
grep -qx original installed
package backup/adguardvpn-cli
cp archive good
printf X | dd of=archive bs=1 count=1 conv=notrunc 2>/dev/null
if official_archive; then exit 1; fi
grep -qx original installed
cp good archive
official_archive
cmp installed backup/adguardvpn-cli
echo 'Resource and archive fixtures passed'
