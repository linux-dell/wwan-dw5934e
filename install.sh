#!/bin/bash
# Installs the FCC unlock for DW5934e modems: by default the open-source script,
# or with --with-foxflss Foxconn's tool and an SELinux policy for it.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
. ./common.sh

usage() {
  cat <<EOF2
Usage: sudo ./install.sh [options]

  --with-foxflss  install Foxconn's closed-source FoxFlss instead of the open-source
                  script. FoxFlss also updates the RF data in the modem.
  --policy-only   with FoxFlss already set up: install only the SELinux policy
  --dry-run       show what would be done, change nothing (root not needed)
  --force         continue on unsupported hardware, and replace existing files
                  that differ (a .bak copy is kept)
  -h, --help      show this help
EOF2
}

foxflss=0 policy_only=0 dry=0 force=0
for a in "$@"; do
  case $a in
    --with-foxflss) foxflss=1 ;;
    --policy-only) foxflss=1 policy_only=1 ;;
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
((foxflss)) && [[ $(uname -m) != x86_64 ]] && die "FoxFlss is only available for x86_64"
[[ -d /run/systemd/system ]] || die "this system does not use systemd"
distro=$(. /etc/os-release && echo "$ID")
[[ $distro != nixos ]] || die "NixOS does not work with this installer"
if ((foxflss && !dry && !policy_only)) && [[ -z $DESTDIR && ! -w /usr/bin ]]; then
  die "/usr is read-only. Immutable systems do not work with --with-foxflss"
fi
if [[ $distro != fedora ]]; then
  say "CAUTION: this has only been tested on Fedora, not on $distro."
  ((foxflss)) && say "It installs system files and runs closed-source software as root, which could" ||
    say "It installs a file that ModemManager runs as root, which could"
  say "break an unusual system. Press Ctrl+C now to stop."
  if ((!dry)) && [[ -z $DESTDIR ]]; then sleep 10; fi
fi
if modem=$(find_modem); then
  say "Found modem $modem in ${product:-unknown model}"
  if ((!foxflss)) && [[ $modem != "$UNLOCK_ID" ]]; then
    die "the open-source script only supports $UNLOCK_ID. For $modem, try --with-foxflss"
  fi
  [[ $modem == "$UNLOCK_ID" ]] || say "Note: only $UNLOCK_ID (DW5934e) has been tested"
else
  unsupported "no supported modem found (looked for ${HOOK_IDS[*]})"
fi

# A different method from an earlier run would leave two unlock tools behind.
if [[ -f $DESTDIR$MANIFEST ]]; then
  if ((foxflss)) && grep -qF "|$HOOK_DIR/$UNLOCK_ID" "$DESTDIR$MANIFEST" &&
     ! grep -qF '|/usr/bin/FoxFlss' "$DESTDIR$MANIFEST"; then
    die "the open-source script is installed. Run sudo ./uninstall.sh first"
  fi
  if ((!foxflss)) && grep -qF '|/usr/bin/FoxFlss' "$DESTDIR$MANIFEST"; then
    die "FoxFlss was installed by an earlier version. Run sudo ./uninstall.sh first,
or keep it with: sudo ./install.sh --with-foxflss"
  fi
fi

selinux=1
if ! command -v selinuxenabled >/dev/null || ! selinuxenabled; then
  selinux=0
  ((policy_only)) && die "SELinux is disabled, there is no policy to install"
  ((foxflss)) && say "SELinux is disabled: skipping the policy"
fi

need=(mmcli)
((selinux)) && need+=(restorecon)
((selinux && foxflss)) && need+=(checkmodule semodule_package semodule)
((foxflss && !policy_only)) && need+=(curl pgrep dmidecode)
((foxflss)) || need+=(python3)
for c in "${need[@]}"; do
  command -v "$c" >/dev/null && continue
  [[ $distro == fedora ]] &&
    die "$c not found. Run: sudo dnf install ModemManager python3-gobject checkpolicy policycoreutils curl procps-ng dmidecode"
  die "$c not found. Install the package that provides it and try again"
done
if ((!foxflss)) && ! have_mbim_bindings; then
  case $distro in
    fedora) hint="sudo dnf install python3-gobject libmbim" ;;
    debian|ubuntu) hint="sudo apt install python3-gi gir1.2-mbim-1.0" ;;
    arch) hint="sudo pacman -S python-gobject libmbim" ;;
    *) hint="install PyGObject and libmbim's GObject introspection data" ;;
  esac
  die "Python cannot load libmbim. Run: $hint"
fi

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

record() {
  ((dry)) && return
  mkdir -p "$DESTDIR$STATE_DIR"
  touch "$DESTDIR$MANIFEST"
  # One line per path, newest checksum wins.
  { grep -vF "|$2" "$DESTDIR$MANIFEST" || true; echo "$1|$2"; } >"$tmp/manifest"
  cp "$tmp/manifest" "$DESTDIR$MANIFEST"
}
hook_dirs() {
  for d in "${HOOK_DIR%/*}" "$HOOK_DIR"; do
    [[ -d $DESTDIR$d ]] && continue
    run install -d -m 0755 "$DESTDIR$d"
    record dir "$d"
  done
}
done_message() {
  say
  if ((dry)); then say "Dry run finished, nothing was changed."; exit 0; fi
  say "Done. Next steps:"
  say "  1. Turn mobile broadband on:  nmcli radio wwan on"
  say "  2. Set up the connection, see \"Connect\" in README.md"
  say "  3. Check the result:          sudo ./check.sh"
}

### Default: the open-source script
if ((!foxflss)); then
  dst=$HOOK_DIR/$UNLOCK_ID
  want=$(sha "$UNLOCK_SCRIPT")
  if [[ -f $DESTDIR$dst && ! -L $DESTDIR$dst && $(sha "$DESTDIR$dst") == "$want" ]]; then
    say "Already installed: $dst"
    record "$want" "$dst"   # identical to ours, so uninstall.sh may remove it
  else
    if [[ -e $DESTDIR$dst || -L $DESTDIR$dst ]]; then
      ((force)) || die "$dst already exists (another unlock tool?).
Use --force to replace it; a .bak copy is kept."
      run mv -f -- "$DESTDIR$dst" "$DESTDIR$dst.bak"
    fi
    hook_dirs
    say "Installing the unlock script as $dst"
    run install -m 0755 "$UNLOCK_SCRIPT" "$DESTDIR$dst"
    record "$want" "$dst"
    [[ -z $DESTDIR ]] && ((selinux)) && run restorecon -F "$dst"
  fi
  if ((!dry)) && [[ -z $DESTDIR ]]; then
    "$DESTDIR$dst" --check "$(ls /sys/class/wwan 2>/dev/null | grep -m1 mbim || echo none)" >/dev/null 2>&1 &&
      say "The script can talk to the modem." ||
      say "Note: the script could not reach the modem yet. That is normal if it is still starting."
  fi
  done_message
  exit 0
fi

### --with-foxflss: download everything before changing the system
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

if ((!policy_only)); then
  hook_dirs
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
done_message
