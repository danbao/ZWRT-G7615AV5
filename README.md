# ZWRT-G7615AV5 — ZTE ZXHN G7615AV5 免拆一键备份与 ZWRT 刷机工具包

基于 [fxfall/ZWRT](https://github.com/fxfall/ZWRT)（ImmortalWrt `25.12-SNAPSHOT` + **Linux 7.3.8** + **ZFP V4.0 全栈硬件加速**），面向 **中国移动 ZTE ZXHN G7615AV5（FTTR 主网关，vid=104，256 MiB SPI-NAND）** 打造的**免拆机纯 Telnet 自动化全分区备份 + 两阶段安全刷机套件**，并提供 **高大全版（Full + iStore）** 与 **精简版（Lite）** 双版本预编译固件。

> ⚠️ **仅限 ZTE ZXHN G7615AV5（`vid=104`，`kernel @ 0x01700000`）使用！严禁跨机型刷写！**

---

## 一、双版本固件对比（见 [Releases](https://github.com/vhu231/ZWRT-G7615AV5/releases)）

| 版本 | 适用场景 | 体积 / 可用 `/overlay` | 核心特性与内置软件 |
| :--- | :--- | :--- | :--- |
| **高大全版 (`Full`)** *(推荐)* | 一步到位日常主力 | `~34 MiB`<br>剩余 **`158 MiB`** | 完整 ZWRT 硬件加速 + **iStore 应用商店 (`luci-app-store`)** + `Argon` 主题 + `luci-app-zte-iptv` + `luci-app-prism` + `luci-app-flowproxy` + `luci-app-fwupdate` + `Diskman` + `Samba4` + `CIFS` + `FileTransfer` + `TTYD` + `DDNS` + `UPnP` + `WOL` + `usteer` 漫游 + `luci-app-zte-audit` NPU 行为审计 + `luci-app-lumen` 轻量网关（DDNS/证书/反代） + 双 USB 存储（ext4/exFAT/NTFS3/FAT，`automount` 自动挂载 + `autosamba` 自动共享）+ **ZRAM 内存压缩** + `ss`/`htop`/`iperf3`/`curl`/`nano` + 已内置 `/etc/board.json` 并发修复（[fxfall/ZWRT#218](https://github.com/fxfall/ZWRT/pull/218)）与 `ZX279051` 软件 NBASE-T 2.5G 兜底（[fxfall/ZWRT#219](https://github.com/fxfall/ZWRT/pull/219)） |
| **精简版 (`Lite`)** | 极简稳定 / 自定义按需装包 | `~17 MiB`<br>剩余 **`173 MiB`** | 纯净 ZWRT 官方默认配置：NPU ZFP V4.0 硬件转发、原生 `mt76` Wi-Fi 6 + 0-CPU WOE、原生 Combo PON（XG-PON / GPON / 10G-EPON）、NPU Smart SQM v5、BTTL SEC 硬件加密、`luci-theme-design` |

*(两版均共用精简版 `initramfs.itb` 作为阶段 1 过渡内存镜像；均已实机通过 `zwrt-ppu-selftest --quick` **9/9 PASS**。)*

---

## 二、一键免拆部署教程（支持多台批量刷机）

### 第 1 步：下载本仓库（开箱即用，已内置全部固件与工具）
直接克隆或下载本仓库 ZIP 到本地目录（例如 `C:\ZWRT-G7615AV5`），确保本机已安装 **Python 3** 和 Windows 自带 **OpenSSH (`ssh`)** 即可——**仓库内已直接打包好以下全部预编译固件与工具，无需再去 Release 手动下载搬运**：
- `tools\zteOnu.exe`（支持 2024–2026 `webFac` V3 协议）
- `tools\mtd_flash_aarch64`（静态 ARM64 坏块安全烧录器）
- `firmware\lite\zwrt-zte-zx279133-zte_g7615av5-initramfs.itb`（阶段 1 过渡内存镜像）
- `firmware\full\zwrt-zte-zx279133-zte_g7615av5-squashfs-sysupgrade.bin`（高大全版正式固件）
- `firmware\lite\zwrt-zte-zx279133-zte_g7615av5-squashfs-sysupgrade.bin`（精简版正式固件）

### 第 2 步：电脑网卡前置设置（**必做前提**，批量刷多台只需设置一次）
以**管理员身份**打开 PowerShell，将直连光猫的网卡（示例为 `以太网 2`，请替换为你的实际网卡名）修改物理 MAC 为 `000729553557`，并**先设置静态 IP `192.168.1.100 / 255.255.255.0 / 网关 192.168.1.1`**：

```powershell
# 1. 修改直连网卡物理 MAC（中兴 webFac V3 校验要求）
Set-NetAdapterAdvancedProperty -Name "以太网 2" -RegistryKeyword "NetworkAddress" -RegistryValue "000729553557"
Restart-NetAdapter -Name "以太网 2"

# 2. 设置静态 IP（单网卡标准环境，带网关 192.168.1.1）
netsh interface ip set address "以太网 2" static 192.168.1.100 255.255.255.0 192.168.1.1

# 注意：如果你的电脑还有另一张网卡（如主网）下也存在 192.168.1.1，
# 请省略末尾网关参数，避免默认路由冲突：
# netsh interface ip set address "以太网 2" static 192.168.1.100 255.255.255.0
```

> **为什么要先设静态 IP？** 过渡内存版或旧版精简固件在首次启动时可能未开启 LAN DHCP（见上游 [fxfall/ZWRT#217](https://github.com/fxfall/ZWRT/issues/217) 与修复 [PR #218](https://github.com/fxfall/ZWRT/pull/218)，本仓库高大全版已内置该修复），先设静态 IP 可确保全程无缝衔接。

### 第 3 步：连接光猫并一键刷机
1. **拔掉光猫光纤**，接通电源，网线直连电脑与光猫 **LAN3 或 LAN4 千兆口**。
   > ⚠️ **网口提示**：进入固件恢复模式（`initramfs`）阶段插 2.5G 口（`lan1`）可能会出现链路闪断，**刷机全程请优先插光猫的 LAN3 或 LAN4 口**。
2. 等待光猫启动完成，双击运行 **`一键刷机_G7615AV5.bat`**，按提示选择 **`[1] 高大全版`** 或 **`[2] 精简版`**。
3. 脚本将全自动完成以下安全闭环（全程约 5~6 分钟，**期间切勿断电或拔网线**）：
   - **自动开 Telnet**：调用 V3 版 `zteOnu.exe`（移动版 `webFac` 走 **80 端口**，默认超密 `CMCCAdmin / aDm8H%MdA`）；
   - **强制全分区备份**：16 MiB 分块备份 `mtd1`~`mtd11`（255 MiB 全部分区 + `setmac` + 原厂 U-Boot `env`）至 `backups\G7615AV5_<SN>_<MAC>_<时间戳>\`，**逐块双向校验 SHA-256**；
   - **阶段 1（原厂 Telnet 内）**：自动识别当前运行槽位（`rootfs1` 或 `rootfs2`），选择对应的空闲内核分区（`mtd8` 或 `mtd7`），使用静态 `mtd_flash_aarch64` 进行写入前全块坏块扫描，若遇出厂坏块自动向后顺延寻找连续无坏块区间并写入 `initramfs.itb` + 逐比特回读校验，再精准更新 `/dev/mtd1 @ 0x280000` 单个 128 KiB 环境变量块（内置双目标回落 + `; zxboot` 失败自动回退），重启进入 ZWRT 内存版；
   - **阶段 2（ZWRT 内存版 SSH 内）**：校验机型 `zte,g7615av5` 与 `mtd7=ubi`，上传所选版本 `squashfs-sysupgrade.bin` 并校验 SHA-256，执行 `ubiformat /dev/mtd7 -y && sysupgrade -n`；
   - **阶段 3（正式版自动验收）**：等待重启上线，自动核验 `/etc/board.json`、LAN DHCP、`/overlay` 空间并运行 `zwrt-ppu-selftest --quick`。

### 第 4 步：刷机完成与网卡恢复
- 刷完后浏览器访问 **`http://192.168.1.1`**（用户名 `root`，默认无密码）。
- 全部机器刷完后，可恢复电脑网卡原 MAC 与 DHCP：
  ```powershell
  Remove-NetAdapterAdvancedProperty -Name "以太网 2" -RegistryKeyword "NetworkAddress"
  Restart-NetAdapter -Name "以太网 2"
  netsh interface ip set address "以太网 2" dhcp
  ```

---

## 三、实机兼容性与验收记录

### 已实机验证兼容批次（ZTE ZXHN G7615AV5，中国移动版，`vid=104`）

| 出厂批次 | 原厂软件版本（主 / 备） | 出厂运行槽位 | 开 Telnet 方式 | 刷机与验收状态 | 备注 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **2024.09** | `V3.0.6P3N3` / `V3.0.6P2N8` | `rootfs1` (`mtdblock12`) | `zteOnu` V3（80 端口，免改 MAC 可开） | ✅ **完全兼容**<br>高大全版 `9/9 PASS` | 实测 `mtd8` 含 `0xfc0000` 出厂坏块，脚本自动避让至 `0xfe0000` 并以双目标 `bootcmd` 一次刷通；首启 DHCP / iStore 正常 |
| **2025.03** | `V3.0.6P3N4` / `V3.0.6P3N4` | `rootfs2` (`mtdblock13`)<br>或 `rootfs1` (`mtdblock12`)，因机而异 | `zteOnu` V3（80 端口） | ✅ **完全兼容**<br>高大全版 `9/9 PASS`（2 台） | 运行于 `rootfs2` 的机器直接写入空闲 `mtd7`，运行于 `rootfs1` 的机器自动改写空闲 `mtd8`，均一次刷通；首启 DHCP / iStore 正常，2.5G 口（`lan1`）5/5 热插拔秒连 |

### 已实机验证的在线升级（ZWRT → 新版 ZWRT）

| 固件版本 | 升级方式 | 验证机器 | 验收状态 |
| :--- | :--- | :--- | :--- |
| [`v2026.12.15-aae414d`](https://github.com/vhu231/ZWRT-G7615AV5/releases/tag/v2026.12.15-aae414d) 高大全版 | 在 `v2026.12.14-acfe6cb` 上执行 `sysupgrade`，**保留配置**（含 `fxfall/ZWRT@e020f876e6` + [PR #238](https://github.com/fxfall/ZWRT/pull/238)） | 2 台 2025.03 批次（`192.168.200.1` / `201.1`）+ 安卓 `SO-54C` | ✅ 2/2 台 `zwrt-ppu-selftest --quick` **9/9 PASS**；2.4G+5G 双频并发 `iperf3` + 20 轮秒级重连风暴（45 次上线 / 42 次断开）`dmesg` 零告警、零 BAID/ZCAM 泄漏 |
| [`v2026.12.14-acfe6cb`](https://github.com/vhu231/ZWRT-G7615AV5/releases/tag/v2026.12.14-acfe6cb) 高大全版 | 在已刷 ZWRT（`r38613-272deb42d7`）上执行 `sysupgrade`，**保留配置** | 2 台 2025.03 批次（`rootfs1` / `rootfs2` 各 1 台） | ✅ 2/2 台 `zwrt-ppu-selftest --quick` **9/9 PASS**；原配置（含关闭的 LAN DHCP）保留，iStore / NPU 行为审计 / Lumen / automount / autosamba 正常 |

*(欢迎其他出厂批次或地区版本用户测试后提交 Issue / PR 补充兼容性记录。)*

### 实机验收输出示例（高大全版）

```text
# /etc/board.json 核心字段 & LAN DHCP（首次开机自动生效）
zte,g7615av5 | protocol=static | phy0 + phy1 完整保留
dhcp.lan.dhcpv4='server' | dnsmasq listening on 0.0.0.0:67

# 存储与内存
/dev/ubi0_1  165.2M  Used 96.0K  Available 160.4M  /overlay
Mem: 218 MiB available  |  ZRAM Swap: 190 MiB

# zwrt-ppu-selftest --quick
SUMMARY: PASS=9  FAIL=0  SKIP=0  TOTAL=9
```

---

## 四、常见问题与进阶用法

- **自定义超管密码**（若某批次不是 `CMCCAdmin / aDm8H%MdA`）：
  ```powershell
  python scripts\flash_g7615av5.py --edition full --bind-ip 192.168.1.100 --web-user <账号> --web-pass <密码>
  ```
- **仅备份全分区不刷机**：双击运行 `仅备份全分区_G7615AV5.bat`。
- **双击 `.bat` 满屏乱码 +「'xxx' 不是内部或外部命令」**：旧版 `.bat` 为 UTF-8 中文 + LF 换行，会被中文 Windows 的 `cmd`（GBK 代码页）解析错乱。请**重新下载最新仓库 ZIP / `git pull`**，新版 `.bat` 为纯 ASCII + CRLF，中文提示改由 Python 输出；也请勿用编辑器把 `.bat` 另存为其他编码或 LF 换行。
- **精简版首次启动若未开启 LAN DHCP（临时修复）**：
  ```bash
  rm -f /etc/board.json && /bin/board_detect /etc/board.json && /sbin/wifi config
  uci set dhcp.lan.dhcpv4='server' && uci commit dhcp && /etc/init.d/dnsmasq restart
  ```
- **自行在 WSL 从源码复现编译**（与 GitHub Actions 同一套流程，Debian / Ubuntu 发行版均可；clone 下来即可直接用）：在仓库根目录打开 PowerShell 执行
  ```powershell
  wsl -u root -- bash scripts/wsl_build_g7615av5.sh        # 精简版 + 阶段 1 过渡 initramfs → firmware\lite\
  wsl -u root -- bash scripts/wsl_build_g7615av5_full.sh   # 高大全版 (iStore)            → firmware\full\
  ```
  脚本会自动安装编译依赖、拉取上游 `fxfall/ZWRT@next` 到 WSL 内的 `~/zwrt-build`，并自动切换到 WSL 普通用户编译（以 root 启动只是为了 apt 安装依赖），编译完成后把固件和 `sha256sums` 写回仓库的 `firmware\` 目录，日志在仓库根目录 `build_*.log`。首次编译要下载大量源码并构建工具链，耗时较长，请预留充足磁盘空间（建议 50 GB 以上）。装有多个 WSL 发行版时加 `-d Debian` 指定。
  > 可选环境变量：`ZWRT_SRC`（改用你本地修改过的 ZWRT 源码树）、`BUILD_DIR`、`BUILD_USER`、`JOBS`、`SKIP_DEPS=1`，详见 `scripts/wsl_build_common.sh` 开头注释。例如：`wsl -u root -- env ZWRT_SRC=/mnt/c/src/ZWRT bash scripts/wsl_build_g7615av5_full.sh`
- **极端情况 TTL 救回原厂**（3.3V USB-TTL，`115200 8N1`，严禁接 VCC，中断进 U-Boot）：
  ```text
  setenv bootcmd 'zxboot'
  setenv mtdparts 'mtdparts=spi-nand0:256m@0x0(whole flash),3m@0x0(u-boot),2m@0x300000(others),2m@0x500000(parameter tags),2m@0x700000(wlan),8m@0x900000(usercfg),6m@0x1100000(middle),48m@0x1700000(kernel1),48m@0x4700000(kernel2),44m@0x7700000(osgi1),44m@0xa300000(osgi2),49m@0xcf00000(plugin_data),48m@0x1700000(rootfs1),48m@0x4700000(rootfs2),'
  saveenv
  reset
  ```

## 致谢与许可证

- [fxfall/ZWRT](https://github.com/fxfall/ZWRT) — ZX279133 / ZX279132 平台与 ZFP V4.0 硬件加速底座
- [Septrum101/zteOnu](https://github.com/Septrum101/zteOnu) — 中兴光猫 `webFac` V3 开 Telnet 工具
- [linkease/istore](https://github.com/linkease/istore) & [Heroicus/ZWRT-G100S-17N3](https://github.com/Heroicus/ZWRT-G100S-17N3) — iStoreOS 套件与 ZTE 光猫调优参考

### 许可证说明（License）

- **下游原创内容（MIT）**：本仓库原创的自动化备份/刷机脚本、烧录辅助工具源码、批处理入口与文档（`scripts/`、`tools/mtd_flash.c`、`*.bat`、`README.md`）采用 **[MIT License](LICENSE)** 开源。
- **上游固件与第三方组件（跟随各自上游协议）**：Release 中发布的预编译固件镜像及第三方工具严格遵循其各自上游开源许可证——OpenWrt / ImmortalWrt / [fxfall/ZWRT](https://github.com/fxfall/ZWRT) 内核与平台层遵循 **GPL-2.0-only**，[Septrum101/zteOnu](https://github.com/Septrum101/zteOnu) 及 iStoreOS 生态各软件包均遵循其对应上游开源许可证。
