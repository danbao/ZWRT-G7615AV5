# Windows 一键刷机与备份指南

本仓库在 Windows 下提供纯 ASCII + CRLF 批处理入口与独立图形化工具，开箱即用。

---

## 一、准备工作

1. 确保本机已安装 **Python 3**（安装时勾选 `Add python.exe to PATH`）以及 Windows 自带 **OpenSSH (`ssh`)**。
2. 直接克隆或下载本仓库 ZIP 到本地目录（例如 `C:\ZWRT-G7615AV5`），仓库已内置：
   - `tools\zteOnu.exe`（支持 2024–2026 `webFac` V3 协议自动开临时 Telnet，已开 `root / Zte521` 自动直连）
   - `tools\bootweb-g7615av5.uImage` / `tools\zx_bootweb_ctl` / `tools\zx_recv.b64`
   - `tools\ZTE-BootWeb刷机工具.exe`（独立 GUI 工具，适合已开 Telnet 后手动刷入 BootWeb）
   - `firmware\` 与 `firmware\lite\` 预编译固件

---

## 二、网卡前置设置（必做前提，批量刷多台只需设置一次）

以**管理员身份**打开 PowerShell，将直连光猫的网卡（示例为 `以太网 2`，请替换为实际网卡名）修改物理 MAC 为 `000729553557`，并**设置静态 IP `192.168.1.100 / 255.255.255.0`**：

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

---

## 三、连接光猫并运行脚本

1. **拔掉光猫光纤**，接通电源，网线直连电脑与光猫 **千兆 LAN2 / LAN3 / LAN4 口**（BootWeb 与内存引导阶段请勿插 `lan1` 2.5G 口）。
2. 等待光猫启动完成，按需求任选一种方式：

### 方式 A（推荐）：一键全自动「备份 + BootWeb + 固件 + 自动验收」

双击运行根目录的 **`一键刷机_G7615AV5.bat`**，直接按回车选择默认模式 **`[1]`**（期间切勿断电或拔网线）：
1. 自动调用 V3 版 `zteOnu.exe` 开 Telnet（默认超密 `CMCCAdmin / aDm8H%MdA`，若已开 `root / Zte521` 或处于 BootWeb 则自动接管）；
2. **阶段 0**：通过出站 TCP（免 Windows 防火墙拦截）分块备份 `mtd1`~`mtd11` 到 `backups\G7615AV5_<SN>_<MAC>_<时间戳>\`，CRC32 + SHA-256 双向校验；
3. **阶段 1**：校验原厂 `kernel1` 后将 BootWeb 写入空闲 `mtd6 (middle)`，重启进入恢复台；
4. **阶段 2**：直连 BootWeb HTTP API（自动绕过 Windows 系统代理），首次自动重建 185 MiB 统一 UBI 并刷入固件；
5. **阶段 3**：等待 ZWRT 上线，核验机型、`zte-boot status`、`/overlay` 空间与 `zwrt-ppu-selftest --quick`。

### 方式 B：先刷入 BootWeb 恢复台，再在浏览器手动选包刷机

- 双击 **`刷入BootWeb恢复台_G7615AV5.bat`**（或手动开 Telnet 后运行 `tools\ZTE-BootWeb刷机工具.exe` 点击「一键刷入 BootWeb 引导」）。
- 约 20~25 秒后浏览器打开 `http://192.168.1.1/`：
  1. **首次刷机必做**：点击 **「重建 UBI」** 并确认（约 5~10 秒）；
  2. 选择 `firmware\zwrt-zte-zx279133-zte_g7615av5-squashfs-sysupgrade.bin`（或 Lite 版），点击 **「上传并刷入固件」**；
  3. 完成后点击 **「立即重启设备」**，等待约 55~65 秒进入 ZWRT。

### 常用命令行变体

```powershell
# 刷 Lite 版（FTTR 从光猫）
.\一键刷机_G7615AV5.bat --edition lite

# 仅全分区备份不刷机
.\仅备份全分区_G7615AV5.bat

# 自定义原厂超密
python scripts\flash_g7615av5.py --bind-ip 192.168.1.100 --web-user <账号> --web-pass <密码>

# 已知 Telnet 凭据直接刷机
python scripts\flash_g7615av5.py --bind-ip 192.168.1.100 --telnet-user root --telnet-pass Zte521

# 仅安装 BootWeb 且跳过本地备份（约 25 秒直进恢复台）
.\刷入BootWeb恢复台_G7615AV5.bat --skip-backup

# 传统两阶段 initramfs 217 MiB 布局直刷
python scripts\flash_g7615av5.py --legacy-initramfs --bind-ip 192.168.1.100
```

---

## 四、刷完恢复网卡

刷机完成后浏览器访问 **`http://192.168.1.1`**（用户名 `root`，默认无密码）。全部机器刷完后，可恢复网卡原 MAC 与 DHCP：

```powershell
Remove-NetAdapterAdvancedProperty -Name "以太网 2" -RegistryKeyword "NetworkAddress"
Restart-NetAdapter -Name "以太网 2"
netsh interface ip set address "以太网 2" dhcp
```

## 五、Windows 常见问题

- **双击 `.bat` 满屏乱码 + 「'xxx' 不是内部或外部命令」**：中文 Windows 下 `cmd.exe` 按 GBK/936 解析 `.bat`，若用编辑器把 `.bat` 改成了 UTF-8 中文或 LF 换行会解析错乱。请确保保留仓库原版纯 ASCII + CRLF 的 `.bat` 文件（由 `.gitattributes` 强制约束）。
