# Dell DW5934e 5G modem on Linux

[简体中文](README.zh-CN.md)

Everything needed to use the Dell DW5934e (Foxconn, Snapdragon X72, PCI ID
`105b:e11d`) on Linux, starting from a clean install. Tested on Fedora.

> Unofficial community project. Not affiliated with or endorsed by Dell, Foxconn
> or the Fedora Project. Trademarks belong to their respective owners.

## Tested on

| Computer | Modem | Fedora | Result |
|---|---|---|---|
| Dell Pro Max 18 Plus (MB18250) | DW5934e `105b:e11d` | 45 | Works, see [Status](#status) for the limits |

## Why it does not work out of the box

The modem ships with its radio locked (FCC lock), and software on the computer has to
unlock it. Fedora includes the kernel driver and ModemManager, but no unlock script for
this modem. Mobile broadband therefore stays unavailable, even though
`mmcli -L` may list the modem and GNOME may show it. The journal then repeats this line
every two seconds (the typo is ModemManager's):

```
Cannot power-up: sotware radio switch is OFF
```

This project offers two ways to unlock it. Both work; you install one of them.

1. **Open-source script, the default.** The simplest way: one short script, nothing
   else. It is based on Wayne Hendricks' analysis of Foxconn's software (see
   [How it works](#how-it-works)), and this project wrote and tested it for the DW5934e.
2. **Dell's Ubuntu method, `--with-foxflss`.** What Dell's Ubuntu OEM image uses:
   Foxconn's FoxFlss tool and its boot service, ported to Fedora with an SELinux policy.

Either way, the modem is unlocked whenever it locks itself: at boot, after a modem
reset, and after resume if needed.

| | Open-source script (default) | Dell's Ubuntu method (`--with-foxflss`) |
|---|---|---|
| Unlocks the modem with | `dw5934e-fcc-unlock` from this repository, open source | FoxFlss, closed source, downloaded from Foxconn |
| Updates the RF data in the modem | No | Yes |
| Boot service | None | `FoxFlss.service` |
| SELinux policy | Not needed | Installed where SELinux is enabled |
| Modems it works with | Only the DW5934e (`105b:e11d`), tested | DW5934e (`105b:e11d`), tested; DW5932e (`105b:e0f5`, `105b:e0f9`), may work but untested |

## Status

What has been tested on the computer above.

Open-source script, tested on firmware `FDE2.F0.0.0.1.2.OP.002`, apps version `062`:

- Unlock by ModemManager after a modem reset: about one second after the modem
  reported the lock, with SELinux enforcing, no extra policy and no denials.
- Unlock at boot after a full power off, with FoxFlss and its service disabled.
- On Fedora 45 Live, with SELinux enforcing and no denials: online at the first attempt
  after a cold boot (2 of 2) and after a modem reset (10 of 10), in about 4 seconds.
  Before the script waited for the radio, the first attempt after a reset failed
  6 of 6 times.
- On an installed Fedora 45, after a full power off: online at the first attempt, about 3
  seconds after the unlock (1 of 1). Before, the first attempt failed at 4 of
  4 boots, and it took 9 to 13 seconds.

`--with-foxflss`, tested before the open-source script existed:

- Unlock at boot and after a modem reset, no SELinux denials (policy 1.2).
- `install.sh` after removing everything it installs and a cold boot: online 12 seconds
  after starting the script.

Not tested with either: a brand new Fedora install, and an unlock after a real resume
(the modem stayed unlocked every time). Not tested with FoxFlss: the first RF data write.

## Install

Check that you have this modem:

```
lspci -nn -d 105b:e11d
```

> [!IMPORTANT]
> **The unlock method is not from Dell or Foxconn.** It was found by studying Foxconn's
> software, see [How it works](#how-it-works). ModemManager runs the script as root.
> It is short and readable: [`dw5934e-fcc-unlock`](dw5934e-fcc-unlock).

> [!CAUTION]
> **Only tested on Fedora.** Nothing here is specific to Fedora, so it should also work
> on other distributions with systemd and a recent kernel and ModemManager. Nobody has
> tried that yet. The script installs a file that ModemManager runs as root, so on an
> unusual system it could break something. Make a backup, run
> `./install.sh --dry-run` first, and continue at your own risk. NixOS does not work.

It needs ModemManager and libmbim's Python bindings:

| Distribution | Packages |
|---|---|
| Fedora | `ModemManager python3-gobject libmbim` |
| Debian, Ubuntu | `modemmanager python3-gi gir1.2-mbim-1.0` |
| Arch | `modemmanager python-gobject libmbim` |

Then:

```
git clone https://github.com/linux-dell/wwan-dw5934e.git
cd wwan-dw5934e
./install.sh --dry-run    # optional: show what will happen
sudo ./install.sh
```

**Coming from an earlier version** that installed FoxFlss? Run `sudo ./uninstall.sh`
first. `install.sh` stops and tells you if needed.

### Dell's Ubuntu method instead

Use FoxFlss if the modem's RF data may be out of date, or for a DW5932e:

```
sudo ./install.sh --with-foxflss
```

> [!IMPORTANT]
> **Closed-source software that runs as root.** This downloads FoxFlss 1.0.12 from
> [Foxconn's repository](https://github.com/foxconn-pc/fii_linux), checks its SHA-256
> and runs it as root. Foxconn has only verified it on Ubuntu 22.04 and 24.04.
> It also installs an [SELinux policy](#selinux-policy-for-foxflss) where SELinux is
> enabled. Immutable systems do not work.

> [!IMPORTANT]
> **It can write to the modem.** FoxFlss can write RF data to the modem, and uninstalling
> does not undo that. Do not turn the computer off while it runs; the first run can take
> up to a minute.

If FoxFlss is already set up, `sudo ./install.sh --policy-only` adds just the SELinux
policy.

To update from an older version of this project, run `sudo ./install.sh --force`. It
replaces the old unlock script and keeps a `.bak` copy.

## Connect

1. Turn mobile broadband on and check that the modem is there:

   ```
   nmcli radio wwan on
   mmcli -m any
   ```

2. Wait about a minute. GNOME normally picks the APN for your SIM card by itself and
   connects. If it does not, choose or add the APN under **Settings → Mobile Network**,
   or use a terminal:

   ```
   nmcli connection add type gsm ifname '*' con-name mobile apn YOUR_APN
   nmcli connection up mobile
   ```

3. Still not connected? Turn mobile broadband off and on, so that ModemManager tries
   again:

   ```
   nmcli radio wwan off
   nmcli radio wwan on
   ```

**Slot 2 shown as active and empty?** On the test machine, GNOME Settings and `mmcli`
always show this, although the SIM card in slot 1 is in use and works. The modem reports
both slots as active, and ModemManager shows the last one. Slot 2 is the built-in eSIM.
Choosing slot 1 there, or with `mmcli --set-primary-sim-slot=1`, fails for the same
reason and is not needed. If the SIM card really is not found, turn the computer off and
check that the card is seated properly.

## Check

```
sudo ./check.sh
```

It says `INCONCLUSIVE` if the unlock script has not run since boot. With FoxFlss that is
normal right after a boot, because the boot service unlocks the modem. To test the
script, reset the modem. This drops the mobile connection for one to two minutes:

```
sudo mmcli -m any --reset
sleep 120
sudo ./check.sh
```

| Result | Meaning |
|---|---|
| `PASS` | The unlock script ran with no denials, and the modem is online |
| `INCONCLUSIVE` | The unlock script has not run yet, so nothing was tested |
| `MODEM LOST` | The modem dropped off the PCIe bus, see [Known issues](#known-issues) |
| `FAIL` | No unlock script, denials, a failed unlock, or a modem that is not online |

The open-source script logs to the journal: `journalctl -b -t dw5934e-fcc-unlock`.
After a boot or resume the modem can take around 40 seconds to appear.

## Known issues

**The modem sometimes disappears until the next boot.** It fails to wake from PCIe
power saving and the kernel cannot reset it:

```
mhi mhi0: Resuming from non M3 state (SYS ERROR)
mhi-pci-generic 0000:82:00.0: failed to resume device: -22
mhi-pci-generic 0000:82:00.0: reset failed
```

Seen five times on the test machine between July and December 2026, one of them on
Fedora Live while connected and idle. The cause is unknown and this project does not fix
it. A reboot brought the modem back the first four times; after a warm reboot, a full
power off may be needed.

**Shutting down waits 45 seconds for ModemManager.** This is a bug in ModemManager 1.24.2,
not in the unlock script. When the service stops, systemd also stops its helper
`mbim-proxy` straight away. ModemManager loses the connection to the modem, detects the
modem again and waits for it until systemd kills it. The journal then shows:

```
ModemManager[1481]: <wrn> shutdown failed: timeout waiting for sleep preparation to complete
systemd[1]: ModemManager.service: State 'stop-sigterm' timed out. Aborting.
```

It is fixed in ModemManager's development version
([!1484](https://gitlab.freedesktop.org/mobile-broadband/ModemManager/-/merge_requests/1484)).
Until a release includes that, add the same setting yourself:

```
sudo mkdir -p /etc/systemd/system/ModemManager.service.d
printf '[Service]\nKillMode=mixed\n' | sudo tee /etc/systemd/system/ModemManager.service.d/killmode.conf
sudo systemctl daemon-reload
```

On the test machine, stopping ModemManager while connected went from 45 seconds to less
than 0.1 seconds, also in a real shutdown. `install.sh` does not add this setting, and
`uninstall.sh` does not remove it. To undo it, delete `killmode.conf` and run
`sudo systemctl daemon-reload`.

## Uninstall

```
sudo ./uninstall.sh
```

This removes only the files `install.sh` copied, and the SELinux policy if it was
loaded. Mobile broadband will stop working again once the modem locks itself.

## How it works

ModemManager looks for an unlock script named after the modem's PCI ID, first in
`/etc/ModemManager/fcc-unlock.d`, on every distribution. `install.sh` puts
`dw5934e-fcc-unlock` there as `105b:e11d`.

The script reads the firmware version and IMEI from the modem, computes an MD5 hash of
them with a random salt and the value `FDE2`, and sends the result to Foxconn's FOXAP
service. It talks to the modem through `mbim-proxy` with the system's libmbim, the same
way ModemManager's own scripts use `qmicli`. It refuses to run on any other modem.

The method was worked out by Wayne Hendricks from Foxconn's software and proposed for
ModemManager in
[!1492](https://gitlab.freedesktop.org/mobile-broadband/ModemManager/-/merge_requests/1492).
`qmicli` can send this message from libqmi 1.40, which is not released yet. Once
ModemManager and libqmi ship it, their own script should replace this one.

After the unlock the script waits 3 seconds before it exits. The modem turns its radio on
by itself at that moment, and ModemManager asks for the same as soon as the script ends.
Asked too early, the modem answers "Busy" and the first attempt to connect fails.

### SELinux policy for FoxFlss

FoxFlss is started in two ways:

| When | Started by | SELinux domain | Without the policy |
|---|---|---|---|
| Boot | `FoxFlss.service` | `unconfined_service_t` | allowed |
| Later, when the modem needs unlocking | ModemManager's FCC unlock hook | `modemmanager_t` | blocked |

FoxFlss calls `pgrep` and `dmidecode`, which ModemManager may not do. With only
Foxconn's files installed, mobile broadband can therefore work after boot but fail after
suspend: the modem keeps switching between `enabling` and `disabled`, and the journal
fills up with denials like this one:

```
avc: denied { getattr } comm="pgrep" scontext=system_u:system_r:modemmanager_t:s0 tcontext=system_u:system_r:kernel_t:s0 tclass=dir
```

The policy lets `modemmanager_t`:

- run `dmidecode`;
- read the `/proc/<pid>` directories and files of **all** processes, such as their
  command lines (needed by `pgrep`);
- create and read log files labelled `var_log_t`. FoxFlss only writes to
  `/var/log/FoxFlss`, but the label is shared with other logs.

The rest of ModemManager's confinement stays in place. The open-source script needs
none of this.

Upstream also ships a systemd drop-in, `mm-options.sh`, that starts ModemManager through
a script in `/opt`. According to the Fedora policy rules, ModemManager would then run as
`unconfined_service_t`, which hides the denials by dropping its confinement altogether.
This project does not install it.

## Support

- Maintained for Dell laptops I own and have tested, listed above.
- Other Dell models and other distributions may work. Reports are welcome, fixes are not
  guaranteed.
- A Dell laptop with a different modem: if the code here can support it as well, I will
  consider adding it. If it needs a different solution, it may get its own repository
  in [linux-dell](https://github.com/linux-dell), but only if someone who owns that
  hardware is willing to maintain it. Please start in
  [Discussions](https://github.com/linux-dell/wwan-dw5934e/discussions).
- Other brands are not maintained here, but a laptop from another brand may have the same
  or a similar modem. Results, questions and fixes for those are welcome in
  [Discussions](https://github.com/linux-dell/wwan-dw5934e/discussions), which other
  owners can follow; issues are for the Dell laptops above.
- This is a spare-time project, with no promised response time.

## License

The files in this repository are under the [MIT License](LICENSE). FoxFlss and its
data files are **not** included here and have
[their own license](https://github.com/foxconn-pc/fii_linux/blob/main/LICENSE).
