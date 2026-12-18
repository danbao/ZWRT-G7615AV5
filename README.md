# ZWRT-G7615AV5 — ZTE ZXHN G7615AV5 免拆一键备份、ZTE-BootWeb 恢复台与 ZWRT 刷机工具包

基于 [fxfall/ZWRT](https://github.com/fxfall/ZWRT)（ImmortalWrt `25.12-SNAPSHOT` + **Linux 7.3.9** + **ZFP V4.0 全栈硬件加速**），面向 **中国移动 ZTE ZXHN G7615AV5（FTTR 主网关，vid=104，256 MiB SPI-NAND）** 打造的**免拆机纯 Telnet 自动化全分区备份 + `ZTE-BootWeb` 网页版 U-Boot 恢复台安全刷机套件**，统一内置 **高大全版（Full，无 iStore）** 预编译固件与全套免拆工具。

> 📦 **固件更新位置**：今后的新固件在 **[ZWRT-Mod 的 Releases](https://github.com/vhu231/ZWRT-Mod/releases)** 发布，并同步到本仓库的 [Releases](https://github.com/vhu231/ZWRT-G7615AV5/releases) 和 [`firmware/`](firmware) 目录。ZWRT-Mod 里还没有 G7615AV5 的固件时，请继续使用本仓库的最新版本。

> ⚠️ **仅限 ZTE ZXHN G7615AV5（`vid=104`，原厂 `kernel1/2` 各 48 MiB）使用！严禁跨机型刷写！**

---

## 一、预编译固件与 ZTE-BootWeb 分区架构（见 [Releases](https://github.com/vhu231/ZWRT-G7615AV5/releases)）

### 1. 固件规格

| 版本 | 适用场景 | 压缩参数 | 核心特性与内置软件 |
| :--- | :--- | :--- | :--- |
| **高大全版 (`Full`)** | 一步到位日常主力（纯净无 iStore） | SquashFS XZ<br>**`1 MiB` 块大小** | 完整 ZWRT ZFP V4.0 硬件加速 + 原生 MT7916 Wi-Fi 6 & WOE + Combo PON + 1G2.5G FTTR (`zte-fttrd`) + EasyMesh (`zte-meshd`) + `Design` / `Argon` / `WinBox`（内置不设为默认，含 ZWRT & LEDE 原生桌面适配插件）多主题 + 内置 **`zte-boot`（BootWeb 引导切换工具）** + `luci-app-zte-iptv` + `luci-app-prism`（NPU 直通双核分流）+ `luci-app-flowproxy` + `luci-app-fwupdate` + `Diskman` + `Samba4` + `CIFS` + `VSFTPD` + `FileTransfer` + `TTYD` + `DDNS` + `UPnP` + `WOL` + `usteer` 漫游 + `CPU 调频 (cpufreq)` + `一键释放内存 (ramfree)` + `Vlmcsd KMS` + `OpenVPN Server`（首启零阻塞 + `kmod-npu-tun` 硬件加速）+ `luci-app-zte-audit` NPU 行为审计 + `luci-app-lumen` 轻量网关 + 双 USB 存储（ext4/exFAT/NTFS3/FAT，`automount` + `autosamba`）+ **ZRAM `lzo-rle` 内存压缩** + **`br-lan` 组播 SSDP/WSD/mDNS `raw_prerouting NOTRACK` 免连接跟踪优化** + `bash`/`unzip`/`coreutils-timeout`/`ss`/`htop`/`iperf3`/`curl`/`nano` |
| **Lite 版 (`Lite`)** | FTTR 从光猫 | 同上 | ZWRT 默认软件集（硬件加速、Wi-Fi 6、PON、`zte-fttrd`、`zte-meshd`、LuCI）+ `TTYD` + `usteer` + `iperf3` / `htop` / `curl` + ZRAM；不含存储、共享、VPN 等应用 |

两个版本的区别在首次开机的默认设置：**Full 默认打开 FTTR 口的 mini-OLT（主光猫）**，**Lite 默认打开从光猫自动模式**。用法见[第四节](#四fttr-主从组网)。

### 2. 默认推荐：ZTE-BootWeb 免拆不死引导架构（零变砖风险）

相比覆盖原厂 `kernel1` 的传统直刷方案，本工具包默认采用 **ZTE-BootWeb 网页版 U-Boot 恢复台架构**：
- **原厂引导与主系统 100% 完好保留**：`mtd0 ~ mtd7`（含 `bootrom`、`u-boot`、校准参数 `parameter tags` / `wlan`、`usercfg` 以及 **48 MiB 原厂主系统 `kernel1 @ 0x01700000`**）全程只读保护、分毫不改；
- **空闲分区驻留恢复台**：`bootweb-g7615av5.uImage`（62 KiB）与 `ZXBW` 状态块仅写入原厂闲置全空分区 `mtd6 (middle @ 0x01100000, 6 MiB)`；
- **185 MiB 统一动态 UBI（`0x04700000..0x10000000`）**：将 `kernel2 + osgi1 + osgi2 + plugin_data` 合并为统一 UBI（内含 `ubi0:kernel` + `ubi0:rootfs` + `ubi0:rootfs_data`，剩余 `/overlay` 约 **140+ MiB**），直接兼容本仓库 `*-squashfs-sysupgrade.bin` 的 BootWeb 网页刷入与后续 LuCI / SSH 在线 `sysupgrade`；
- **免受 Windows 防火墙拦截**：备份与推送全程采用 `zx_recv` / `tcp-send` **电脑主动向光猫出站直推/直拉（TCP 18089/18090 + CRC32 & SHA-256 双重校验）**，无需放行任何本机入站端口。

---

## 二、一键免拆部署教程（支持多台批量刷机）

### 第 1 步：下载本仓库（开箱即用，已内置全部固件与工具）
直接克隆或下载本仓库 ZIP 到本地目录（例如 `C:\ZWRT-G7615AV5`），确保本机已安装 **Python 3** 和 Windows 自带 **OpenSSH (`ssh`)** 即可——**仓库内已直接打包好全部预编译固件与工具**：
- `tools\zteOnu.exe`（支持 2024–2026 `webFac` V3 协议自动开启原厂临时 Telnet，已开 `root / Zte521` 的机器自动直连）
- `tools\bootweb-g7615av5.uImage` / `tools\zx_bootweb_ctl` / `tools\zx_recv.b64`（G7615AV5 专属 ZTE-BootWeb 网页恢复台与免防火墙出站传输组件）
- `tools\ZTE-BootWeb刷机工具.exe`（独立 Windows 图形界面版 BootWeb 刷入工具，供已开 Telnet 后偏好 GUI 手动刷机的用户选用）
- `firmware\zwrt-zte-zx279133-zte_g7615av5-squashfs-sysupgrade.bin`（高大全版正式固件，无 iStore）
- `firmware\zwrt-zte-zx279133-zte_g7615av5-initramfs.itb` + `tools\mtd_flash_aarch64`（传统两阶段兼容模式备用）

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

> **为什么要先设静态 IP？** `BootWeb` 网页恢复台（`http://192.168.1.1/`）运行于 U-Boot 阶段，不提供 DHCP 服务；提前设好 `192.168.1.100/24` 可保证原厂系统 → BootWeb 恢复台 → ZWRT 正式系统三阶段无缝直连。

### 第 3 步：连接光猫并一键刷机（支持全自动或网页手动两种方式）
1. **拔掉光猫光纤**，接通电源，网线直连电脑与光猫 **千兆 LAN2 / LAN3 / LAN4 口**。
   > ⚠️ **网口提示**：BootWeb 恢复台与内存引导阶段**请勿插 2.5G 口（`lan1`）**，刷机全程请插光猫的 **LAN2 / LAN3 / LAN4 千兆口**。
2. 等待光猫启动完成，任选以下方式运行：

#### 方式 A（推荐）：一键全自动「备份 + BootWeb + 高大全固件 + 自动验收」
直接双击运行 **`一键刷机_G7615AV5.bat`**，直接按回车选择默认模式 **`[1]`**，脚本将全自动完成（全程无需人工干预，**期间切勿断电或拔网线**）：
1. **自动开 Telnet**：调用 V3 版 `zteOnu.exe`（80 端口，默认超密 `CMCCAdmin / aDm8H%MdA`；若该机已开 `root / Zte521` 或已处于 BootWeb 恢复台则自动识别接管）；
2. **阶段 0（免防火墙出站全分区备份）**：分块导出 `mtd1`~`mtd11`（全部 256 MiB 分区 + `setmac` + 原厂 U-Boot `env`）至 `backups\G7615AV5_<SN>_<MAC>_<时间戳>\`，**CRC32 + SHA-256 双向校验**；
3. **阶段 1（安装 ZTE-BootWeb 到 `mtd6`）**：校验原厂 `kernel1` 头部与 CRC32 完好，将 `bootweb-g7615av5.uImage` 安装至空闲 `mtd6 (middle @ 0x01100000)` 并重启进入 `http://192.168.1.1/` 恢复台（约 20~25 秒）；
4. **阶段 2（BootWeb HTTP 自动刷入高大全固件）**：直连 BootWeb API（自动绕过 Windows 系统代理），自动执行首次「重建 185 MiB UBI」→ 上传并校验刷入 `firmware\zwrt-zte-zx279133-zte_g7615av5-squashfs-sysupgrade.bin` → 自动重启；
5. **阶段 3（正式版自动验收）**：等待 ZWRT SSH 上线，自动核验机型、`zte-boot status`、`/overlay` 空间并运行 `zwrt-ppu-selftest --quick`。

#### 方式 B：先刷入 BootWeb 网页恢复台，再在浏览器手动选包刷机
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

## 三、ZTE-BootWeb 日常救砖、双系统切回原厂与卸载还原

### 1. 日常随时进入 BootWeb 恢复台（`http://192.168.1.1/`，约 20~25 秒就绪）
电脑网口设静态 IP `192.168.1.100/24` 并插光猫千兆 LAN2/LAN3/LAN4 口，任选其一：
- **方式 1（推荐，免卡针物理按键）**：断电状态下**按住机身侧面的 `WiFi (WLAN)` 键或 `LED` 指示灯键**再插电，约 17 秒看到**红色故障灯闪烁**后松手，即可进入 `http://192.168.1.1/`。
- **方式 2（Reset 复位孔）**：先插电等待约 **4~5 秒**（待电源绿灯亮起，避开原厂 U-Boot 通电初段的 TFTP `upgrade.bin` 探测），再按住 `Reset` 键至红灯快闪时松手。
- **方式 3（ZWRT SSH / TTYD 命令行）**：
  ```bash
  zte-boot bootweb && reboot
  ```

### 2. 切回原厂主系统 / 彻底还原原厂
- **临时引导回原厂主系统（保留 ZWRT 与 BootWeb）**：
  - 在 BootWeb 网页点击 **「引导进入原厂系统（保留 BootWeb）」**，或在 ZWRT SSH 执行 `zte-boot oem && reboot`，设备将单次引导原厂主系统 `kernel1`（再次重启或按住 WiFi/LED 键插电仍可回到 ZWRT / BootWeb）。
- **彻底恢复原厂分区并卸载 BootWeb**：
  1. `mtd0 ~ mtd7`（含引导、校准及原厂主系统 `kernel1`）从未被改动，无需还原；
  2. 若曾执行过「重建 UBI」，在 BootWeb 网页展开 **「展开原厂分区还原列表」**，依次选齐 `backups\` 目录下的 `mtd8_kernel2.bin`、`mtd9_osgi1.bin`、`mtd10_osgi2.bin`、`mtd11_plugin_data.bin`，点击 **「上传并还原」** 自动写回并逐页校验；
  3. 点击 **「卸载 BootWeb 并恢复原厂引导」**，校验 `kernel1` 通过后将自动恢复原厂 U-Boot 环境变量并清空 `middle` 分区，重启彻底回到出厂状态。

---

## 四、FTTR 主从组网

### 1. 接线与使用
1. 主光猫刷 **Full**，从光猫刷 **Lite**。
2. 光纤从**主光猫的 FTTR 口**（下行口）接到**从光猫的 PON 口**（上联口）。多台从光猫时，主光猫 FTTR 口先接分光器。
3. 不用做任何配置。从光猫识别到主光猫后自动完成：
   - PON 口加入 `br-lan`，LAN 口、Wi-Fi 和 PON 口在同一个二层网络里；
   - 关闭本机的 DHCP / RA 服务，`lan` 改成 DHCP 客户端，从主光猫取地址；
   - 之后在主光猫的「DHCP 租约」里可以找到 `ZWRT-Slave-XXXXXX`（后六位是 `lan1` 的 MAC）。

| 从光猫的状态 | 行为 |
| :--- | :--- |
| 刷完或恢复出厂，PON 口没接主光猫 | 普通路由：`192.168.1.1`，自带 DHCP 服务器 |
| PON 口接到 ZWRT 主光猫 | 几秒后变成 AP（如上），设置写入闪存，重启后保持 |
| 光纤断开 | 保持 AP 设置，不会自己变回路由；接回后继续使用 |
| PON 口改接运营商或其他 OLT | 恢复成加入之前的网络设置 |
| 长按 Reset 恢复出厂 | 回到第一行，再接上主光猫会重新自动加入 |

- 断纤时拿不到 DHCP 地址，可以用固定的备用地址登录：`zte-fttr-slave status` 会显示（`169.254.x.x`，电脑设成自动获取即可访问）。
- 手动开关：LuCI「PON」页面，或命令 `zte-fttr-slave enable` / `zte-fttr-slave disable`。Full 版也能这样当从光猫用。
- `lan` 网桥开了 VLAN 过滤时不会自动加入，日志里会说明。

### 2. 光衰
两台直接用短光纤对接时光太强：实测从光猫收光 `-6 dBm`，超过 GPON B+ 的过载上限 `-8 dBm`。建议主从之间总衰减 **13～15 dB**（1:8 分光器，或加 10 dB 固定衰减器）。从光猫的收光可用 `zte-ponctl ddm` 查看；主光猫的 Mesh 页面和 `ubus call zte.fttr status` 也会显示每台从光猫的收发光（`onu_rx_dbm` / `onu_tx_dbm`），太强或太弱时给出提示。主光猫自己一侧的收光 `olt_rx_dbm` 目前是占位值，不能作为依据。

### 3. 源码与上游 PR
这些功能的源码在 **[vhu231/ZWRT-Mod](https://github.com/vhu231/ZWRT-Mod)** 的 `next` 分支（`fxfall/ZWRT@next` 加上下表的改动和 ZWRT-Mod 自己的功能），本仓库的编译脚本直接从那里取源码，不再另外打补丁。各项改动也已提交给上游（从光猫和主光猫的硬件转发、漫游后的硬件转发修复、Mesh 的两个默认值除外，还没有提交）：

| 上游 PR | 内容 |
| :--- | :--- |
| [fxfall/ZWRT#304](https://github.com/fxfall/ZWRT/pull/304) | 主光猫 mini-OLT：从光猫上行数据保留 GEM 标签交给 `fttr0`；`zte-fttrd` 的 2 倍过采样接收、测距、带宽图、OMCI 下发、接收自动调谐；从光猫收发光功率读数 |
| [fxfall/ZWRT#306](https://github.com/fxfall/ZWRT/pull/306) | `zte-meshd`：修复配对时崩溃（辅助函数先用后定义） |
| [fxfall/ZWRT#307](https://github.com/fxfall/ZWRT/pull/307) | 2.5G 网口：PHY 掉线后给线路侧断电重上（2.5G 之后协商到 1G 不再出现大量 CRC 错误的坏链路）；交换芯片 PCS 回到 2.5G 时写回 1000M（接过 10M/100M 设备后 2.5G 口不再“有链路、收不到包”） |
| [fxfall/ZWRT#308](https://github.com/fxfall/ZWRT/pull/308) | 到 2.5G 网口的上联按网口速率限速（Wi-Fi / 光纤往 2.5G 口的大流量不再在交换芯片里丢包） |
| [fxfall/ZWRT#309](https://github.com/fxfall/ZWRT/pull/309) | 从光猫自动加入主光猫网络（`zte-fttr-slave`）；主从之间另有网线时让 STP 保留光纤 |

### 4. 实测记录（2026-12-18，两台 G7615AV5，`vhu231/ZWRT-Mod@0464f95069`）
硬件转发（从光猫和主光猫）、漫游、组播、NAT、自检和断纤恢复是在这份固件（`0464f95069`）上测的。其余各项是在同一天更早的构建上测的：自动加入、光纤吞吐、光功率、网线阻断和 Mesh 绑定在 `fb8a39d29e`；2.5G 网口的各项计数在 `fb8a39d29e` 之前的一份构建（2.5G 口、交换芯片和上联的驱动源码相同）。
- **自动加入**：从光猫刷 Lite（不保留配置）后约 2.5 分钟出现在主光猫的 DHCP 租约里；重启后保持。
- **光纤吞吐**（TCP 4 流，电脑接主光猫 2.5G 口）：电脑 → 从光猫 1.9 Gbps，从光猫 → 电脑 0.75～0.79 Gbps（上行是 GPON 的 1.244G）。
- **光功率读数**：主光猫显示从光猫收光 -6.50 dBm、发光 2.41 dBm，与从光猫自己的读数（-6.50 / 2.44）一致（改之前主光猫固定显示 4.6 dBm / 0）。
- **光纤和网线同时接着**：从光猫阻断网线口、保留光纤（改之前相反，流量走 1G 网线）。
- **从光猫硬件转发**：从光猫加入后，光纤和它的网口、Wi-Fi 之间由芯片直接转发。手机连从光猫 5G、iperf3 TCP 打到主光猫 2.5G 口上的电脑：下行约 1450～1590 Mbps、上行约 860～940 Mbps，从光猫 CPU 空闲约 85%（改之前是软件转发，下行 396～432 Mbps，CPU 空闲约 45%）。光纤和网线并联、断纤后改走网线再切回，在硬件转发下行为不变。
- **主光猫硬件转发**：从光猫方向来的流量由主光猫的芯片直接转发。从光猫经光纤约 1050 Mbps 与手机经主光猫 Wi-Fi 约 770 Mbps 同时发往电脑，合计约 1.8 Gbps，主光猫 CPU 空闲 89%；经主光猫 NAT 上传约 670～680 Mbps 时主光猫软中断 1% 以下（关掉后约 44%）；上联口进来、成员在从光猫和 2.5G 口上的组播（网桥开了 IGMP snooping）100 个包都收到 100 个，主光猫 CPU 收到 0 个。打开后三分钟内硬复位，下次开机保持关闭，重新保存 FTTR 配置后恢复。
- **漫游**：手机在主光猫和从光猫之间做 802.11v + 802.11r 切换 3 次都成功，每次丢 2 个 ping（每秒一次），漫游后仍走 Wi-Fi 硬件转发（上一版漫游后会掉到 CPU 转发，已修复）。
- **2.5G 网口**：手机 Wi-Fi → 电脑 UDP 200 / 600 Mbps 不丢包，TCP 530～585 Mbps（改之前 240～286 Mbps）；2.5G → 1G 22 次没有坏链路（改之前 36 次里 14 次）；100M / 10M → 2.5G 11 次都正常（改之前每次都收不到包，要重启才恢复）。
- **Mesh**：主光猫做 controller、从光猫启用 Mesh 后经光纤自动绑定成 agent，SSID、密钥、802.11r/k/v 同步；重启后保持。新装时「双频合一」默认关闭（5G 的 Wi-Fi 名称加 `-5G` 后缀），回程模式默认「仅使用有线 / 光纤回程」（这个模式下主光猫不创建无线回程接口，要用无线回程或无线方式配对子节点，先在 Mesh 高级设置里改成自动或仅无线）：这样断开光纤时从光猫不重启射频，到从光猫的 ping 断 7 秒后改走主从之间的网线，光纤恢复时再断 5 秒切回（没接网线就一直断到光纤恢复）。把回程模式改成自动后，断开光纤 30 秒内改走 802.11s 无线回程，接回后约 7 秒切回，没有环路，但切换时从光猫上的终端会掉线 10～80 秒。在主光猫上改了 Mesh 的 SSID 或密钥后要执行一次 `ubus call zte.mesh reload`（LuCI 保存时会做）；命令行启用时记得 `/etc/init.d/zte-meshd enable`，否则重启后服务不会起来。

**已知限制**
- 打开「双频合一」后，上一版里终端在同一台设备的 2.4G 和 5G 之间做 802.11r 快速切换时可能完全不通，要断开 Wi-Fi 重连才恢复。这一版修了漫游后硬件转发表项被误清的问题，但打开双频合一的情况没有重新测，所以默认仍然关闭。
- 从光猫重新上线通常只要几秒；落在个别测距相位时 OMCI 很慢（实测多等半分钟到 2 分钟），严重时上行有误码、上传速度明显下降，让从光猫重新上线一次（重启从光猫或拔插光纤）会换相位。原因没有查清，也可能与光纤有关。
- 组播要走硬件，需要在 LAN 网桥上打开 IGMP snooping（默认没开，不开时由 CPU 转发）；IPTV（运营商组播 VLAN）没有测；接运营商 OLT 的用法这次没有重新测。
- 主光猫硬件转发只在一主一从上验证过；它的重启保护只管打开后三分钟内的异常重启（死机、看门狗复位、断电）。原厂系统的从光猫（如 G1615）接 ZWRT 主光猫没有验证：对照原厂固件（静态分析），ZWRT 的组播 / 广播 GEM 口用法与原厂主光猫不同。
- FTTR 开着且 2.5G 口协商在 10M / 100M 时不做限速（与上游行为一样），大流量会有少量重传。
- 从光猫自己的 FTTR 口默认也开着，可以再接下一级，但只有两台机器，菊花链和一主多从都没有实测。

---

## 五、实机兼容性与验收记录

### 已实机验证兼容批次（ZTE ZXHN G7615AV5，中国移动版，`vid=104`）

| 出厂批次 | 原厂软件版本（主 / 备） | 出厂运行槽位 | 开 Telnet 方式 | 刷机与验收状态 | 备注 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **2024.09** | `V3.0.6P3N3` / `V3.0.6P2N8` | `rootfs1` (`mtdblock12`) | `zteOnu` V3（80 端口，免改 MAC 可开） | ✅ **完全兼容**<br>高大全版 `9/9 PASS` | 实测 `mtd8` 含 `0xfc0000` 出厂坏块，自动避让坏块一次刷通；首启 DHCP 正常 |
| **2025.03** | `V3.0.6P3N4` / `V3.0.6P3N4` | `rootfs2` (`mtdblock13`)<br>或 `rootfs1` (`mtdblock12`)，因机而异 | `zteOnu` V3（80 端口） | ✅ **完全兼容**<br>高大全版 `9/9 PASS`（2 台） | 首启 DHCP 正常，2.5G 口（`lan1`）5/5 热插拔秒连 |

### 已实机验证的在线升级（ZWRT → 新版 ZWRT）

| 固件版本 | 升级方式 | 验证机器 | 验收状态 |
| :--- | :--- | :--- | :--- |
| [`v2026.12.15-aae414d`](https://github.com/vhu231/ZWRT-G7615AV5/releases/tag/v2026.12.15-aae414d) 高大全版 | 在 `v2026.12.14-acfe6cb` 上执行 `sysupgrade`，**保留配置** | 2 台 2025.03 批次（`192.168.200.1` / `201.1`）+ 安卓 `SO-54C` | ✅ 2/2 台 `zwrt-ppu-selftest --quick` **9/9 PASS**；2.4G+5G 双频并发 `iperf3` + 20 轮秒级重连风暴 `dmesg` 零告警、零 BAID/ZCAM 泄漏 |
| [`v2026.12.14-acfe6cb`](https://github.com/vhu231/ZWRT-G7615AV5/releases/tag/v2026.12.14-acfe6cb) 高大全版 | 在已刷 ZWRT（`r38613-272deb42d7`）上执行 `sysupgrade`，**保留配置** | 2 台 2025.03 批次（`rootfs1` / `rootfs2` 各 1 台） | ✅ 2/2 台 `zwrt-ppu-selftest --quick` **9/9 PASS**；原配置完整保留，NPU 行为审计 / Lumen / automount / autosamba 正常 |

---

## 六、常见问题与进阶用法

- **自定义超管密码**（若某批次不是 `CMCCAdmin / aDm8H%MdA`）：
  ```powershell
  python scripts\flash_g7615av5.py --bind-ip 192.168.1.100 --web-user <账号> --web-pass <密码>
  ```
- **已开启 Telnet（如 `root / Zte521`）直接刷机**：
  ```powershell
  python scripts\flash_g7615av5.py --bind-ip 192.168.1.100 --telnet-user root --telnet-pass Zte521
  ```
- **刷 Lite 版（从光猫）**：
  ```powershell
  .\一键刷机_G7615AV5.bat --edition lite
  ```
  已经是 ZWRT 的机器可以直接在线升级；从别的版本换成 Lite 时不要保留配置：`sysupgrade -n <lite 固件>`。
- **仅备份全分区不刷机**：双击运行 `仅备份全分区_G7615AV5.bat`（默认走免防火墙出站 TCP 高速备份）。
- **仅刷入 BootWeb 恢复台不自动刷固件**：双击运行 `刷入BootWeb恢复台_G7615AV5.bat`（若无需本地备份可加 `--skip-backup` 参数，约 25 秒直进 `http://192.168.1.1/`）。
- **使用旧版传统两阶段 `initramfs` 217 MiB 分区直刷**：在 `一键刷机_G7615AV5.bat` 菜单选 `3`，或运行 `python scripts\flash_g7615av5.py --legacy-initramfs --bind-ip 192.168.1.100`。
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
