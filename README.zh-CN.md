# 在 Linux 上使用 Dell DW5934e 5G 模块

[English](README.md)

在 Linux 上使用 Dell DW5934e（Foxconn，骁龙 X72，PCI ID `105b:e11d`）所需的全部配置，从全新安装的系统开始。已在 Fedora 上测试。

> 非官方社区项目，与 Dell、Foxconn、Fedora 项目无关联，也未获其认可。相关商标归各自所有者所有。

## 为什么装好系统后不能用

模块出厂时射频是锁定的（FCC 锁），需要由电脑上的软件解锁。Fedora 自带内核驱动和 ModemManager，但没有这款模块的解锁脚本，所以移动网络一直不可用，尽管 `mmcli -L` 可能会列出模块，GNOME 里也可能看得到它。这时日志里每两秒会重复出现这一行（拼写错误是 ModemManager 自带的）：

```
Cannot power-up: sotware radio switch is OFF
```

`install.sh` 会补齐缺少的部分：

| 组成 | 作用 | 来源 |
|---|---|---|
| FoxFlss 和射频数据 | 解锁模块，并更新模块里的射频数据 | 从 Foxconn 下载 |
| `FoxFlss.service` | 开机时解锁 | 从 Foxconn 下载 |
| FCC 解锁脚本 | 之后需要时由 ModemManager 解锁，例如唤醒后 | 从 Foxconn 下载 |
| SELinux 策略 | 让上面的解锁脚本在开启 SELinux 时能正常运行；没开 SELinux 时自动跳过 | 本仓库 |

## 状态

| 电脑 | 模块 | Fedora | 结果 |
|---|---|---|---|
| Dell Pro Max 18 Plus（MB18250） | DW5934e `105b:e11d` | 45 | 可用，限制见下 |

- 已测试：开机解锁；重置模块后由 ModemManager 解锁，没有 SELinux 拦截（1.2 版策略）。
- 已测试：删除脚本安装的全部内容并冷启动后，运行 `install.sh`。运行前模块是锁定的，开始运行 12 秒后联网。
- 尚未测试：真正全新安装的 Fedora，以及首次写入射频数据（测试机的模块里已经是最新数据）。
- 尚未遇到：真实唤醒后需要解锁的情况。目前每次唤醒，模块都保持着解锁状态。

DW5932e（`105b:e0f5`、`105b:e0f9`）使用同一个解锁工具，可能也适用，但没有测试过。

## 安装

先确认电脑里是这款模块：

```
lspci -nn -d 105b:e11d
```

> [!IMPORTANT]
> **会以 root 身份运行闭源程序。** 脚本会从 [Foxconn 的仓库](https://github.com/foxconn-pc/fii_linux)下载 FoxFlss 1.0.12，核对 SHA-256 后以 root 身份运行。FoxFlss 是闭源程序，Foxconn 只在 Ubuntu 22.04 和 24.04 上验证过。

> [!IMPORTANT]
> **可能会写入模块。** FoxFlss 可能会向模块写入射频数据，卸载不会撤销。运行期间不要关机，第一次运行可能要一分钟左右。

> [!CAUTION]
> **只在 Fedora 上测试过。** 除了 SELinux 策略，其余部分并不依赖 Fedora，理论上也能用在其他使用 systemd、内核和 ModemManager 较新的发行版上，但还没有人试过。脚本会安装系统文件，并以 root 身份运行闭源程序，在比较特殊的系统上可能造成损坏。请先备份，用 `./install.sh --dry-run` 查看将要做什么，并自行承担风险。不可变系统和 NixOS 不适用。

然后：

```
git clone https://github.com/linux-dell/wwan-dw5934e.git
cd wwan-dw5934e
./install.sh --dry-run    # 可选：只显示将要做什么
sudo ./install.sh
```

已经装好 FoxFlss 的，用 `sudo ./install.sh --policy-only` 只安装 SELinux 策略。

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

**找不到 SIM 卡？** 模块有不止一个 SIM 卡槽，当前使用的可能是空卡槽或 eSIM。`mmcli -m any` 会列出卡槽，用下面的命令切换：

```
sudo mmcli -m any --set-primary-sim-slot=1    # 或 2
```

切换后模块可能会重启，要等一分钟左右。

## 检查

```
sudo ./check.sh
```

刚开机时可能显示 `INCONCLUSIVE`：模块已由开机服务解锁，还没有用到 ModemManager 的解锁脚本。想连同这个脚本一起测试，可以重置模块，移动网络会中断一到两分钟：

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
| `FAIL` | 有拦截、解锁失败，或模块未联网 |

只有“0 拦截”不能证明解锁脚本有效。开机或唤醒后，模块可能要约 40 秒才出现。

## 已知问题

**模块有时会消失，直到下次开机。** 它没能从 PCIe 省电状态恢复，内核重置也失败，日志中会出现 `Resuming from non M3 state (SYS ERROR)` 和 `reset failed`。

测试机在 2026 年 7 月至 12 月间出现过三次，其中两次早于安装 1.1 版策略，最近一次没有 SELinux 拦截。原因未知，本项目不能修复。三次都在重启后恢复。

## 卸载

```
sudo ./uninstall.sh
```

只删除策略和 `install.sh` 复制的文件。模块重新锁定后，移动网络会再次不可用。

## 工作原理

开机时，FoxFlss 由 `FoxFlss.service` 启动，不受 SELinux 限制。之后需要解锁时，由 ModemManager 的解锁脚本启动，受 `modemmanager_t` 限制，调用 `pgrep` 和 `dmidecode` 时会被拦截。

所以只安装 Foxconn 的文件时，可能开机后能上网，睡眠唤醒后却不行：模块反复在 `enabling` 和 `disabled` 之间切换，日志里不断出现 `pgrep` 和 `dmidecode` 的拦截。

策略的代价：ModemManager 可以读取所有进程在 `/proc` 下的信息（例如命令行），并可以新建和读取带 `var_log_t` 标签的日志。其余限制不变。详细说明见 [英文版](README.md#how-it-works)。

## 支持范围

- 只维护我自己拥有并测试过的 Dell 笔记本。
- 其他 Dell 机型和其他发行版可能适用，欢迎反馈，但不保证修复。
- 其他品牌不提供支持，相关 issue 会直接关闭，欢迎自行 fork。
- 业余项目，不承诺回复时间。
