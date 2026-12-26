#!/usr/bin/env bash
IFS= read -r entry || exit 2
[ "$entry" = 'exec sh' ] || exit 2
# The first probe arrives while Keenetic is changing from CLI to Entware.
IFS= read -r ignored || exit 2
sleep 0.2
exec bash -s
