# 在 Linux 上使用 Dell DW5934e 5G 模块

[English](README.md)

在 Linux 上使用 Dell DW5934e（Foxconn，骁龙 X72，PCI ID `105b:e11d`）所需的全部配置，从全新安装的系统开始。已在 Fedora 上测试。

> 非官方社区项目，与 Dell、Foxconn、Fedora 项目无关联，也未获其认可。相关商标归各自所有者所有。

## 已测试设备

| 电脑 | 模块 | Fedora | 结果 |
|---|---|---|---|
| Dell Pro Max 18 Plus（MB18250） | DW5934e `105b:e11d` | 45 | 可用，限制见下方“状态” |

## 为什么装好系统后不能用

模块出厂时射频是锁定的（FCC 锁），需要由电脑上的软件解锁。Fedora 自带内核驱动和 ModemManager，但没有这款模块的解锁脚本，所以移动网络一直不可用，尽管 `mmcli -L` 可能会列出模块，GNOME 里也可能看得到它。这时日志里每两秒会重复出现这一行（拼写错误是 ModemManager 自带的）：

```
Cannot power-up: sotware radio switch is OFF
```

本项目提供两种解锁办法，都能用，安装其中一种即可。

1. **开源脚本，默认。** 最简单的办法：只有一个很短的脚本，不需要别的。它基于 Wayne Hendricks 对 Foxconn 软件的分析（见下方“工作原理”），由本项目编写并在 DW5934e 上测试。
2. **Dell Ubuntu 方案，`--with-foxflss`。** Dell 的 Ubuntu OEM 镜像所用的办法：Foxconn 的 FoxFlss 工具和它的开机服务，并加上 SELinux 策略移植到 Fedora。

无论哪种，模块每次锁定后都会被解锁：开机时、重置模块后，以及必要时唤醒后。

| | 开源脚本（默认） | Dell Ubuntu 方案（`--with-foxflss`） |
|---|---|---|
| 解锁工具 | 本仓库的 `dw5934e-fcc-unlock`，开源 | FoxFlss，闭源，从 Foxconn 下载 |
| 更新模块里的射频数据 | 不会 | 会 |
| 开机服务 | 无 | `FoxFlss.service` |
| SELinux 策略 | 不需要 | 开启 SELinux 时安装 |
| 适用的模块 | 只有 DW5934e（`105b:e11d`），已测试 | DW5934e（`105b:e11d`），已测试；DW5932e（`105b:e0f5`、`105b:e0f9`），可能适用，未测试 |

## 状态

在上面这台电脑上测过的内容。

开源脚本，在固件 `FDE2.F0.0.0.1.2.OP.002`、apps 版本 `062` 上测试：

- 重置模块后由 ModemManager 解锁：模块报告锁定后约 1 秒解锁。SELinux 为强制模式，没有额外策略，也没有拦截。
- 完全关机后开机解锁，此时 FoxFlss 和它的服务都已停用。
- 在 Fedora 45 Live 上，SELinux 为强制模式且没有拦截：冷开机后（2 次中 2 次）和重置模块后（10 次中 10 次），第一次尝试就能联网，约需 4 秒。脚本加入等待之前，重置模块后的第一次尝试 6 次全部失败。
- 在已安装的 Fedora 45 上，完全关机后再开机：第一次尝试就能联网，解锁后约 3 秒（1 次中 1 次）。以前 4 次开机，第一次尝试全部失败，需要 9 到 13 秒。

`--with-foxflss`，在有开源脚本之前测试：

- 开机解锁、重置模块后解锁，都没有 SELinux 拦截（1.2 版策略）。
- 删除脚本安装的全部内容并冷启动后，运行 `install.sh`，开始运行 12 秒后联网。

两种方式都尚未测试：真正全新安装的 Fedora，以及真实唤醒后需要解锁的情况（目前每次唤醒，模块都保持着解锁状态）。FoxFlss 尚未测试：首次写入射频数据。

## 安装

先确认电脑里是这款模块：

```
lspci -nn -d 105b:e11d
```

> [!IMPORTANT]
> **解锁方法并非来自 Dell 或 Foxconn。** 它是通过研究 Foxconn 的软件得出的，见下方“工作原理”。ModemManager 会以 root 身份运行这个脚本。脚本很短，容易看懂：[`dw5934e-fcc-unlock`](dw5934e-fcc-unlock)。

> [!CAUTION]
> **只在 Fedora 上测试过。** 这里没有依赖 Fedora 的部分，理论上也能用在其他使用 systemd、内核和 ModemManager 较新的发行版上，但还没有人试过。脚本会安装一个由 ModemManager 以 root 身份运行的文件，在比较特殊的系统上可能造成损坏。请先备份，用 `./install.sh --dry-run` 查看将要做什么，并自行承担风险。NixOS 不适用。

需要 ModemManager 和 libmbim 的 Python 接口：

| 发行版 | 软件包 |
|---|---|
| Fedora | `ModemManager python3-gobject libmbim` |
| Debian、Ubuntu | `modemmanager python3-gi gir1.2-mbim-1.0` |
| Arch | `modemmanager python-gobject libmbim` |

然后：

```
git clone https://github.com/linux-dell/wwan-dw5934e.git
cd wwan-dw5934e
./install.sh --dry-run    # 可选：只显示将要做什么
sudo ./install.sh
```

**用旧版本装过 FoxFlss？** 先运行 `sudo ./uninstall.sh`。需要时 `install.sh` 会停下来提示你。

### 改用 Dell Ubuntu 方案

如果模块里的射频数据可能过旧，或者模块是 DW5932e，可以改用 FoxFlss：

```
sudo ./install.sh --with-foxflss
```

> [!IMPORTANT]
> **会以 root 身份运行闭源程序。** 会从 [Foxconn 的仓库](https://github.com/foxconn-pc/fii_linux)下载 FoxFlss 1.0.12，核对 SHA-256 后以 root 身份运行。Foxconn 只在 Ubuntu 22.04 和 24.04 上验证过。开启 SELinux 时还会安装一份策略，见下方“FoxFlss 的 SELinux 策略”。不可变系统不适用。

> [!IMPORTANT]
> **可能会写入模块。** FoxFlss 可能会向模块写入射频数据，卸载不会撤销。运行期间不要关机，第一次运行可能要一分钟左右。

已经装好 FoxFlss 的，用 `sudo ./install.sh --policy-only` 只安装 SELinux 策略。

从本项目的旧版本更新时，运行 `sudo ./install.sh --force`。它会替换旧的解锁脚本，并保留一份 `.bak` 备份。

## 联网

1. 打开移动网络，确认能看到模块：

   ```
   nmcli radio wwan on
   mmcli -m any
   ```

2. 等约一分钟。GNOME 通常会根据 SIM 卡自动选好 APN 并联网。如果没有，在 **设置 → 移动网络** 里选择或添加 APN，或者在终端里配置：

   ```
   nmcli connection add type gsm ifname '*' con-name mobile apn 你的APN
   nmcli connection up mobile
   ```

3. 还是连不上？把移动网络关掉再打开，让 ModemManager 重新尝试：

   ```
   nmcli radio wwan off
   nmcli radio wwan on
   ```

**显示正在使用卡槽 2，而且是空的？** 在测试机上，GNOME 设置和 `mmcli` 一直这样显示，但实际使用的是卡槽 1 里的 SIM 卡，能正常上网。模块报告两个卡槽都在使用，ModemManager 只显示最后一个。卡槽 2 是内置的 eSIM。在设置里或用 `mmcli --set-primary-sim-slot=1` 选择卡槽 1，会因为同样的原因失败，也没有必要。如果真的找不到 SIM 卡，请先关机，再检查卡有没有插好。

## 检查

```
sudo ./check.sh
```

如果开机后解锁脚本还没运行过，会显示 `INCONCLUSIVE`。使用 FoxFlss 时，刚开机出现这个结果是正常的，因为模块已由开机服务解锁。想测试解锁脚本，可以重置模块，移动网络会中断一到两分钟：

```
sudo mmcli -m any --reset
sleep 120
sudo ./check.sh
```

| 结论 | 含义 |
|---|---|
| `PASS` | 解锁脚本运行过且没有拦截，模块已联网或已注册 |
| `INCONCLUSIVE` | 解锁脚本还没有运行过，什么都没测到 |
| `MODEM LOST` | 模块从 PCIe 总线上掉线，见下方“已知问题” |
| `FAIL` | 没有解锁脚本、有拦截、解锁失败，或模块未联网 |

开源脚本会把结果写进系统日志：`journalctl -b -t dw5934e-fcc-unlock`。开机或唤醒后，模块可能要约 40 秒才出现。

## 已知问题

**模块有时会消失，直到下次开机。** 它没能从 PCIe 省电状态恢复，内核重置也失败，日志中会出现 `Resuming from non M3 state (SYS ERROR)` 和 `reset failed`。

测试机在 2026 年 7 月至 12 月间出现过五次，其中一次是在 Fedora Live 上，当时已联网、处于空闲状态。原因未知，本项目不能修复。前四次都在重启后恢复；普通重启不行时，可能需要完全关机再开机。

**关机时要等 ModemManager 45 秒。** 这是 ModemManager 1.24.2 的问题，与解锁脚本无关。服务停止时，systemd 会同时立即结束它的助手程序 `mbim-proxy`。ModemManager 因此失去与模块的连接，又重新识别一次模块，然后一直等待，直到被 systemd 强制结束。日志中会出现：

```
ModemManager[1481]: <wrn> shutdown failed: timeout waiting for sleep preparation to complete
systemd[1]: ModemManager.service: State 'stop-sigterm' timed out. Aborting.
```

ModemManager 的开发版已经修复（[!1484](https://gitlab.freedesktop.org/mobile-broadband/ModemManager/-/merge_requests/1484)）。在正式版包含这个修复之前，可以自己加上同样的设置：

```
sudo mkdir -p /etc/systemd/system/ModemManager.service.d
printf '[Service]\nKillMode=mixed\n' | sudo tee /etc/systemd/system/ModemManager.service.d/killmode.conf
sudo systemctl daemon-reload
```

在测试机上，联网状态下停止 ModemManager 的时间从 45 秒降到不足 0.1 秒，真实关机时也一样。`install.sh` 不会添加这个设置，`uninstall.sh` 也不会删除它。要撤销，删除 `killmode.conf`，再运行 `sudo systemctl daemon-reload`。

## 卸载

```
sudo ./uninstall.sh
```

只删除 `install.sh` 复制的文件，以及装过的 SELinux 策略。模块重新锁定后，移动网络会再次不可用。

## 工作原理

ModemManager 会按模块的 PCI ID 寻找解锁脚本，在所有发行版上都会先找 `/etc/ModemManager/fcc-unlock.d`。`install.sh` 把 `dw5934e-fcc-unlock` 以 `105b:e11d` 的名字放在那里。

脚本从模块读取固件版本和 IMEI，加上随机盐值和 `FDE2` 算出 MD5，再把结果发给 Foxconn 的 FOXAP 服务。它通过 `mbim-proxy`，用系统自带的 libmbim 与模块通信，这和 ModemManager 自带脚本使用 `qmicli` 的方式相同。遇到其他型号的模块，它会拒绝运行。

这个方法由 Wayne Hendricks 从 Foxconn 的软件中分析得出，并在 [!1492](https://gitlab.freedesktop.org/mobile-broadband/ModemManager/-/merge_requests/1492) 中提交给 ModemManager。`qmicli` 要到 libqmi 1.40 才能发送这条消息，而它还没有发布。等 ModemManager 和 libqmi 正式提供后，应改用它们自带的脚本。

解锁后，脚本会等 3 秒再退出。这时模块会自己打开射频，而脚本一结束，ModemManager 也会马上要求打开射频。如果要求得太早，模块会回复“Busy”，第一次连接就会失败。

### FoxFlss 的 SELinux 策略

开机时，FoxFlss 由 `FoxFlss.service` 启动，不受 SELinux 限制。之后需要解锁时，由 ModemManager 的解锁脚本启动，受 `modemmanager_t` 限制，调用 `pgrep` 和 `dmidecode` 时会被拦截。

所以只安装 Foxconn 的文件时，可能开机后能上网，睡眠唤醒后却不行：模块反复在 `enabling` 和 `disabled` 之间切换，日志里不断出现 `pgrep` 和 `dmidecode` 的拦截。

策略的代价：ModemManager 可以读取所有进程在 `/proc` 下的信息（例如命令行），并可以新建和读取带 `var_log_t` 标签的日志。其余限制不变。开源脚本不需要这些权限。详细说明见[英文版](README.md#selinux-policy-for-foxflss)。

## 支持范围

- 只维护我自己拥有并测试过的 Dell 笔记本。
- 其他 Dell 机型和其他发行版可能适用，欢迎反馈，但不保证修复。
- Dell 笔记本但模块型号不同：如果本仓库的代码可以顺带兼容，会考虑扩大支持范围；如果需要不一样的解决方案，也会考虑在 [linux-dell](https://github.com/linux-dell) 下单独开新仓库，但前提是有人拥有该硬件并愿意持续维护。请先到 [Discussions](https://github.com/linux-dell/wwan-dw5934e/discussions) 发帖。
- 其他品牌不在维护范围内，但它们可能用着相同或类似的模块。相关的测试结果、问题和修复，欢迎发到 [Discussions](https://github.com/linux-dell/wwan-dw5934e/discussions)，方便其他用户参考；issue 只用于上面的 Dell 笔记本。
- 业余项目，不承诺回复时间。

## 许可证

本仓库的文件采用 [MIT 许可证](LICENSE)。FoxFlss 及其数据文件**不**包含在本仓库中，适用[其自身的许可证](https://github.com/foxconn-pc/fii_linux/blob/main/LICENSE)。
