# ZWRT-G7615AV5 — ZTE ZXHN G7615AV5 免拆一键备份、ZTE-BootWeb 恢复台与 ZWRT 刷机工具包

基于 [fxfall/ZWRT](https://github.com/fxfall/ZWRT)（ImmortalWrt `25.12-SNAPSHOT` + **Linux 7.3** + **ZFP V4.0 全栈硬件加速**），面向 **中国移动 ZTE ZXHN G7615AV5（FTTR 主网关，vid=104，256 MiB SPI-NAND）** 打造的**免拆机纯 Telnet 自动化全分区备份与刷机套件**（另附实验性的 `ZTE-BootWeb` 网页版 U-Boot 恢复台），统一内置 **高大全版（Full，无 iStore）** 预编译固件与全套免拆工具。

> 📦 **固件更新位置**：新固件在 **[ZWRT-Mod 的 Releases](https://github.com/vhu231/ZWRT-Mod/releases)** 发布，并同步到本仓库的 [Releases](https://github.com/vhu231/ZWRT-G7615AV5/releases) 和 [`firmware/`](firmware) 目录，两边是同一份文件。`firmware/` 里现在是 [`v2026.12.24-77b61fe908`](https://github.com/vhu231/ZWRT-G7615AV5/releases/tag/v2026.12.24-77b61fe908)，更新内容、升级步骤和实测结果都写在[更新日志](changelog/v2026.12.24-77b61fe908.md)里，所有版本的日志在 [`changelog/`](changelog)。
>
> **已经在用 ZWRT 的机器升级**：先升级全部 Lite 从光猫，最后升级主光猫。**建议不保留配置**，从 `v2026.12.21-86eb748cca` 或更早的版本升级时尤其如此（Mesh 从 `zte-meshd` 换成了 `zmesh`）。升级前先备份配置，并记下 PON 的 SN / LOID / 密码、宽带账号和 Wi-Fi 设置；PON 发光总开关默认是**开**，所以升级后先拔着光纤，填好 SN 和 PON 模式再插上。

> ⚠️ **仅限 ZTE ZXHN G7615AV5（`vid=104`，原厂 `kernel1/2` 各 48 MiB）使用！严禁跨机型刷写！**

---

## 一、预编译固件与分区布局（见 [Releases](https://github.com/vhu231/ZWRT-G7615AV5/releases)）

### 1. 固件规格

| 版本 | 适用场景 | 压缩参数 | 核心特性与内置软件 |
| :--- | :--- | :--- | :--- |
| **高大全版 (`Full`)** | 一步到位日常主力（纯净无 iStore） | SquashFS XZ<br>**`1 MiB` 块大小** | 完整 ZWRT ZFP V4.0 硬件加速 + 原生 MT7916 Wi-Fi 6 & WOE + Combo PON + 1G2.5G FTTR (`zte-fttrd`) + Mesh 组网 (`zmesh`) + `Design` / `Argon` / `WinBox`（内置不设为默认，含 ZWRT & LEDE 原生桌面适配插件）多主题 + 内置 **`zte-boot`（BootWeb 引导切换工具）** + `luci-app-zte-iptv` + `luci-app-prism`（NPU 直通双核分流）+ `luci-app-flowproxy` + `luci-app-fwupdate` + `Diskman` + `Samba4` + `CIFS` + `VSFTPD` + `FileTransfer` + `TTYD` + `DDNS` + `UPnP` + `WOL` + `usteer` 漫游 + `一键释放内存 (ramfree)` + `Vlmcsd KMS` + `OpenVPN Server`（首启零阻塞 + `kmod-npu-tun` 硬件加速）+ `luci-app-zte-audit` NPU 行为审计 + `luci-app-lumen` 轻量网关 + 双 USB 存储（ext4/exFAT/NTFS3/FAT，`automount` + `autosamba`）+ **ZRAM `lzo-rle` 内存压缩** + **`br-lan` 组播 SSDP/WSD/mDNS `raw_prerouting NOTRACK` 免连接跟踪优化** + `bash`/`unzip`/`coreutils-timeout`/`ss`/`htop`/`iperf3`/`curl`/`nano` |
| **Lite 版 (`Lite`)** | FTTR 从光猫 | 同上 | ZWRT 默认软件集（硬件加速、Wi-Fi 6、PON、`zte-fttrd`、`zmesh`、LuCI）+ `TTYD` + `usteer` + `iperf3` / `htop` / `curl` + ZRAM；不含存储、共享、VPN 等应用 |

两个版本的区别在首次开机的默认设置：**Full 默认打开 FTTR 口的 mini-OLT（主光猫），并默认作为 Mesh 主路由（controller）**，**Lite 默认作为 Mesh 子节点（agent），插光纤自动入网；用网线接入时要先在主光猫上打开配对窗口**。用法见[第四节](#四fttr-主从组网)。

### 2. 默认推荐：传统直刷布局（模式 `[3]`）

刷机脚本菜单直接按回车即为模式 `[3]`：
- 先做全分区备份（`mtd1`~`mtd11`，CRC32 + SHA-256 校验），备份目录请妥善保存，这是日后回原厂的唯一依据；
- 把 `initramfs.itb` 写进原厂当前**没在用**的那个 kernel 槽，改写 U-Boot 启动参数后进入 ZWRT 内存系统，再 `ubiformat` + `sysupgrade -n` 刷入正式固件；
- 最终布局：`kernel @ 0x01700000`（16 MiB）+ `ubi @ 0x02700000`（217 MiB）。`u-boot`、校准参数（`parameter tags` / `wlan`）、`usercfg`、`middle` 不动；**原厂 `kernel1/2`、`osgi1/2`、`plugin_data` 会被覆盖**，原厂系统不再保留；
- 之后在 LuCI / SSH 在线 `sysupgrade` 即可升级，台架上的 G7615AV5 一直用这个布局；
- 想回原厂：要用 TTL 串口进 U-Boot，从备份写回被覆盖的分区并恢复原厂启动参数（[第六节](#六常见问题与进阶用法)只列了恢复启动参数的命令）。

### 3. 实验性：ZTE-BootWeb 网页恢复台布局（模式 `[1]` / `[2]`）

> ⚠️ **BootWeb 目前按实验性功能提供，不再默认推荐**：
> - 已发布的 BootWeb 按键入口是空函数，按键进不了恢复台（见[第三节](#三zte-bootweb-日常救砖双系统切回原厂与卸载还原实验性)）；
> - 我们的台架没有在 BootWeb 布局下做过完整验收，"已装过 BootWeb 再走模式 `[3]`"、传统布局改成 BootWeb 也都没有验证过；
> - 修好按键入口的 BootWeb 经过上机验证后，会再评估是否恢复推荐。

BootWeb 布局的设计如下：
- **原厂引导与主系统保留**：`mtd0 ~ mtd7`（含 `bootrom`、`u-boot`、校准参数 `parameter tags` / `wlan`、`usercfg` 以及 **48 MiB 原厂主系统 `kernel1 @ 0x01700000`**）不改写；
- **空闲分区驻留恢复台**：`bootweb-g7615av5.uImage`（62 KiB）与 `ZXBW` 状态块仅写入原厂闲置全空分区 `mtd6 (middle @ 0x01100000, 6 MiB)`；
- **185 MiB 统一动态 UBI（`0x04700000..0x10000000`）**：将 `kernel2 + osgi1 + osgi2 + plugin_data` 合并为统一 UBI（内含 `ubi0:kernel` + `ubi0:rootfs` + `ubi0:rootfs_data`，剩余 `/overlay` 约 **140+ MiB**），直接兼容本仓库 `*-squashfs-sysupgrade.bin` 的 BootWeb 网页刷入与后续 LuCI / SSH 在线 `sysupgrade`；
- **在线升级的版本要求**：BootWeb 布局（统一 UBI）下用 LuCI / SSH `sysupgrade` 在线升级，需要本仓库 `v2026.12.17-ba90ad2c4f` 及以后的固件。更早的固件不认这种布局，会报 `unsupported ZTE board layout`。上游从 [#403](https://github.com/fxfall/ZWRT/pull/403) 起也认这种布局，但自行编译时没有运行本仓库 `scripts/apply_bootweb_support.sh` 的固件不带 `zte-boot`。本仓库的台架都是传统布局，BootWeb 布局的在线升级没有实机测过。遇到上面这个报错时，请回到 BootWeb 网页刷入，**不要用 `sysupgrade -F` 强刷**；
- **免受 Windows 防火墙拦截**：备份与推送全程采用 `zx_recv` / `tcp-send` **电脑主动向光猫出站直推/直拉（TCP 18089/18090 + CRC32 & SHA-256 双重校验）**，无需放行任何本机入站端口。

---

## 二、一键免拆部署教程（支持多台批量刷机）

### 第 1 步：下载本仓库（开箱即用，已内置全部固件与工具）
直接克隆或下载本仓库 ZIP 到本地目录（例如 `C:\ZWRT-G7615AV5`），确保本机已安装 **Python 3** 和 Windows 自带 **OpenSSH (`ssh`)** 即可——**仓库内已直接打包好全部预编译固件与工具**：
- `tools\zteOnu.exe`（支持 2024–2026 `webFac` V3 协议自动开启原厂临时 Telnet，已开 `root / Zte521` 的机器自动直连）
- `tools\zx_recv.b64`（免防火墙出站传输组件）
- `tools\bootweb-g7615av5.uImage` / `tools\zx_bootweb_ctl`（实验性 ZTE-BootWeb 网页恢复台）
- `tools\ZTE-BootWeb刷机工具.exe`（独立 Windows 图形界面版 BootWeb 刷入工具，实验性）
- `firmware\zwrt-zte-zx279133-zte_g7615av5-squashfs-sysupgrade.bin`（高大全版正式固件，无 iStore）
- `firmware\zwrt-zte-zx279133-zte_g7615av5-initramfs.itb` + `tools\mtd_flash_aarch64`（默认模式 `[3]` 传统两阶段直刷使用）

### 第 2 步：电脑网卡前置设置（**必做前提**，批量刷多台只需设置一次）
以**管理员身份**打开 PowerShell，将直连光猫的网卡（示例为 `以太网 2`，请替换为你的实际网卡名）修改物理 MAC 为 `000729553557`，并**设置静态 IP `192.168.1.100 / 255.255.255.0`**：

```powershell
# 1. 修改直连网卡物理 MAC（中兴 webFac V3 开 Telnet 校验要求）
Set-NetAdapterAdvancedProperty -Name "以太网 2" -RegistryKeyword "NetworkAddress" -RegistryValue "000729553557"
Restart-NetAdapter -Name "以太网 2"

# 2. 设置静态 IP（单网卡标准环境，带网关 192.168.1.1）
netsh interface ip set address "以太网 2" static 192.168.1.100 255.255.255.0 192.168.1.1

# 注意：如果你的电脑还有另一张网卡（如主网）下也存在 192.168.1.1，
# 请省略末尾网关参数，避免默认路由冲突：
# netsh interface ip set address "以太网 2" static 192.168.1.100 255.255.255.0
```

> **为什么要先设静态 IP？** 刷机过程中光猫会在原厂系统、ZWRT 内存系统（或 BootWeb 恢复台）和 ZWRT 正式系统之间切换，中间阶段不提供 DHCP；提前设好 `192.168.1.100/24` 可保证全程直连。

### 第 3 步：连接光猫并一键刷机
1. **拔掉光猫光纤**，接通电源，网线直连电脑与光猫 **千兆 LAN2 / LAN3 / LAN4 口**。
   > ⚠️ **网口提示**：内存引导与 BootWeb 恢复台阶段**请勿插 2.5G 口（`lan1`）**，刷机全程请插光猫的 **LAN2 / LAN3 / LAN4 千兆口**。
2. 等待光猫启动完成，任选以下方式运行：

#### 方式 A（推荐，默认）：模式 `[3]` 传统两阶段直刷
直接双击运行 **`一键刷机_G7615AV5.bat`**，菜单里直接按回车（默认 **`[3]`**），或运行 `python scripts\flash_g7615av5.py --legacy-initramfs --bind-ip 192.168.1.100`。脚本自动完成（**期间切勿断电或拔网线**）：
1. **自动开 Telnet**：调用 V3 版 `zteOnu.exe`（默认超密 `CMCCAdmin / aDm8H%MdA`；已开 `root / Zte521` 的机器自动直连）；
2. **全分区备份**：导出至 `backups\G7615AV5_<SN>_<MAC>_<时间戳>\`，校验通过才继续；
3. **写入内存系统**：`initramfs.itb` 写进原厂空闲 kernel 槽（遇坏块自动跳过、回读校验），改写 U-Boot 启动参数后重启进入 ZWRT 内存系统；
4. **刷入正式固件**：通过 SSH `ubiformat` 出 217 MiB UBI，再 `sysupgrade -n` 刷入 `firmware\` 里的固件并重启；
5. **自动验收**：等待 ZWRT SSH 上线，核验机型并运行 `zwrt-ppu-selftest --quick`。

#### 方式 B（实验性）：模式 `[1]`「备份 + BootWeb + 高大全固件 + 自动验收」
运行 **`一键刷机_G7615AV5.bat`**，菜单输入 **`1`**，脚本将自动完成：
1. **自动开 Telnet**：调用 V3 版 `zteOnu.exe`（80 端口，默认超密 `CMCCAdmin / aDm8H%MdA`；若该机已开 `root / Zte521` 或已处于 BootWeb 恢复台则自动识别接管）；
2. **阶段 0（免防火墙出站全分区备份）**：分块导出 `mtd1`~`mtd11`（全部 256 MiB 分区 + `setmac` + 原厂 U-Boot `env`）至 `backups\G7615AV5_<SN>_<MAC>_<时间戳>\`，**CRC32 + SHA-256 双向校验**；
3. **阶段 1（安装 ZTE-BootWeb 到 `mtd6`）**：校验原厂 `kernel1` 头部与 CRC32 完好，将 `bootweb-g7615av5.uImage` 安装至空闲 `mtd6 (middle @ 0x01100000)` 并重启进入 `http://192.168.1.1/` 恢复台（约 20~25 秒）；
4. **阶段 2（BootWeb HTTP 自动刷入高大全固件）**：直连 BootWeb API（自动绕过 Windows 系统代理），自动执行首次「重建 185 MiB UBI」→ 上传并校验刷入 `firmware\zwrt-zte-zx279133-zte_g7615av5-squashfs-sysupgrade.bin` → 自动重启；
5. **阶段 3（正式版自动验收）**：等待 ZWRT SSH 上线，自动核验机型、`zte-boot status`、`/overlay` 空间并运行 `zwrt-ppu-selftest --quick`。

#### 方式 C（实验性）：模式 `[2]` 先刷入 BootWeb 网页恢复台，再在浏览器手动选包刷机
- 双击运行 **`刷入BootWeb恢复台_G7615AV5.bat`**（自动开 Telnet + 备份 + 刷入 BootWeb），或开启 Telnet 后运行 **`tools\ZTE-BootWeb刷机工具.exe`** 点击「一键刷入 BootWeb 引导」；
- 约 20~25 秒后浏览器自动打开 **`http://192.168.1.1/`**（ZTE BootWeb 恢复台）：
  1. **【首次刷机必做】** 点击 **「重建 UBI」** 并确认（约 5~10 秒完成，后续升级无需重复重建）；
  2. 选择 `firmware\zwrt-zte-zx279133-zte_g7615av5-squashfs-sysupgrade.bin`，点击 **「上传并刷入固件」**；
  3. 进度条完成后点击 **「立即重启设备」**，等待约 55~65 秒即可进入 ZWRT 系统（`http://192.168.1.1/`）。

### 第 4 步：刷机完成与网卡恢复
- 刷完后浏览器访问 **`http://192.168.1.1`**（用户名 `root`，默认无密码；可在「系统 → 语言和界面」自由切换 `Design` / `Argon` / `WinBox` 主题）。
- 全部机器刷完后，可恢复电脑网卡原 MAC 与 DHCP：
  ```powershell
  Remove-NetAdapterAdvancedProperty -Name "以太网 2" -RegistryKeyword "NetworkAddress"
  Restart-NetAdapter -Name "以太网 2"
  netsh interface ip set address "以太网 2" dhcp
  ```

---

## 三、ZTE-BootWeb 日常救砖、双系统切回原厂与卸载还原（实验性）

本节只适用于用模式 `[1]` / `[2]` 装了 BootWeb 的机器；默认模式 `[3]` 刷的机器没有 BootWeb。

### 1. 日常随时进入 BootWeb 恢复台（`http://192.168.1.1/`，约 20~25 秒就绪）
电脑网口设静态 IP `192.168.1.100/24` 并插光猫千兆 LAN2/LAN3/LAN4 口，然后在 ZWRT 的 SSH / TTYD 命令行执行：
```bash
zte-boot bootweb && reboot
```

> ⚠️ **这条命令只在 `v2026.12.23-5320e025e0` 及更早的固件里有效**：之后的固件和上游一致，把 `middle` 分区设为只读，防止误擦。`zte-boot status` 照常可用，但 `zte-boot owrt` / `bootweb` / `oem` 和 `zte-boot update-bootweb` 会因为打不开分区而失败，不能再从 ZWRT 里切换到恢复台或更新 BootWeb。

> ⚠️ **按键进恢复台目前不可用**：本仓库已发布的 `tools/bootweb-g7615av5.uImage` 里，按键检测入口是一个直接返回"未按下"的空函数，所以按住 `WiFi`、`LED` 或 `Reset` 键插电都**进不了** BootWeb（旧版 README 写的按键方法不成立）。修好按键入口的版本还没有上机验证，验证后会随新版发布并更新这里。在此之前，ZWRT 起不来时只能用 TTL 串口处理（见[第六节](#六常见问题与进阶用法)）。

### 2. 切回原厂主系统 / 彻底还原原厂
- **临时引导回原厂主系统：目前不要用**：
  - ZWRT 已经装进统一 `ubi` 之后，**不要执行 `zte-boot oem`，也不要点 BootWeb 网页里的「引导进入原厂系统（保留 BootWeb）」**。原厂 V3.0.6P3N3 的启动脚本会把最后 49 MiB（原厂 `plugin_data`）重新格式化，而这一段现在属于 ZWRT 的 `ubi`，之后 ZWRT 很可能无法启动。这一点是从原厂启动脚本里看出来的，没有实机验证；其他原厂版本没有查过。要回原厂，请按下面的步骤先还原分区。
- **彻底恢复原厂分区并卸载 BootWeb**：
  1. `mtd0 ~ mtd7`（含引导、校准及原厂主系统 `kernel1`）从未被改动，无需还原；
  2. 若曾执行过「重建 UBI」，在 BootWeb 网页展开 **「展开原厂分区还原列表」**，依次选齐 `backups\` 目录下的 `mtd8_kernel2.bin`、`mtd9_osgi1.bin`、`mtd10_osgi2.bin`、`mtd11_plugin_data.bin`，点击 **「上传并还原」** 自动写回并逐页校验；
  3. 点击 **「卸载 BootWeb 并恢复原厂引导」**，校验 `kernel1` 通过后将自动恢复原厂 U-Boot 环境变量并清空 `middle` 分区，重启彻底回到出厂状态。

---

## 四、FTTR 主从组网

### 1. 接线与零配置自动入网（支持光纤分光、多级菊花链与有线 ETH 接入）
1. 主光猫刷 **Full**，从节点刷 **Lite**。Full 默认开启 Mesh 主路由：第一次启动时把主光猫现有的 Wi-Fi 名称和密码导入 Mesh 配置，不改动它们；2.4G 和 5G 名称不同时，从节点也按频段拿到各自的名称和密码。不想要 Mesh 时在 LuCI「Mesh 组网 → 无线与组网」关闭即可，之后升级不会再自动打开。
2. **光纤接入（推荐，已实测）**：从主光猫的 **FTTR 口**接到从光猫的 **PON 口**，多台从光猫用分光器。插上即可，不用按 WPS，也不用配对。
3. **网线接入（没有实测）**：先在主光猫上打开配对窗口（LuCI「Mesh 组网」里的配对按钮或 WPS 键，120 秒），再用网线把主光猫的 LAN 口接到 Lite 的任意网口（`lan1`–`lan4`）。`v2026.12.21-86eb748cca` 及更早版本的“插网线即入网”已经取消。

| 从节点（Lite）状态 | 行为 |
| :--- | :--- |
| 刷完或恢复出厂，未接主节点 | 普通独立路由：`192.168.1.1`，自带 DHCP 服务器；`zmesh-agent` 常驻等待，不开无线回程，也不打开自己的 FTTR 口 |
| 光纤接 ZWRT 主光猫 | `zte-pond` 认出对端是 ZWRT 主光猫、并且认证通过后，`zmesh-agent` 把 `pon` 加入 `br-lan`、打开 NPU 硬件转发、关闭本机 DHCP、LAN 改为 DHCP 客户端，然后加入 Mesh 并同步 2.4G / 5G Wi-Fi |
| 断纤 | 保持从节点配置，接回光纤后自动恢复 |
| 改接到另一台主光猫 | 约 3 分钟没有旧主光猫的消息后重新搜索，并改用新主光猫的配置（没有实机测过） |
| 在本机 LuCI 解绑 | 恢复独立路由 `192.168.1.1` 和 DHCP，Wi-Fi 改用默认名称 `ZWRT-2G` / `ZWRT-5G`（加密和密钥不变），不再自动入网。点「Mesh 组网 → 网络拓扑」里的“恢复自动接入”后重新入网（实测约 25 秒） |

- 从光猫的地址由主光猫的 DHCP 分配，主光猫的 Mesh 页和 FTTR 页有打开从光猫后台的“管理页面”链接。**请给从光猫设置 root 密码。**
- **级联（菊花链）默认关闭**：从光猫下面还要再挂从光猫时，在中间那台上启用 FTTR 口，并打开 LuCI「Mesh 组网 → 无线与组网」里的“FTTR 光口级联（菊花链）”。换成 `zmesh` 之后没有再测过级联，下面第 4 小节是旧版的结果。
- **LOID 认证**（主光猫侧，可选，默认关闭）：`loid`、`loid_pw`、`accept_any` 三种模式和密码错误的情况都已在台架上测过。原厂从光猫没有配置 LOID 时上报的是空值，前两种模式会拒绝它。

### 2. 光衰
两台直接用短光纤对接时光太强：实测从光猫收光约 `-6 dBm`，超过 GPON B+ 的过载上限 `-8 dBm`。建议每跳主从之间总衰减 **13～15 dB**（1:8 分光器，或加 10 dB 固定衰减器，使收光落在 `-13 ~ -20 dBm` 最佳区间）。从光猫的收发光可在主光猫 Mesh 拓扑 / 节点卡片、FTTR 概览页与 `ubus call zte.fttr status` 中查看（已自动隐藏无效的 `-40 dBm` 占位值），偏强或弱光时给出分级提示。

### 3. ZWRT-Mod 与上游 `fxfall/ZWRT` 的区别及上游 PR 进度
本仓库当前固件 `v2026.12.24-77b61fe908` 由 **[vhu231/ZWRT-Mod](https://github.com/vhu231/ZWRT-Mod)** 编译，标签末尾的 10 位哈希就是所用的提交；它合入到哪个上游提交，见[更新日志](changelog/v2026.12.24-77b61fe908.md)。

我们的改动按主题拆成 PR 提给上游，部分由上游维护者改写成自己的提交合入，原 PR 因此显示为“已关闭”而不是“已合并”。下表是 2026-12-22 的情况，之后的进度见[我们提交的 PR](https://github.com/fxfall/ZWRT/pulls?q=author%3Avhu231)：

| 功能 | 本项目 `ZWRT-Mod` / `ZWRT-G7615AV5` | 上游现状 |
| :--- | :--- | :--- |
| **FTTR 误码自动重锁** | `zte-fttrd` 持续监控上行误码，异常时自动重锁 | 已合入（[#327](https://github.com/fxfall/ZWRT/pull/327) 改写为 `60bf50b6cf`） |
| **从光猫光纤自动入网** | `zte-pond` 热插拔通知 `zmesh-agent`，自动加入 `br-lan` 和 Mesh；可在 LuCI 解绑和恢复 | 上游的 `zmesh-agent` 已有自动入网。我们补充的这几部分已合入：[#418](https://github.com/fxfall/ZWRT/pull/418)（更换主光猫后重新搜索）、[#419](https://github.com/fxfall/ZWRT/pull/419)（关闭 Mesh 后从光猫的行为）、[#422](https://github.com/fxfall/ZWRT/pull/422)（上线 / 掉线事件） |
| **NPU 硬件转发** | 从光猫光口二层桥；主光猫光口上行的二层和 NAT 转发；组播复制到 `fttr0` 和 2.5G `lan1` | 二层桥（[#331](https://github.com/fxfall/ZWRT/pull/331)）、组播复制（[#333](https://github.com/fxfall/ZWRT/pull/333)）、2.5G 上联限速（`d61c1b5ac0`）已合入；FTTR 单播硬件表项的写法（[#424](https://github.com/fxfall/ZWRT/pull/424)）也已合入。主光猫上行（[#425](https://github.com/fxfall/ZWRT/pull/425)）已提交，还没有合入 |
| **原厂中兴从光猫（如 G1615）** | 零接触入网、Mesh 同步；在「Mesh 组网 → 原厂从光猫」查看状态和客户端 | 注册、状态查询和管理上游还没有；ACD 查询应答已合入（[#426](https://github.com/fxfall/ZWRT/pull/426)） |
| **从光猫 LOID 认证** | `zte-fttrd` 可选按 LOID 准入 | 已提交（[#423](https://github.com/fxfall/ZWRT/pull/423)），还没有合入 |
| **响应 OLT 的重启命令** | 应答后重新注册一次光口，不再等 OLT 超时踢下线 | GPON / XG-PON 部分已合入（[#427](https://github.com/fxfall/ZWRT/pull/427)） |
| **漫游时保持 Wi-Fi 硬件转发** | 单个终端漫游不再重建全部转发表 | 已合入（[#330](https://github.com/fxfall/ZWRT/pull/330)） |
| **YHTC 光猫的光功率修正** | 纠正以 dBuW 上报的收发光功率 | 已合入（[#390](https://github.com/fxfall/ZWRT/pull/390)） |
| **双 BoB 机型的 GPON 接收** | GPON 模式也做 APD 升压极性探测 | 已合入（[#329](https://github.com/fxfall/ZWRT/pull/329)，见 [#4](https://github.com/vhu231/ZWRT-G7615AV5/issues/4)） |
| **不带 CPU 调频插件** | Full 与 Lite 都不带 `cpufreq` / `luci-app-cpufreq`；频率表与原厂一致，没有 1400 MHz | 上游保留 `luci-app-cpufreq`，加了 60 秒熔断（见 [#8](https://github.com/vhu231/ZWRT-G7615AV5/issues/8)） |
| **Full 冷启 Wi-Fi EEPROM 超时** | 校准数据提前到 `preinit` 准备；去掉 `autosamba` 30 秒死等 | 已合入（[#325](https://github.com/fxfall/ZWRT/pull/325) 改写为 `9941fd1ad9`、`038a5efa53`，见 [#10](https://github.com/vhu231/ZWRT-G7615AV5/issues/10)） |
| **同一 PON 口的 ONU 列表、OLT 校时** | `zte-ponctl peers`；注册时从 OLT 校时（`olt_time=1`） | 已合入（[#326](https://github.com/fxfall/ZWRT/pull/326)、[#328](https://github.com/fxfall/ZWRT/pull/328)） |

### 4. 实测记录（2026-12-18，三台 G7615AV5 菊花链，`ZWRT-Mod`；旧版，当时用的是 `zte-fttr-slave` 和 `zte-meshd`，现在都已移除）
- **三机两跳菊花链硬件转发（主光猫 Full → 从光猫 1 Lite 中继 → 从光猫 2 Lite 叶子）**：
  - 3 台全部 `zwrt-ppu-selftest` **9/9 PASS**，`dmesg` 零告警，Full 冷启 17.8–20.7s 直接加载 Wi-Fi EEPROM 零超时。
  - 两跳下行 `958 Mbit/s`（主光猫 CPU 空闲 96%，中继从光猫 1 空闲 96.2% / 软中断 0.3%）；上行遇异常测距相位时 `zte-fttrd` 6 秒自动重锁自愈，恢复后 1 跳上行 `931 Mbit/s`、2 跳上行 `928 Mbit/s`（0 重传、0 BIP 误码）。
- **零配置自动加入 LAN + 自动加入 Mesh（2 跳叶子从光猫 2 冷测）**：
  - 清空从光猫 2 全部 `zte_mesh` 配置（`enabled=0`、无 token、无 `controller_id`），主光猫完全不点配对/WPS，仅重启 `zte-fttr-slave`：**3.4 秒**内穿透 2 跳光路自动完成 `onboard_state=bound`、同步主光猫 `mesh_token` 与 Wi-Fi SSID/密码，且不中断 LAN/SSH；主光猫 Mesh 概览精确显示 `online_nodes=3`（零重复节点）与真实三层树 `主光猫 → 从光猫 1 → 从光猫 2`。
- **双机并发、NAT、组播与漫游（`0464f95069`）**：
  - 手机连从光猫 5G 打主光猫 2.5G 口：下行 1450–1592 Mbit/s、上行 860–940 Mbit/s，主光猫空闲 97%、从光猫空闲 85%+；
  - 从光猫光纤 1049 Mbit/s + 手机主光猫 Wi-Fi 769 Mbit/s 并发打 2.5G 口合计约 1.8 Gbit/s，主光猫空闲 89%；
  - 经主光猫 NAT 上传约 675 Mbit/s 时软中断 <1%（关闭硬件转发后约 44%）；上联口组播复制到光口和 2.5G 口 100/100 零经 CPU（需在 `br-lan` 开 IGMP snooping）；
  - 802.11v + 802.11r 漫游 3/3 成功，漫游后仍维持 Wi-Fi 硬件转发；2.5G → 1G 22 次与 100M/10M → 2.5G 11 次切速全正常。

### 5. 实测记录（2026-12-19，`v2026.12.19-ea4b77b506`）
两组台架：G7615AV5 主光猫 Full + G7615AV5 从光猫 Lite（AV5 组）；G100P-17N3 主光猫 Full + G7615AV5 从光猫 Lite（G100P 组）。除注明外均为 `v2026.12.19-ea4b77b506` 固件（`r38569+358`），当时 Mesh 用的还是 `zte-meshd`。
- **长时间打流**（关闭主光猫 Mesh，手机连从光猫 5G，`iperf3 -P 2 --bidir`，流量只能走光纤）：
  - AV5 组：服务端为主光猫本机 `iperf3`（受主光猫 CPU 限制，最低空闲约 20%），35 分钟双向平均 350 / 400 Mbit/s（共约 184 GB），relock 0、不掉线，BIP 35 分钟增加 62 个。
  - G100P 组：服务端为有线接主光猫的电脑，本版固件 10 分钟双向平均 423 / 450 Mbit/s；上一个中间构建（从光猫 `zte-meshd` 为同样修改的热补丁）35 分钟 411 / 431 Mbit/s（30 秒最低 385 Mbit/s，共约 205 GB）。BIP 无新增、relock 0、漂移 0、不掉线，从光猫内存稳定。
  - 从光猫重启后光口仍走 NPU 硬件转发（`l2br_gpon_untagged=Y`，本版修复）。
- **零接触入网**（G100P 组从光猫）：`sysupgrade -n` 后首次注册即上线，自动成为 Mesh 子节点、`pon` 入桥、开硬件转发、同步 Wi-Fi，`zwrt-ppu-selftest` 9/9 PASS，`dmesg` 零告警。
- **主光猫重启**：两组各 3 次，主光猫 OLT 初始化后 2–9 秒从光猫首次回到 O5（整个重启期间从光猫离线约 1 分钟）；AV5 组有一次首次上线后又因 BIP 重启激光 2 次，约 15 秒后稳定。
- **断纤与进程被杀**（G100P 组）：关光约 20 秒，开光后 5 秒内恢复，硬件转发与 Mesh 绑定保持；`kill -9 zte-fttrd` 内核立即关光，约 5 秒后 procd 重启服务，从光猫 8–10 秒回到 O5。
- **Full 默认 Mesh 主路由**：Mesh 开启后接管主光猫 Wi-Fi，LuCI 修改 SSID 后从光猫 6–7 秒同步。

### 6. 实测记录（2026-12-22，`v2026.12.22-689ef5ed57`）
台架：G7615AV5 主光猫 Full，下面两台从光猫（G7615AV5 Lite 和原厂 G1615）。之后的 `v2026.12.22-9b4cc0b9ba` 只多了 OLT 重启命令的修复，刷入后只检查了注册、误码、Wi-Fi 名称和内核告警，都正常。标“G100P 台架”的项目，主光猫是 G100P-17N3，从光猫同样是 G7615AV5 Lite。

| 项目 | 结果 |
| :--- | :--- |
| 从光猫注册 | 两台都在线，误码 0，没有重锁 |
| 按频段下发 Wi-Fi 名称和密钥 | 通过 |
| 客户端在主光猫和两台从光猫之间切换 | 5 次，每次 3–9 秒连上，之后的 ping 没有丢；手机静置 330 秒后也能立刻 ping 通（静置在前一个测试版上测的） |
| 从光猫 5G（信道 149 / 80 MHz，一台手机） | 下行 810、上行 699 Mbit/s |
| PPPoE（千兆网口 WAN，VLAN 1080）硬件转发 | 下行 935、上行 553 Mbit/s |
| Wi-Fi 固件复位（手动触发） | L1 复位 2 次、整机重置 1 次，都自己恢复 |
| 重载 `mt7915e` 驱动 | 连续 5 次正常（在前一个测试版上测的，驱动代码相同） |
| LOID 认证四种模式、密码错误 | 通过（在前一个测试版上测的） |
| 原厂 G1615：注册、状态和客户端查询、ACD 查询应答 | 通过 |
| 解绑、恢复自动接入、从光猫重启后恢复 802.11r（G100P 台架） | 通过 |

当前版本 `v2026.12.24-77b61fe908`：2026-12-24 在台架上抽查了改动过的部分。保留配置升级后从光猫重新上线、误码 0，自检没有失败项；手机 5G（160 MHz）下行 921、上行 783 Mbit/s，连在原厂 G1615 从光猫上是 998 / 811 Mbit/s；下载途中 Wi-Fi 芯片复位约 1 秒恢复；人为让硬件重排卡住，约 4 秒后自动恢复。其余项目没有重测。

更早的 `v2026.12.23-289535d904`：2026-12-23 在台架上抽查了改动过的部分。保留配置升级后配置不变，G7615AV5 Lite 和原厂 G1615 都重新上线，自检没有失败项，从光猫上行 936、下行 941 Mbit/s。其余项目没有重测，看 `v2026.12.23-facb2be91b` 的结果。

更早的 `v2026.12.23-facb2be91b`：2026-12-23 在台架上验收，主光猫 G7615AV5 Full，带 G7615AV5 Lite 和原厂 G1615，全部走硬件转发。主要结果：从光猫上行 917–927、下行 941 Mbit/s；PPPoE 下行 936、上行 771 Mbit/s；主光猫 5G 手机下行 826、上行 652 Mbit/s；手机在三台之间漫游，每次中断 3.1–3.7 秒；重启主光猫和开关 FTTR 后，两台从光猫都自动恢复；自检没有失败项。Lite 不保留配置升级后自动入网在 G100P 台架上通过。Full 不保留配置的首次开机没有在本机上测。完整结果和已知风险见[更新日志](changelog/v2026.12.23-facb2be91b.md)。

**截至 `v2026.12.22-9b4cc0b9ba` 还没有实测**（之后测过的见上面“当前版本”）：光口 WAN 接运营商 OLT、不保留配置升级后的首次开机和自动入网、Mesh 关着的主光猫升级后管理原厂从光猫、组播硬件转发和运营商 IPTV（有 PON 口的网桥默认打开 IGMP / MLD snooping）、网线接入的 Lite、更换主光猫、换成 `zmesh` 之后的级联、2.5G 口接千兆设备时的速度、BootWeb 布局。

### 7. 当前版本已知问题
- **客户端扫描 Wi-Fi 时会丢一部分 UDP 包**：连从光猫的手机收 20 Mbit/s 的 UDP 流、期间扫描一次，丢 4.1–4.5%。省电缓冲和原厂一样是每个终端 128 包；台架上改成 512 后两轮测试都没有丢包，但改这个值的调试开关从 `v2026.12.24-f5ac04dff9` 起去掉了。
- **关闭 Wi-Fi 硬件转发（WOE）的设置，升级后要重新做一次**：它写在 `/etc/modules.d/mt7915e`，这个文件不在保留配置的范围内（从升级脚本看出来的，没有实测），升级后 WOE 会恢复为开启。重新关闭后要重启才生效。
- **双频合一默认关闭**：打开后同一设备在 2.4G / 5G 之间的 802.11r 切换没有在新版上重新压测。
- **2.5G 口（`lan1`）**：旧版接纯千兆设备约 10 秒后掉到 100M 的问题，修复（[#376](https://github.com/fxfall/ZWRT/pull/376)）从 `v2026.12.22` 起已包含，但千兆速率下的测速还没有做。FTTR 开启且该口协商在 10M / 100M 时不做上联限速，大流量下可能有少量重传。
- **隔离 SSID 在 `v2026.12.22-9b4cc0b9ba` 及更早的版本里不可靠**：设了 `isolate 1` 的 SSID 在重载 Wi-Fi 后，同一 SSID 的客户端可能仍能经硬件互通（在本机上测到；ARP 仍被挡住，要先知道对方的 MAC，但不能因此当作隔离有效）。之后的版本已改（ZWRT-Mod 补丁 797-30），结果见上面“当前版本”。`isolate 1` 只管同一个 SSID，2.4G 和 5G 之间、和从光猫上的客户端之间仍能互通。
- **主光猫光口上行的硬件转发**：打开从光猫之间的客户端隔离（驱动接口 `fttr_client_isolate`，默认关）后，上行仍走硬件；NPU 指令装不上时才改走 CPU，隔离照样有效（按代码，没有专项测过）。硬件转发打开了却走不了时，FTTR 页会显示原因。
- 开机或恢复出厂后首次上线的十几秒内，主光猫可能因误码重启激光 1–2 次（`relocks`），之后稳定。主光猫空闲时偶尔增加个别 BIP 误码，原厂固件也是这样。
- `zte-fttrd` 一小时内崩溃超过 5 次时不会再被拉起，激光保持关闭，需要 `/etc/init.d/zte-fttrd restart` 或重启主光猫。

---

## 五、实机兼容性与验收记录

### 已实机验证兼容批次（ZTE ZXHN G7615AV5，中国移动版，`vid=104`）

| 出厂批次 | 原厂软件版本（主 / 备） | 出厂运行槽位 | 开 Telnet 方式 | 刷机与验收状态 | 备注 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **2024.09** | `V3.0.6P3N3` / `V3.0.6P2N8` | `rootfs1` (`mtdblock12`) | `zteOnu` V3（80 端口，免改 MAC 可开） | ✅ **完全兼容**<br>高大全版 `9/9 PASS` | 实测 `mtd8` 含 `0xfc0000` 出厂坏块，自动避让坏块一次刷通；首启 DHCP 正常 |
| **2025.03** | `V3.0.6P3N4` / `V3.0.6P3N4` | `rootfs2` (`mtdblock13`)<br>或 `rootfs1` (`mtdblock12`)，因机而异 | `zteOnu` V3（80 端口） | ✅ **完全兼容**<br>高大全版 `9/9 PASS`（2 台） | 首启 DHCP 正常，2.5G 口（`lan1`）5/5 热插拔秒连 |
| **2026 批次** | 未记录 | — | ❌ `zteOnu` 开不了 Telnet（原厂已封堵，见 [#5](https://github.com/vhu231/ZWRT-G7615AV5/issues/5)） | ⚠️ **未验证**<br>本仓库没有这一批的机器 | 先用其他工具或 TTL 串口开启 Telnet，再加 `--telnet-user` / `--telnet-pass` 运行刷机脚本（见[第六节](#六常见问题与进阶用法)）；BootWeb 在这一批上没有验证过 |

### 已实机验证的在线升级（ZWRT → 新版 ZWRT）

| 固件版本 | 升级方式 | 验证机器 | 验收状态 |
| :--- | :--- | :--- | :--- |
| [`v2026.12.24-77b61fe908`](https://github.com/vhu231/ZWRT-G7615AV5/releases/tag/v2026.12.24-77b61fe908) Full + Lite | 从 `v2026.12.24-d860a923c6` 的后续测试版执行 `sysupgrade`，**保留配置** | 台架主光猫 1 台（Full）、从光猫 2 台（Lite，分别接 G7615AV5 和 G100P 主光猫） | ✅ 从光猫重新上线，误码 0，没有内核告警 |
| [`v2026.12.24-d860a923c6`](https://github.com/vhu231/ZWRT-G7615AV5/releases/tag/v2026.12.24-d860a923c6) Full + Lite | 从 `v2026.12.24-f5ac04dff9` 的后续测试版执行 `sysupgrade`，**保留配置** | 台架主光猫 1 台（Full）、从光猫 2 台（Lite，分别接 G7615AV5 和 G100P 主光猫） | ✅ 从光猫重新上线，误码 0，没有内核告警 |
| [`v2026.12.24-f5ac04dff9`](https://github.com/vhu231/ZWRT-G7615AV5/releases/tag/v2026.12.24-f5ac04dff9) Full + Lite | 从没有发布的测试版执行 `sysupgrade`，**保留配置** | 台架主光猫 1 台（Full）、从光猫 2 台（Lite，分别接 G7615AV5 和 G100P 主光猫） | ✅ 从光猫重新上线，误码 0，没有内核告警 |
| [`v2026.12.23-5c435e79eb`](https://github.com/vhu231/ZWRT-G7615AV5/releases/tag/v2026.12.23-5c435e79eb) Full + Lite | 从没有发布的测试版执行 `sysupgrade`，**保留配置** | 台架主光猫 1 台（Full）、从光猫 2 台（Lite，分别接 G7615AV5 和 G100P 主光猫） | ✅ 从光猫重新上线，误码 0，没有内核告警 |
| [`v2026.12.23-5320e025e0`](https://github.com/vhu231/ZWRT-G7615AV5/releases/tag/v2026.12.23-5320e025e0) Full + Lite | 从 `v2026.12.23-289535d904` 执行 `sysupgrade`，**保留配置** | 台架主光猫 1 台（Full）、从光猫 2 台（Lite，分别接 G7615AV5 和 G100P 主光猫） | ✅ 配置文件逐个比对一致，从光猫重新上线，误码 0，没有内核告警 |
| [`v2026.12.23-289535d904`](https://github.com/vhu231/ZWRT-G7615AV5/releases/tag/v2026.12.23-289535d904) Full + Lite | 从 `v2026.12.23-facb2be91b` 执行 `sysupgrade`，**保留配置** | 台架主光猫 1 台（Full）、从光猫 1 台（Lite） | ✅ 配置文件逐个比对一致，从光猫重新上线，误码 0，没有内核告警 |
| [`v2026.12.23-facb2be91b`](https://github.com/vhu231/ZWRT-G7615AV5/releases/tag/v2026.12.23-facb2be91b) Full + Lite | 从本轮测试版执行 `sysupgrade`，**保留配置**；没有测从上一个正式版直接升级 | 台架主光猫 1 台（Full）、从光猫 2 台（Lite，分别接 G7615AV5 和 G100P 主光猫） | ✅ 配置保留（只在 `system` 里多一个标记），从光猫重新上线，误码 0，没有内核告警 |
| [`v2026.12.22-9b4cc0b9ba`](https://github.com/vhu231/ZWRT-G7615AV5/releases/tag/v2026.12.22-9b4cc0b9ba) Full + Lite | 在 `v2026.12.22-689ef5ed57` 上执行 `sysupgrade`，**保留配置** | 台架主光猫 1 台（Full）、从光猫 2 台（Lite，分别接 G7615AV5 和 G100P 主光猫） | ✅ 配置保留，从光猫重新上线，误码 0，2.4G / 5G 名称正确，没有内核告警；完整验收在 `v2026.12.22-689ef5ed57` 上做的，见[第四节第 6 小节](#6-实测记录2026-12-22v20261222-689ef5ed57) |
| [`v2026.12.15-aae414d`](https://github.com/vhu231/ZWRT-G7615AV5/releases/tag/v2026.12.15-aae414d) 高大全版 | 在 `v2026.12.14-acfe6cb` 上执行 `sysupgrade`，**保留配置** | 2 台 2025.03 批次 + 安卓 `SO-54C` | ✅ 2/2 台 `zwrt-ppu-selftest --quick` **9/9 PASS**；2.4G+5G 双频并发 `iperf3` + 20 轮秒级重连风暴 `dmesg` 零告警、零 BAID/ZCAM 泄漏 |
| [`v2026.12.14-acfe6cb`](https://github.com/vhu231/ZWRT-G7615AV5/releases/tag/v2026.12.14-acfe6cb) 高大全版 | 在已刷 ZWRT（`r38613-272deb42d7`）上执行 `sysupgrade`，**保留配置** | 2 台 2025.03 批次（`rootfs1` / `rootfs2` 各 1 台） | ✅ 2/2 台 `zwrt-ppu-selftest --quick` **9/9 PASS**；原配置完整保留，NPU 行为审计 / Lumen / automount / autosamba 正常 |

---

## 六、常见问题与进阶用法

- **自定义超管密码**（若某批次不是 `CMCCAdmin / aDm8H%MdA`）：
  ```powershell
  python scripts\flash_g7615av5.py --legacy-initramfs --bind-ip 192.168.1.100 --web-user <账号> --web-pass <密码>
  ```
- **已开启 Telnet（如 `root / Zte521`）直接刷机**：
  ```powershell
  python scripts\flash_g7615av5.py --legacy-initramfs --bind-ip 192.168.1.100 --telnet-user root --telnet-pass Zte521
  ```
- **刷 Lite 版（从光猫）**：
  ```powershell
  .\一键刷机_G7615AV5.bat --edition lite
  ```
  已经是 ZWRT 的机器可以直接在线升级；从别的版本换成 Lite 时不要保留配置：`sysupgrade -n <lite 固件>`。

  > ⚠️ **`v2026.12.19-0f16238734` 及更早的 Lite 版（含 `zte-fttr-slave`）升级到新版时，必须不保留配置**（LuCI 升级时取消勾选「保留配置」，或 `sysupgrade -n`），即升级并恢复出厂设置，新版不迁移这些旧版 Lite 的配置。恢复出厂后用光纤接上主光猫即可自动入网。
- **仅备份全分区不刷机**：双击运行 `仅备份全分区_G7615AV5.bat`（默认走免防火墙出站 TCP 高速备份）。
- **仅刷入 BootWeb 恢复台不自动刷固件（实验性）**：双击运行 `刷入BootWeb恢复台_G7615AV5.bat`（若无需本地备份可加 `--skip-backup` 参数，约 25 秒直进 `http://192.168.1.1/`）。
- **BOOT 版本检查**：写 U-Boot 启动参数前（模式 `[1]`/`[2]`/`[3]` 都会），脚本从备份的 `mtd1_u-boot.bin` 里读出 BOOT 版本并打印。目前只在 `V3.0.6P1N6` 上实测过；其他版本或读不到版本（例如用了 `--skip-backup`）时，要输入 `yes` 才继续。无人值守运行可加 `--allow-unverified-boot` 跳过确认。
- **BootWeb 超时诊断**：刷入 BootWeb 后若 75 秒内没上线，脚本不再打印报错堆栈，而是继续探测约 2 分钟：若 `http://192.168.1.1/` 出现原厂登录页，提示「BootWeb 没接管，原厂已启动」；始终连不上时列出要检查和反馈的信息（网口、`ping`、`arp -a`、指示灯）。
- **直接运行 Python 脚本时的模式**：不带 `--menu` 时脚本默认走 BootWeb（模式 `[1]`），所以上面的命令都显式加了 `--legacy-initramfs`（模式 `[3]`）；想用 BootWeb 时去掉这个参数。
- **自行在 Linux / WSL 从源码复现编译**（与 GitHub Actions 同一套流程）：
  ```powershell
  wsl -u root -- bash scripts/wsl_build_g7615av5_full.sh   # 高大全版 / 主光猫 (无 iStore，含 BootWeb 支持) → firmware\
  wsl -u root -- bash scripts/wsl_build_g7615av5_lite.sh   # Lite 版 / 从光猫                             → firmware\lite\
  wsl -u root -- bash scripts/wsl_build_g7615av5.sh        # 传统过渡 initramfs.itb                → firmware\
  ```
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
- [LianZiZhou/luci-theme-winbox](https://github.com/LianZiZhou/luci-theme-winbox) — WinBox 多窗口桌面主题

### 许可证说明（License）

- **下游原创内容（MIT）**：本仓库原创的自动化备份/刷机脚本、烧录与引导控制辅助工具源码、批处理入口与文档（`scripts/`、`tools/mtd_flash.c`、`tools/zte_boot.c`、`*.bat`、`README.md`）采用 **[MIT License](LICENSE)** 开源。
- **上游固件与第三方组件（跟随各自上游协议）**：Release 中发布的预编译固件镜像及第三方工具严格遵循其各自上游开源许可证——OpenWrt / ImmortalWrt / [fxfall/ZWRT](https://github.com/fxfall/ZWRT) 内核与平台层遵循 **GPL-2.0-only**，[Septrum101/zteOnu](https://github.com/Septrum101/zteOnu) 及各软件包均遵循其对应上游开源许可证。
