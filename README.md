# ZWRT-G7615AV5 — ZTE ZXHN G7615AV5 跨平台免拆备份与 ZWRT 刷机工具包

基于 [fxfall/ZWRT](https://github.com/fxfall/ZWRT) 与 [vhu231/ZWRT-Mod](https://github.com/vhu231/ZWRT-Mod)（ImmortalWrt `25.12-SNAPSHOT` + **Linux 7.3.9** + **ZFP V4.0 全栈硬件加速**），面向 **中国移动 ZTE ZXHN G7615AV5（Combo PON / FTTR 主从网关，vid=104，256 MiB SPI-NAND）** 打造的**跨平台（Linux / macOS / Windows）免拆自动化全分区备份 + `ZTE-BootWeb` 网页版 U-Boot 恢复台安全刷机套件**。

> 📦 **固件与仓库说明**：上游源码与新固件发布见 **[vhu231/ZWRT-Mod](https://github.com/vhu231/ZWRT-Mod/releases)** 与 **[vhu231/ZWRT-G7615AV5](https://github.com/vhu231/ZWRT-G7615AV5)**；本仓库内置经过校验的 `Full`（高大全无 iStore）与 `Lite`（FTTR 从光猫）预编译固件及全套免拆工具。

> ⚠️ **仅限 ZTE ZXHN G7615AV5（`vid=104`，原厂 `kernel1/2` 各 48 MiB）使用！严禁跨机型刷写！**

---

## 文档导航

| 文档 | 内容说明 |
| :--- | :--- |
| [Linux / macOS 刷机指南](docs/flashing-linux-macos.md) | `zteOnu` V3 编译/交叉编译、Linux (`nmcli`/`ip`) 与 macOS 网卡配置、**树莓派/无头 Linux 跳板机实操**、全分区备份与一键刷机 |
| [Windows 刷机指南](docs/flashing-windows.md) | PowerShell 改 MAC 与静态 IP、`.bat` 一键入口、`ZTE-BootWeb刷机工具.exe` GUI 流程与常见问题 |
| [刷后配置、光猫迁移与排障](docs/post-flash-migration.md) | SSH 公钥、Wi-Fi 初始加密、原运营商光猫（GPON/PPPoE/IPv6-PD/硬件桥接）迁移、**关闭默认 DNS 劫持**与 PPPoE/BRAS 排障 |
| [ZTE-BootWeb 架构、救砖与还原](docs/bootweb-and-recovery.md) | 185 MiB 不死引导分区设计、3 种进入恢复台方式、双系统切回原厂、彻底卸载还原与 3.3V USB-TTL 救砖 |
| [FTTR 主从组网与源码编译](docs/fttr-and-building.md) | Full 主光猫 + Lite 从光猫零配置光纤/有线组网、光衰与实测数据、Linux / WSL 从源码复现编译 |

---

## 预编译固件规格

| 版本 | 适用场景 | 压缩参数 | 核心特性与内置软件 |
| :--- | :--- | :--- | :--- |
| **高大全版 (`Full`)** | 主光猫 / 一步到位日常主力（无 iStore） | SquashFS XZ (`1 MiB`) | ZFP V4.0 全栈硬件加速 + MT7916 Wi-Fi 6 & WOE + Combo PON + FTTR (`zte-fttrd`) + EasyMesh (`zte-meshd`) + `Design` / `Argon` / `WinBox` 多主题 + `zte-boot` + IPTV / Prism / FlowProxy / FWUpdate / Diskman / Samba4 / CIFS / VSFTPD / FileTransfer / TTYD / DDNS / UPnP / WOL / usteer / OpenVPN Server（`kmod-npu-tun`）/ NPU 审计 / Lumen / USB 自动挂载与共享 / ZRAM `lzo-rle` |
| **Honk 精简加固版** *(自编译 / CI 配方)* | 主光猫 / 精简低攻击面 + `honk` | SquashFS XZ (`1 MiB`) | 基于 Full 移除 Samba4 / vsftpd / CIFS / UPnP / OpenVPN / Prism / FlowProxy / Lumen / WinBox 等服务；开启内核内建 BTF，内置 `honk`（+ `doona` UI）、`Tailscale`、`Vantage` 主题与仪表盘（+ `Argon`），保留 IPTV / Diskman（关 Btrfs）/ `vlmcsd` / BBR / HTTPS LuCI / 运维 CLI；详见 [源码编译与部署说明](docs/fttr-and-building.md) |
| **Lite 版 (`Lite`)** | FTTR 从光猫（或极简 AP/节点） | SquashFS XZ (`1 MiB`) | 硬件加速、Wi-Fi 6、PON、`zte-fttrd`、`zte-meshd`、LuCI、`TTYD`、`usteer`、`iperf3`/`htop`/`curl`、ZRAM；首次开机默认作为 Mesh 子节点（agent），插光纤或网线自动入网（`backhaul_mode=wired`，默认严格 1:N 星型 `fttr_cascade=0`） |

> Full 首次开机默认打开 FTTR 口的 mini-OLT（主光猫），并默认作为 Mesh 主路由（controller）；Lite 默认作为 Mesh 子节点（agent）。Full / Lite 均已移除 `cpufreq` / `luci-app-cpufreq`（ZX279133 手动调频可能导致重启循环，见 [#8](https://github.com/vhu231/ZWRT-G7615AV5/issues/8)）。旧版 Lite（`v2026.12.19-0f16238734` 及更早）升级到新版必须**不保留配置**，详见 [FTTR 主从组网](docs/fttr-and-building.md)。

### 默认刷机架构（ZTE-BootWeb 不死引导）
- **原厂主系统只读保留**：`mtd0 ~ mtd7`（含 `u-boot`、校准参数与 48 MiB 原厂 `kernel1`）分毫不改，随时可单次切回或彻底还原。
- **独立恢复台 + 185 MiB 统一 UBI**：62 KiB `bootweb-g7615av5.uImage` 驻留空闲 `mtd6 (middle)`，`kernel2 + osgi1 + osgi2 + plugin_data` 合并为 185 MiB 动态 UBI（`/overlay` 约 140+ MiB）。
- **免防火墙出站直推**：通过 `zx_recv` / `tcp-send` 由电脑主动向光猫 TCP `18089/18090` 推拉并校验 CRC32 + SHA-256（同样支持传统两阶段 `initramfs` 217 MiB UBI 布局）。

---

## 快速开始

> **刷前接线前提**：拔掉光猫光纤，接通电源，网线直连光猫千兆 **LAN2 / LAN3 / LAN4** 口（BootWeb 与内存引导阶段请勿插 `LAN1` 2.5G 口）。

### 1. Linux / macOS 本机直连
```bash
# 1) 编译支持 V3/2026 协议的 zteOnu（需要 git 与 go；v0.1.3 正式版不含该协议）
./scripts/build_zteonu.sh

# 2) 配置直连网卡（先 --dry-run 预览，确认无误再加 --apply；会自动设 never-default 避免抢占主网路由）
./scripts/setup_net_unix.sh --iface eth0 --dry-run
./scripts/setup_net_unix.sh --iface eth0 --apply

# 3) 全分区备份 + 刷入 ZTE-BootWeb + 刷入 Full 固件并自动验收（或加 --edition lite）
./scripts/flash_unix.sh --bind-ip 192.168.1.100

# 4) 刷完后恢复网卡原 MAC 与 DHCP
./scripts/setup_net_unix.sh --iface eth0 --restore --apply
```
> 详细步骤（含 **无头 Linux / 树莓派跳板机交叉编译与远端刷机**）见 [docs/flashing-linux-macos.md](docs/flashing-linux-macos.md)。

### 2. Windows 一键运行
1. 管理员 PowerShell 修改直连网卡 MAC 为 `000729553557` 并设置静态 IP `192.168.1.100/24`；
2. 双击运行 `一键刷机_G7615AV5.bat`（仅备份运行 `仅备份全分区_G7615AV5.bat`，仅装恢复台运行 `刷入BootWeb恢复台_G7615AV5.bat`）。
> 详细命令与多网卡/乱码排查见 [docs/flashing-windows.md](docs/flashing-windows.md)。

### 3. 刷完之后
- 管理地址：`http://192.168.1.1/`（用户名 `root`，默认无密码）。
- 若要作为主光猫替换运营商光猫接入宽带，请继续阅读 [docs/post-flash-migration.md](docs/post-flash-migration.md)（包含 GPON 参数迁移、关闭默认 DNS 劫持及 PPPoE 排障）。

---

## 已实机验证批次

| 出厂批次 | 原厂版本（主 / 备） | 开 Telnet 方式 | 刷机与验收结果 |
| :--- | :--- | :--- | :--- |
| **2024.09** | `V3.0.6P3N3` / `V3.0.6P2N8` | `zteOnu` V3（80 端口） | `zwrt-ppu-selftest --quick` `9/9 PASS`，自动避让 `mtd8` 出厂坏块 |
| **2025.03** | `V3.0.6P3N4` / `V3.0.6P3N4` | `zteOnu` V3（80 端口 / 含 Linux ARM64 跳板机实测） | `zwrt-ppu-selftest --quick` `9/9 PASS`，2.5G 口热插拔与双频 Wi-Fi 正常 |

---

## 致谢与许可证

- [fxfall/ZWRT](https://github.com/fxfall/ZWRT) — ZX279133 / ZX279132 平台与 ZFP V4.0 硬件加速底座
- [vhu231/ZWRT-Mod](https://github.com/vhu231/ZWRT-Mod) & [vhu231/ZWRT-G7615AV5](https://github.com/vhu231/ZWRT-G7615AV5) — ZTE-BootWeb、FTTR 主从硬件转发与上游免拆工具链
- [Septrum101/zteOnu](https://github.com/Septrum101/zteOnu) — 中兴光猫 `webFac` V3 开 Telnet 工具
- [LianZiZhou/luci-theme-winbox](https://github.com/LianZiZhou/luci-theme-winbox) — WinBox 多窗口桌面主题
- [daeuniverse/honk](https://github.com/daeuniverse/honk) & [daeuniverse/openwrt-packages](https://github.com/daeuniverse/openwrt-packages) — eBPF 透明代理引擎（含内置 `doona` UI）与 OpenWrt 打包配方
- [anothaDev/luci-theme-vantage](https://github.com/anothaDev/luci-theme-vantage) — Vantage LuCI 主题、实时网络仪表盘与 Tailscale 磁贴

### 许可证说明（License）
- **本仓库原创脚本、辅助工具源码与文档（`scripts/`、`tools/mtd_flash.c`、`tools/zte_boot.c`、`*.bat`、`docs/`、`README.md`）** 采用 **[MIT License](LICENSE)** 开源。
- **固件镜像与第三方组件** 严格遵循各自上游开源许可证（OpenWrt / ImmortalWrt / ZWRT 内核与平台层遵循 **GPL-2.0-only**）。
