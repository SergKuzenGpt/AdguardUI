#!/usr/bin/env bash
IFS= read -r entry || exit 2
IFS= read -r probe || exit 2
printf '%s\n' '(config)> Command not found'
exit 7
