# Shared by install.sh, uninstall.sh and check.sh. Not meant to be run directly.
# shellcheck shell=bash disable=SC2034

# The open-source unlock script, installed as ModemManager's hook for this modem.
UNLOCK_SCRIPT=dw5934e-fcc-unlock
UNLOCK_ID=105b:e11d

# Everything below is only used with --with-foxflss.
MODULE=foxconn_local
UPSTREAM=foxconn-pc/fii_linux
UPSTREAM_VERSION=1.0.12
UPSTREAM_COMMIT=68065cf7e2b9c3c3a949f2913a1f75a686db9659
# ModemManager looks here first, on every distribution. The directory for packages
# (below /usr/lib, /usr/lib64, ...) differs between them.
HOOK_DIR=/etc/ModemManager/fcc-unlock.d
STATE_DIR=/var/lib/wwan-dw5934e
MANIFEST=$STATE_DIR/manifest
FOXFLSS_LOG_DIR=/var/log/FoxFlss/Log

# sha256 | path in the upstream repository | destination | mode
FILES=(
  "ce05c0884dc9d342452196b377fdfe3cc7e8a4074d4c4935fc06bb48ccc1d6db|Application/FoxFlss/bin/FoxFlss|/usr/bin/FoxFlss|0755"
  "6647abc10a985ca9f665cf149fd7770385a4a47e70f295ad0b9477c75bf90221|Application/FoxFlss/data/DW5932e_RF.dat|/opt/foxconn/data/DW5932e_RF.dat|0644"
  "e4ecdab7d57485a400ab1708adc0a0f1724271528adb125c803f658ca15eaaae|Application/FoxFlss/data/DW5934e_RF.dat|/opt/foxconn/data/DW5934e_RF.dat|0644"
  "9bd9e749d1e3aef59d12d1b5ae1ce6023197928f83b8510f7f4df2dd81378022|LICENSE|/opt/foxconn/LICENSE|0644"
  "eb980a29b0645b28487023bf6ff30144649d7a81d6af118260a17cadd5ffe1ad|Application/FoxFlss/data/DW593Xe|$HOOK_DIR/DW593Xe|0755"
  "bebab9b98e4ee96f28c537e850d988fe7328025823bac2fd329dd2623ff6cb6b|Application/FoxFlss/data/FoxFlss.service|/etc/systemd/system/FoxFlss.service|0644"
)

# FoxFlss 1.0.12 as shipped in Dell's Ubuntu 24.04 recovery image: the same
# program with its symbol table stripped.
FOXFLSS_DELL_SHA=2818a5af79a9f757c64ba6443f237536b104732cd4766655cd401271be04cee9

HOOK_IDS=(105b:e0f5 105b:e0f9 105b:e11d)

# Does the system Python have libmbim's GObject bindings?
have_mbim_bindings() {
  python3 -I -c 'import gi; gi.require_version("Mbim", "1.0"); from gi.repository import Mbim' 2>/dev/null
}

# dmidecode, semodule and others may not be in the PATH of a normal user.
PATH=$PATH:/usr/sbin:/sbin

sha() { sha256sum -- "$1" | cut -d' ' -f1; }

# Reads sysfs instead of calling lspci, which can wake a sleeping GPU.
find_modem() {
  local d id known
  for d in /sys/bus/pci/devices/*; do
    id="$(<"$d/vendor"):$(<"$d/device")"
    id=${id//0x/}
    for known in "${HOOK_IDS[@]}"; do
      [[ $id == "$known" ]] && { echo "$id"; return 0; }
    done
  done
  return 1
}
