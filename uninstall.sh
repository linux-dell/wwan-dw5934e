#!/bin/bash
# Removes the files that install.sh copied, and the SELinux policy if it was loaded.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
. ./common.sh

dry=0
case ${1:-} in
  '') ;;
  --dry-run) dry=1 ;;
  *) echo "Usage: sudo ./uninstall.sh [--dry-run]" >&2; exit 2 ;;
esac
DESTDIR=${DESTDIR:-}
run() { if ((dry)); then echo "  would run: $*"; else "$@"; fi; }

if ((!dry)) && [[ -z $DESTDIR && $EUID -ne 0 ]]; then
  echo "Error: run this with sudo, or use --dry-run" >&2; exit 1
fi

if [[ -f $DESTDIR$MANIFEST ]]; then
  dirs=()
  if [[ -z $DESTDIR ]] && grep -qF '|/etc/systemd/system/FoxFlss.service' "$MANIFEST"; then
    run systemctl disable FoxFlss.service || true
  fi
  while IFS='|' read -r want path; do
    f=$DESTDIR$path
    if [[ $want == dir ]]; then dirs=("$f" "${dirs[@]}")
    elif [[ $want == link ]]; then
      if [[ -L $f && $(readlink "$f") == DW593Xe ]]; then run rm -- "$f"; fi
    elif [[ -f $f ]]; then
      if [[ $(sha "$f") == "$want" ]]; then run rm -- "$f"
      else echo "Keeping $path: it was changed after installation"; fi
    fi
  done <"$DESTDIR$MANIFEST"
  run rm -- "$DESTDIR$MANIFEST"
  run rmdir --ignore-fail-on-non-empty "$DESTDIR$STATE_DIR"
  for d in "$DESTDIR/opt/foxconn/data" "$DESTDIR/opt/foxconn" "${dirs[@]}"; do
    if [[ -d $d ]]; then run rmdir --ignore-fail-on-non-empty "$d"; fi
  done
  [[ -z $DESTDIR ]] && run systemctl daemon-reload
else
  echo "No files installed by install.sh were found; leaving any other unlock tool alone."
fi

if [[ -z $DESTDIR ]] && command -v semodule >/dev/null; then
  if ((dry)); then run semodule -r "$MODULE"
  elif semodule -l | grep -qx "$MODULE"; then semodule -r "$MODULE"
  fi
fi
echo "Finished."
[[ -d $DESTDIR/var/log/FoxFlss ]] && echo "Logs in /var/log/FoxFlss were kept."
exit 0
