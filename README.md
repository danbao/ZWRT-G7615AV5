# ZWRT-G7615AV5 — ZTE ZXHN G7615AV5 跨平台免拆备份与 ZWRT 刷机工具包

基于 [fxfall/ZWRT](https://github.com/fxfall/ZWRT) 与 [vhu231/ZWRT-Mod](https://github.com/vhu231/ZWRT-Mod)（ImmortalWrt `25.12-SNAPSHOT` + **Linux 7.3.11** + **ZFP V4.0 全栈硬件加速**），面向 **中国移动 ZTE ZXHN G7615AV5（Combo PON / FTTR 主从网关，vid=104，256 MiB SPI-NAND）** 打造的**跨平台（Linux / macOS / Windows）免拆自动化全分区备份与刷机套件**（另附实验性的 `ZTE-BootWeb` 网页版 U-Boot 恢复台）。

> 📦 **固件与仓库说明**：上游源码与新固件发布见 **[vhu231/ZWRT-Mod](https://github.com/vhu231/ZWRT-Mod/releases)** 与 **[vhu231/ZWRT-G7615AV5](https://github.com/vhu231/ZWRT-G7615AV5)**；本仓库内置经过校验的 `Full`（高大全无 iStore）与 `Lite`（FTTR 从光猫）预编译固件（当前同步至 **`v2026.12.29-2d7fe85ee1`**，各版更新日志与实测见 [`changelog/`](changelog/README.md)；上游另提供 12/30 测试版 [`v2026.12.30-b7d4bcac3d`](https://github.com/vhu231/ZWRT-G7615AV5/releases/tag/v2026.12.30-b7d4bcac3d)）及全套免拆工具。

> ⚠️ **仅限 ZTE ZXHN G7615AV5（`vid=104`，原厂 `kernel1/2` 各 48 MiB）使用！严禁跨机型刷写！**

---

## 文档导航

| 文档 | 内容说明 |
| :--- | :--- |
| [Linux / macOS 刷机指南](docs/flashing-linux-macos.md) | `zteOnu` V3 编译/交叉编译、Linux (`nmcli`/`ip`) 与 macOS 网卡配置、**树莓派/无头 Linux 跳板机实操**、全分区备份与一键刷机 |
| [Windows 刷机指南](docs/flashing-windows.md) | PowerShell 改 MAC 与静态 IP、`.bat` 一键入口（默认模式 `[3]` 传统直刷）、实验性 `ZTE-BootWeb` 流程与常见问题 |
| [刷后配置、光猫迁移与排障](docs/post-flash-migration.md) | SSH 公钥、Wi-Fi 初始加密、原运营商光猫（GPON/PPPoE/IPv6-PD/硬件桥接）迁移、**关闭默认 DNS 劫持**与 PPPoE/BRAS 排障 |
| [分区布局、ZTE-BootWeb（实验性）与救砖还原](docs/bootweb-and-recovery.md) | 默认 217 MiB 传统布局与实验性 185 MiB BootWeb 布局对比、`middle` 分区只读说明、卸载还原与切回风险警告、3.3V USB-TTL 救砖 |
| [FTTR 主从组网与源码编译](docs/fttr-and-building.md) | Full 主光猫 + Lite 从光猫零配置光纤/有线组网（`zmesh`）、Honk 精简加固版说明与 Linux / WSL 从源码复现编译 |
| [历史版本更新日志](changelog/README.md) | 各预编译版本的改动明细、实机验收记录、升级步骤与已知风险（最新：[`v2026.12.29-2d7fe85ee1`](changelog/v2026.12.29-2d7fe85ee1.md)） |

---

## 预编译固件规格

| 版本 | 适用场景 | 压缩参数 | 核心特性与内置软件 |
| :--- | :--- | :--- | :--- |
| **高大全版 (`Full`)** | 主光猫 / 一步到位日常主力（无 iStore） | SquashFS XZ (`1 MiB`) | ZFP V4.0 全栈硬件加速 + MT7916 Wi-Fi 6 & WOE + Combo PON + FTTR (`zte-fttrd`) + `zmesh`（含原厂中兴从光猫 RoomPON 管理）+ `Design` / `Argon` / `WinBox` 多主题 + `zte-boot` + IPTV / SQM v6.1 / Prism v3.0 / FlowProxy / FWUpdate / Diskman / Samba4 / CIFS / VSFTPD / FileTransfer / TTYD / DDNS / UPnP / WOL / usteer / OpenVPN Server（`kmod-npu-tun`）/ NPU 审计 / Lumen / USB 自动挂载与共享 / ZRAM `lzo-rle` |
| **Honk 精简加固版** *(自编译 / CI 配方)* | 主光猫 / 精简低攻击面 + `honk` | SquashFS XZ (`1 MiB`) | 基于 Full 移除 Samba4 / vsftpd / CIFS / UPnP / OpenVPN / Prism / FlowProxy / Lumen / WinBox 等服务；开启内核内建 BTF，内置 `honk`（+ `doona` UI）、`Vantage` 主题与仪表盘（+ `Argon`），保留 IPTV / Diskman（关 Btrfs）/ `vlmcsd` / BBR / HTTPS LuCI / 运维 CLI；详见 [源码编译与部署说明](docs/fttr-and-building.md) |
| **Lite 版 (`Lite`)** | FTTR 从光猫（或极简 AP/节点） | SquashFS XZ (`1 MiB`) | 硬件加速、Wi-Fi 6、PON、`zte-fttrd`、`zmesh-agent`、`luci-app-zmesh`、LuCI、`TTYD`、`usteer`、`iperf3`/`htop`/`curl`、ZRAM；首次开机默认作为 Mesh 子节点（agent），光纤接入自动入网，网线接入需在主光猫界面点「允许加入」或打开配对窗口 |

> Full 首次开机默认打开 FTTR 口的 mini-OLT（主光猫），并默认作为 `zmesh` 控制器（`80-zwrt-zmesh-edition`）；Lite 默认作为 `zmesh` 子节点。Full / Lite / Honk 均已移除 `cpufreq` / `luci-app-cpufreq`（ZX279133 手动调频可能导致重启循环，见 [#8](https://github.com/vhu231/ZWRT-G7615AV5/issues/8)）。`v2026.12.29-2d7fe85ee1` 升级了新版 ZMesh（AC v3），**务必先升级全部 Lite 再升级主光猫（全部统一到同一版本，建议不保留配置）**，详见 [`changelog/v2026.12.29-2d7fe85ee1.md`](changelog/v2026.12.29-2d7fe85ee1.md)。

### 分区布局与刷机架构
- **默认推荐：传统两阶段直刷布局（模式 `[3]`，217 MiB UBI）**：先通过免防火墙出站直推完成全分区备份（`mtd1`~`mtd11`，CRC32 + SHA-256 校验，请妥善保存），再写入 `initramfs.itb` 引导并 `ubiformat` + `sysupgrade -n`，最终布局为 `kernel @ 0x01700000`（16 MiB）+ `ubi @ 0x02700000`（217 MiB）。原厂 `kernel1/2`、`osgi1/2`、`plugin_data` 会被覆盖；之后直接 LuCI / SSH 在线 `sysupgrade`，回原厂需通过 TTL 写回备份。
- **实验性：ZTE-BootWeb 网页恢复台布局（模式 `[1]` / `[2]`，185 MiB 统一 UBI）**：只读保留原厂 `mtd0 ~ mtd7`（含 `kernel1`），恢复台驻留 `mtd6 (middle)`（已同步上游 `2.0c` 及安全还原脚本 `scripts/restore_stock_bootweb.py`，见 [#15](https://github.com/vhu231/ZWRT-G7615AV5/issues/15)、[#33](https://github.com/vhu231/ZWRT-G7615AV5/issues/33)）。**不再默认推荐**：按键进恢复台目前不可用，且自 `v2026.12.23-5c435e79eb` 起与上游一致将 `middle` 分区设为只读，`zte-boot bootweb` 仅在 `v2026.12.23-5320e025e0` 及更早固件内有效；同时 BootWeb 布局尚未做完整台架验收。详见 [docs/bootweb-and-recovery.md](docs/bootweb-and-recovery.md)。

---

## 快速开始

> **刷前接线前提**：拔掉光猫光纤，接通电源，网线直连光猫千兆 **LAN2 / LAN3 / LAN4** 口（内存引导与 BootWeb 阶段请勿插 `LAN1` 2.5G 口）。

### 1. Linux / macOS 本机直连
```bash
# 1) 编译支持 V3/2026 协议的 zteOnu（需要 git 与 go；v0.1.3 正式版不含该协议）
./scripts/build_zteonu.sh

# 2) 配置直连网卡（先 --dry-run 预览，确认无误再加 --apply；会自动设 never-default 避免抢占主网路由）
./scripts/setup_net_unix.sh --iface eth0 --dry-run
./scripts/setup_net_unix.sh --iface eth0 --apply

# 3) 推荐：传统两阶段直刷（全分区备份 + initramfs + 217 MiB UBI + Full 固件并自动验收；或加 --edition lite）
#    注：不带 --menu 时脚本默认走实验性 BootWeb，因此推荐显式加 --legacy-initramfs
./scripts/flash_unix.sh --legacy-initramfs --bind-ip 192.168.1.100

# 4) 刷完后恢复网卡原 MAC 与 DHCP
./scripts/setup_net_unix.sh --iface eth0 --restore --apply
```
> 详细步骤（含 **无头 Linux / 树莓派跳板机交叉编译与远端刷机**）见 [docs/flashing-linux-macos.md](docs/flashing-linux-macos.md)。

### 2. Windows 一键运行
1. 管理员 PowerShell 修改直连网卡 MAC 为 `000729553557` 并设置静态 IP `192.168.1.100/24`；
2. 双击运行 `一键刷机_G7615AV5.bat`，菜单直接按回车即为默认模式 **`[3]`（传统两阶段直刷）**；仅备份运行 `仅备份全分区_G7615AV5.bat`；仅装实验性恢复台运行 `刷入BootWeb恢复台_G7615AV5.bat`。
> 详细命令与多网卡/乱码排查见 [docs/flashing-windows.md](docs/flashing-windows.md)。

### 3. 刷完之后
- 管理地址：`http://192.168.1.1/`（用户名 `root`，默认无密码）。
- 若要作为主光猫替换运营商光猫接入宽带，请继续阅读 [docs/post-flash-migration.md](docs/post-flash-migration.md)（包含 GPON 参数迁移、关闭默认 DNS 劫持及 PPPoE 排障）。
- 回原厂或核验本机备份前，可先在电脑上离线运行 [`scripts/check_stock_backup.py`](scripts/check_stock_backup.py)（支持 `--layout` 查看 128 KiB 块与 UBI 卷表统计）核对原始 `SHA256SUMS.txt` 清单与原厂分区格式，再按 [docs/bootweb-and-recovery.md](docs/bootweb-and-recovery.md) 操作；BootWeb 还原脚本 [`scripts/restore_stock_bootweb.py`](scripts/restore_stock_bootweb.py) 会在联网前强制校验原清单与 UBI 头。

---

## 已实机验证批次

| 出厂批次 | 原厂版本（主 / 备） | 开 Telnet 方式 | 刷机与验收结果 |
| :--- | :--- | :--- | :--- |
| **2024.09** | `V3.0.6P3N3` / `V3.0.6P2N8` | `zteOnu` V3（80 端口） | ✅ **完全兼容**：`zwrt-ppu-selftest --quick` `9/9 PASS`，自动避让 `mtd8` 出厂坏块 |
| **2025.03** | `V3.0.6P3N4` / `V3.0.6P3N4` | `zteOnu` V3（80 端口 / 含 Linux ARM64 跳板机实测） | ✅ **完全兼容**：`zwrt-ppu-selftest --quick` `9/9 PASS`，2.5G 口热插拔与双频 Wi-Fi 正常 |
| **2026 批次** | 未记录 | ❌ `zteOnu` 开不了 Telnet（原厂已封堵，见 [#5](https://github.com/vhu231/ZWRT-G7615AV5/issues/5)） | ⚠️ **未验证**：需先用其他工具或 TTL 串口开启 Telnet，再加 `--telnet-user` / `--telnet-pass` 运行刷机脚本；BootWeb 在这一批上未验证 |

---

## 常用排障脚本

- **USB 3 读盘中断临时切换 USB 2 模式**（[#17](https://github.com/vhu231/ZWRT-G7615AV5/issues/17)）：若 USB 3 接口出现 `HC died`，可将 [`scripts/g7615av5-usb-mode.sh`](scripts/g7615av5-usb-mode.sh) 传至路由器 `/tmp`（操作前须先卸载并拔除该口上的所有设备），执行 `sh /tmp/g7615av5-usb-mode.sh usb2` 临时关闭 SuperSpeed 通道（`restore` 或重启恢复）。
- **离线校验原厂备份**：在电脑上运行 `python3 scripts/check_stock_backup.py --backup-dir "<备份目录>" [--layout]`，无需连接设备即可核对 `SHA256SUMS.txt` 清单、原厂格式与 UBI 卷表记录。

---

## 致谢与许可证

- [fxfall/ZWRT](https://github.com/fxfall/ZWRT) — ZX279133 / ZX279132 平台与 ZFP V4.0 硬件加速底座
- [vhu231/ZWRT-Mod](https://github.com/vhu231/ZWRT-Mod) & [vhu231/ZWRT-G7615AV5](https://github.com/vhu231/ZWRT-G7615AV5) — ZTE-BootWeb、FTTR 主从硬件转发与上游免拆工具链
- [Septrum101/zteOnu](https://github.com/Septrum101/zteOnu) — 中兴光猫 `webFac` V3 开 Telnet 工具
- [LianZiZhou/luci-theme-winbox](https://github.com/LianZiZhou/luci-theme-winbox) — WinBox 多窗口桌面主题
- [daeuniverse/honk](https://github.com/daeuniverse/honk) & [daeuniverse/openwrt-packages](https://github.com/daeuniverse/openwrt-packages) — eBPF 透明代理引擎（含内置 `doona` UI）与 OpenWrt 打包配方
- [anothaDev/luci-theme-vantage](https://github.com/anothaDev/luci-theme-vantage) — Vantage LuCI 主题与实时网络仪表盘

### 许可证说明（License）
- **本仓库原创脚本、辅助工具源码与文档（`scripts/`、`tools/mtd_flash.c`、`tools/zte_boot.c`、`*.bat`、`docs/`、`README.md`）** 采用 **[MIT License](LICENSE)** 开源。
- **固件镜像与第三方组件** 严格遵循各自上游开源许可证（OpenWrt / ImmortalWrt / ZWRT 内核与平台层遵循 **GPL-2.0-only**）。
