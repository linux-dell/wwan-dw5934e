#!/bin/bash
# Installs the SELinux policy and Foxconn's FCC unlock tool for DW5934e modems.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
. ./common.sh

usage() {
  cat <<EOF
Usage: sudo ./install.sh [options]

  --policy-only  install only the SELinux policy (FoxFlss is already set up)
  --dry-run      show what would be done, change nothing (root not needed)
  --force        continue on unsupported hardware, and replace existing files
                 that differ (a .bak copy is kept)
  -h, --help     show this help

FoxFlss is closed-source software from Foxconn. It is downloaded from
https://github.com/$UPSTREAM (v$UPSTREAM_VERSION) and runs as root.
EOF
}

policy_only=0 dry=0 force=0
for a in "$@"; do
  case $a in
    --policy-only) policy_only=1 ;;
    --dry-run) dry=1 ;;
    --force) force=1 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done

# For testing: copy files below this directory, leave the running system alone.
DESTDIR=${DESTDIR:-}

say() { printf '%s\n' "$*"; }
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
unsupported() {
  if ((force)); then say "Warning: $1 (continuing: --force)"
  else die "$1. Use --force to continue at your own risk."; fi
}
run() {
  if ((dry)); then say "  would run: $*"; else "$@"; fi
}

if ((!dry)) && [[ -z $DESTDIR && $EUID -ne 0 ]]; then
  die "run this with sudo, or use --dry-run"
fi

### Checks
vendor=$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null || true)
product=$(cat /sys/class/dmi/id/product_name 2>/dev/null || true)
[[ $vendor == Dell* ]] || unsupported "this is not a Dell computer (${vendor:-unknown vendor})"
[[ $(uname -m) == x86_64 ]] || die "FoxFlss is only available for x86_64"
[[ -d /run/systemd/system ]] || die "this system does not use systemd"
distro=$(. /etc/os-release && echo "$ID")
[[ $distro != nixos ]] || die "NixOS does not work with this installer"
if ((!dry && !policy_only)) && [[ -z $DESTDIR && ! -w /usr/bin ]]; then
  die "/usr is read-only. Immutable systems do not work with this installer"
fi
if [[ $distro != fedora ]]; then
  say "CAUTION: this has only been tested on Fedora, not on $distro."
  say "It installs system files and runs closed-source software as root, which could"
  say "break an unusual system. Press Ctrl+C now to stop."
  if ((!dry)) && [[ -z $DESTDIR ]]; then sleep 10; fi
fi
if modem=$(find_modem); then
  say "Found modem $modem in ${product:-unknown model}"
  [[ $modem == 105b:e11d ]] || say "Note: only 105b:e11d (DW5934e) has been tested"
else
  unsupported "no supported modem found (looked for ${HOOK_IDS[*]})"
fi

selinux=1
if ! command -v selinuxenabled >/dev/null || ! selinuxenabled; then
  selinux=0
  ((policy_only)) && die "SELinux is disabled, there is no policy to install"
  say "SELinux is disabled: skipping the policy"
fi

need=()
((selinux)) && need+=(checkmodule semodule_package semodule restorecon)
((policy_only)) || need+=(curl pgrep dmidecode mmcli)
for c in "${need[@]}"; do
  command -v "$c" >/dev/null && continue
  [[ $distro == fedora ]] &&
    die "$c not found. Run: sudo dnf install checkpolicy policycoreutils curl procps-ng dmidecode ModemManager"
  die "$c not found. Install the package that provides it and try again"
done

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

### Decide what to copy and download everything before changing the system
todo=()
if ((!policy_only)); then
  for entry in "${FILES[@]}"; do
    IFS='|' read -r want src dst mode <<<"$entry"
    if [[ -e $DESTDIR$dst ]]; then
      have=$(sha "$DESTDIR$dst")
      if [[ $have == "$want" || ( $dst == /usr/bin/FoxFlss && $have == "$FOXFLSS_DELL_SHA" ) ]]; then
        say "Already installed: $dst"
        continue
      fi
      ((force)) || die "$dst exists but is not v$UPSTREAM_VERSION.
Use --policy-only to keep your version, or --force to replace it."
    fi
    todo+=("$entry")
  done
  for entry in "${todo[@]}"; do
    IFS='|' read -r want src dst mode <<<"$entry"
    url=https://raw.githubusercontent.com/$UPSTREAM/$UPSTREAM_COMMIT/$src
    if ((dry)); then say "  would download: $url"; continue; fi
    say "Downloading $src"
    curl -fsSL --proto '=https' --retry 2 --max-time 60 -o "$tmp/${src##*/}" "$url" ||
      die "download failed: $url"
    [[ $(sha "$tmp/${src##*/}") == "$want" ]] || die "checksum mismatch: $src"
  done
fi

### Policy first, so FoxFlss never runs without it
if ((selinux)); then
  say "Building the SELinux policy"
  checkmodule -M -m -o "$tmp/$MODULE.mod" "$MODULE.te" >/dev/null
  semodule_package -o "$tmp/$MODULE.pp" -m "$tmp/$MODULE.mod"
  if [[ -n $DESTDIR ]]; then say "DESTDIR is set: not loading the policy"
  else run semodule -i "$tmp/$MODULE.pp"; fi
fi

### Files
record() {
  ((dry)) && return
  mkdir -p "$DESTDIR$STATE_DIR"
  touch "$DESTDIR$MANIFEST"
  # One line per path, newest checksum wins.
  { grep -vF "|$2" "$DESTDIR$MANIFEST" || true; echo "$1|$2"; } >"$tmp/manifest"
  cp "$tmp/manifest" "$DESTDIR$MANIFEST"
}

if ((!policy_only)); then
  for d in "${HOOK_DIR%/*}" "$HOOK_DIR"; do
    [[ -d $DESTDIR$d ]] && continue
    run install -d -m 0755 "$DESTDIR$d"
    record dir "$d"
  done
  for entry in "${todo[@]}"; do
    IFS='|' read -r want src dst mode <<<"$entry"
    [[ -e $DESTDIR$dst ]] && run cp -a -- "$DESTDIR$dst" "$DESTDIR$dst.bak"
    run install -D -m "$mode" "$tmp/${src##*/}" "$DESTDIR$dst"
    record "$want" "$dst"
  done
  for id in "${HOOK_IDS[@]}"; do
    link=$HOOK_DIR/$id
    [[ -e $DESTDIR$link || -L $DESTDIR$link ]] && continue
    run ln -s DW593Xe "$DESTDIR$link"
    record link "$link"
  done
  if [[ -z $DESTDIR ]]; then
    ((selinux)) && run restorecon -RF /usr/bin/FoxFlss /opt/foxconn "${HOOK_DIR%/*}" /etc/systemd/system/FoxFlss.service
    run systemctl daemon-reload
    if ! systemctl is-enabled --quiet FoxFlss.service 2>/dev/null; then
      say "Enabling FoxFlss.service (the first run can take up to a minute)"
      run systemctl enable --now FoxFlss.service ||
        say "Warning: FoxFlss reported an error. See: journalctl -b -u FoxFlss"
    fi
  fi
fi

say
if ((dry)); then say "Dry run finished, nothing was changed."; exit 0; fi
say "Done. Next steps:"
say "  1. Turn mobile broadband on:  nmcli radio wwan on"
say "  2. Set up the connection, see \"Connect\" in README.md"
say "  3. Check the result:          sudo ./check.sh"
