# Dell DW5934e 5G modem on Linux

[简体中文](README.zh-CN.md)

Everything needed to use the Dell DW5934e (Foxconn, Snapdragon X72, PCI ID
`105b:e11d`) on Linux, starting from a clean install. Tested on Fedora.

> Unofficial community project. Not affiliated with or endorsed by Dell, Foxconn
> or the Fedora Project. Trademarks belong to their respective owners.

## Tested on
- Dell Pro Max 18 Plus (MB18250) with DW5934e `105b:e11d`

## Why it does not work out of the box

The modem ships with its radio locked (FCC lock), and software on the computer has to
unlock it. Fedora includes the kernel driver and ModemManager, but no unlock script for
this modem. Mobile broadband therefore stays unavailable, even though
`mmcli -L` may list the modem and GNOME may show it. The journal then repeats this line
every two seconds (the typo is ModemManager's):

```
Cannot power-up: sotware radio switch is OFF
```

`install.sh` adds the missing parts:

| Part | What it does | Source |
|---|---|---|
| FoxFlss and its RF data | Unlocks the modem and keeps its RF data up to date | Downloaded from Foxconn |
| `FoxFlss.service` | Unlocks the modem at boot | Downloaded from Foxconn |
| FCC unlock hook | Lets ModemManager unlock it later, for example after resume | Downloaded from Foxconn |
| SELinux policy | Allows that hook to work where SELinux is enabled, skipped elsewhere | This repository |

## Status

| Computer | Modem | Fedora | Result |
|---|---|---|---|
| Dell Pro Max 18 Plus (MB18250) | DW5934e `105b:e11d` | 45 | Works, with the limits below |

- Tested: unlock at boot, and unlock by ModemManager after a modem reset, with no
  SELinux denials (policy 1.2).
- Tested: running `install.sh` after removing everything it installs and a cold boot. The
  modem was locked before, and online 12 seconds after starting the script.
- Not tested: a brand new Fedora install, and the first RF data write. The test modem
  already had current RF data.
- Not seen yet: an unlock after a real resume. The modem stayed unlocked every time.

The DW5932e (`105b:e0f5`, `105b:e0f9`) uses the same unlock tool, so this may work
there too. It has not been tested.

## Install

Check that you have this modem:

```
lspci -nn -d 105b:e11d
```

> [!IMPORTANT]
> **Closed-source software that runs as root.** The script downloads FoxFlss 1.0.12 from
> [Foxconn's repository](https://github.com/foxconn-pc/fii_linux), checks its SHA-256
> and runs it as root. FoxFlss is closed source, and Foxconn has only verified it on
> Ubuntu 22.04 and 24.04.

> [!IMPORTANT]
> **It can write to the modem.** FoxFlss can write RF data to the modem, and uninstalling
> does not undo that. Do not turn the computer off while it runs; the first run can take
> up to a minute.

> [!CAUTION]
> **Only tested on Fedora.** Apart from the SELinux policy, nothing here is specific to
> Fedora, so it should also work on other distributions with systemd and a recent kernel
> and ModemManager. Nobody has tried that yet. The script installs system files and runs
> closed-source software as root, so on an unusual system it could break something. Make
> a backup, run `./install.sh --dry-run` first, and continue at your own risk.
> Immutable systems and NixOS do not work.

Then:

```
git clone https://github.com/linux-dell/wwan-dw5934e.git
cd wwan-dw5934e
./install.sh --dry-run    # optional: show what will happen
sudo ./install.sh
```

If FoxFlss is already set up, `sudo ./install.sh --policy-only` adds just the SELinux
policy.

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

**SIM card not found?** The modem has more than one SIM slot, and the active one may be
empty or the eSIM. `mmcli -m any` lists the slots. To switch:

```
sudo mmcli -m any --set-primary-sim-slot=1    # or 2
```

The modem may restart and take a minute to come back.

## Check

```
sudo ./check.sh
```

Right after a boot this can say `INCONCLUSIVE`: the boot service has unlocked the modem,
and ModemManager's hook has not been needed yet. To test the hook as well,
reset the modem. This drops the mobile connection for one to two minutes:

```
sudo mmcli -m any --reset
sleep 120
sudo ./check.sh
```

| Result | Meaning |
|---|---|
| `PASS` | The unlock hook ran with no denials, and the modem is online |
| `INCONCLUSIVE` | The unlock hook has not run yet, so nothing was tested |
| `MODEM LOST` | The modem dropped off the PCIe bus, see [Known issues](#known-issues) |
| `FAIL` | Denials, a failed unlock, or a modem that is not online |

0 denials alone does not prove that the hook works. After a boot or resume the modem
can take around 40 seconds to appear.

## Known issues

**The modem sometimes disappears until the next boot.** It fails to wake from PCIe
power saving and the kernel cannot reset it:

```
mhi mhi0: Resuming from non M3 state (SYS ERROR)
mhi-pci-generic 0000:82:00.0: failed to resume device: -22
mhi-pci-generic 0000:82:00.0: reset failed
```

Seen three times on the test machine between July and December 2026, twice before
policy version 1.1 was installed. The latest one had no SELinux denials. The cause is
unknown and this project does not fix it. A reboot brought the
modem back every time.

## Uninstall

```
sudo ./uninstall.sh
```

This removes the policy and only the files `install.sh` copied. Mobile broadband will
stop working again once the modem locks itself.

## How it works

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

### What the policy allows

`modemmanager_t` gains permission to:

- run `dmidecode`;
- read the `/proc/<pid>` directories and files of **all** processes, such as their
  command lines (needed by `pgrep`);
- create and read log files labelled `var_log_t`. FoxFlss only writes to
  `/var/log/FoxFlss`, but the label is shared with other logs.

The rest of ModemManager's confinement stays in place.

### Why not use Foxconn's `mm-options.sh`?

Upstream also ships a systemd drop-in that starts ModemManager through a script in
`/opt`. According to the Fedora policy rules, ModemManager would then run as
`unconfined_service_t`. That should hide the denials, but by dropping ModemManager's
SELinux confinement altogether. This project does not install it.

## Support

- Maintained for Dell laptops I own and have tested, listed above.
- Other Dell models and other distributions may work. Reports are welcome, fixes are not
  guaranteed.
- Other brands are not supported, and those issues will be closed. Feel free to fork.
- This is a spare-time project, with no promised response time.

## License

The files in this repository are under the [MIT License](LICENSE). FoxFlss and its
data files are **not** included here and have
[their own license](https://github.com/foxconn-pc/fii_linux/blob/main/LICENSE).
