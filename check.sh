#!/bin/bash
# Read-only report. Prints no IMEI, ICCID, phone number, IP address or host name.
set -uo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")" || exit 1
. ./common.sh

row() { printf '%-22s %s\n' "$1" "$2"; }

row "Computer" "$(cat /sys/class/dmi/id/sys_vendor /sys/class/dmi/id/product_name 2>/dev/null | paste -sd' ')"
row "Platform ID" "$(cat /sys/class/dmi/id/product_sku 2>/dev/null)"
row "System" "$(. /etc/os-release; echo "$PRETTY_NAME"), kernel $(uname -r)"
row "ModemManager" "$(mmcli --version 2>/dev/null | awk 'NR==1 {print $2}')"
row "SELinux" "$(getenforce 2>/dev/null || echo 'not available')"
row "Modem PCI ID" "$(find_modem || echo 'NOT FOUND')"

hook=$HOOK_DIR/$UNLOCK_ID
if [[ -L $hook ]]; then method=foxflss
elif [[ -f $hook && $(sha "$hook") == "$(sha "$UNLOCK_SCRIPT")" ]]; then method=oss
elif [[ -f $hook ]]; then method=other
else method=none; fi
case $method in
  oss) row "Unlock method" "open-source script" ;;
  foxflss) row "Unlock method" "FoxFlss" ;;
  other) row "Unlock method" "unknown script in $hook (not from this version)" ;;
  none) row "Unlock method" "NONE for $UNLOCK_ID" ;;
esac

if [[ $method == oss ]]; then
  have_mbim_bindings && row "libmbim for Python" "ok" || row "libmbim for Python" "MISSING"
elif ! command -v selinuxenabled >/dev/null || ! selinuxenabled; then
  row "Policy module" "not needed, SELinux is off"
elif [[ $EUID -eq 0 ]]; then
  row "Policy module" "$(semodule -lfull 2>/dev/null | awk -v m="$MODULE" '$2==m {print "loaded, priority " $1; f=1} END {if (!f) print "NOT LOADED"}')"
else
  row "Policy module" "unknown (run with sudo)"
fi

[[ $method == oss ]] || for entry in "${FILES[@]}"; do
  IFS='|' read -r want _ dst _ <<<"$entry"
  [[ $dst == */LICENSE ]] && continue
  if [[ ! -e $dst ]]; then s=MISSING
  else
    have=$(sha "$dst")
    if [[ $have == "$want" ]]; then s="v$UPSTREAM_VERSION"
    elif [[ $have == "$FOXFLSS_DELL_SHA" ]]; then s="v$UPSTREAM_VERSION (Dell build)"
    else s="different version"; fi
  fi
  row "${dst##*/}" "$s"
done
if [[ $method != oss ]]; then
  id=$(find_modem) && row "Unlock hook" "$([[ -x $HOOK_DIR/$id ]] && echo "installed for $id" || echo "MISSING for $id")"
  row "Unlock service" "$(systemctl is-enabled FoxFlss.service 2>/dev/null || true), last result: $(systemctl show -P Result FoxFlss.service 2>/dev/null)"
elif systemctl is-enabled --quiet FoxFlss.service 2>/dev/null; then
  row "Unlock service" "FoxFlss.service is still enabled, run uninstall.sh and install.sh again"
fi
row "WWAN switch" "$(nmcli radio wwan 2>/dev/null)"

state=
if kv=$(mmcli -m any -K 2>/dev/null); then
  for k in state power-state unlock-required; do
    v=$(sed -n "s/^modem\.generic\.$k *: *//p" <<<"$kv")
    [[ $k == state ]] && state=$v
    row "Modem $k" "$v"
  done
  row "Registration" "$(sed -n 's/^modem\.3gpp\.registration-state *: *//p' <<<"$kv")"
else
  row "Modem" "not seen by ModemManager"
fi

echo
echo "This boot:"
if [[ $EUID -ne 0 ]] && ! id -nG | grep -qwE 'wheel|adm|systemd-journal'; then
  echo "  no permission to read the journal (run with sudo)"
  exit 0
fi

klog=$(journalctl -b -q --no-pager -o short-unix _TRANSPORT=kernel 2>/dev/null)
# Only look at what happened since the policy was last loaded, so that old denials
# do not count against a newly installed version.
alog=$(journalctl -b -q --no-pager -o short-unix _TRANSPORT=audit 2>/dev/null)
loaded=$(awk '/ MAC_POLICY_LOAD / {t=int($1)} END {print t+0}' <<<"$alog")
denials=$(awk -v t="$loaded" '$1 >= t && /denied/ && /scontext=[^ ]*:modemmanager_t/ {n++} END {print n+0}' <<<"$alog")
resumes=$(grep -c 'PM: suspend exit' <<<"$klog")
# "failed to resume device" alone is not fatal, the driver often recovers from it.
lost=$(grep -cE 'mhi-pci-generic .*reset failed' <<<"$klog")

# FoxFlss writes one log per run. FoxFlss.service also checks the RF data, which the
# log mentions; a log without that comes from ModemManager's unlock hook.
since=$(date -d "$(uptime -s)" +%s)
((loaded > since)) && since=$loaded
unlocks=0 last_log= ok=0
if [[ $method == oss ]]; then
  runs=$(journalctl -b -q --no-pager -o cat -t dw5934e-fcc-unlock 2>/dev/null)
  unlocks=$(grep -c . <<<"$runs")
  [[ $(tail -n 1 <<<"$runs") == *"accepted by the modem"* ]] && ok=1
else while IFS= read -r f; do
  grep -q 'Check_RF_SSKU' "$f" && continue
  unlocks=$((unlocks + 1)) last_log=$f
done < <(find "$FOXFLSS_LOG_DIR" -type f -name '*.log' -newermt "@$since" 2>/dev/null | sort)
  grep -q 'Unlock Fcc Success' "$last_log" 2>/dev/null && ok=1
fi

row "  SELinux denials" "$denials"
row "  Resumes" "$resumes"
row "  Unlock hook runs" "$unlocks"
row "  Modem PCIe failures" "$lost"
echo "  Last modem events:"
journalctl -b -q --no-pager -o short-iso _COMM=ModemManager + _TRANSPORT=kernel 2>/dev/null |
  sed -nE 's/^([^ ]+) [^ ]+ .*(PM: suspend (entry|exit)).*/\1 \2/p; s/^([^ ]+) [^ ]+ .*\] (state changed \([a-z]+ -> [a-z]+\)).*/\1 modem \2/p; s/^([^ ]+) [^ ]+ .*mhi-pci-generic [^ ]+ (failed to resume device|reset failed).*/\1 PCIe: \2/p' |
  tail -n 12 | sed 's/^/    /'

echo
if ((denials > 0)); then
  if [[ $(getenforce 2>/dev/null) == Permissive ]]; then
    echo "Result: FAIL - SELinux would block ModemManager in enforcing mode."
  else
    echo "Result: FAIL - SELinux is still blocking ModemManager."
  fi
elif ((lost > 0)) && [[ -z $state ]]; then
  echo "Result: MODEM LOST - it dropped off the PCIe bus. This is a separate problem,"
  echo "  not an SELinux denial. Reboot; see \"Known issues\" in the README."
elif [[ $method == none || $method == other ]]; then
  echo "Result: FAIL - no unlock script from this project is installed for $UNLOCK_ID."
elif ((unlocks == 0)); then
  echo "Result: INCONCLUSIVE - ModemManager's unlock hook has not run since boot or since"
  echo "  the policy was loaded, so it was not tested. See \"Check\" in the README."
elif ((!ok)); then
  echo "Result: FAIL - the last unlock did not succeed."
elif [[ $state == registered || $state == connected ]]; then
  echo "Result: PASS - the unlock hook worked with no denials, and the modem is $state."
else
  echo "Result: FAIL - unlocked, but the modem is ${state:-missing}."
fi
