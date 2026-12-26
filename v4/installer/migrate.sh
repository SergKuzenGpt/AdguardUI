# Both paths have the same parent. Do not copy or merge settings.
if [ "$state" = "$legacy" ]; then
  [ ! -e "$current" ] && [ ! -L "$current" ] && [ ! -L "$legacy" ] || exit 8
  [ ! -d "$legacy/cli-update.lock" ] && [ ! -d "$legacy/exclusions/lock" ] || exit 8
  mv "$legacy" "$current"
  moved=yes
  # A still running old worker must not recreate a second state directory.
  ln -s "$current" "$legacy"
  [ -L "$legacy" ] || exit 8
  echo 'Panel state migrated to the version-independent directory.'
else
  mkdir -p "$current"
fi
