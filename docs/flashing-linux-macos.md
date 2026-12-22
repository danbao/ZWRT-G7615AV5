# Linux / macOS 与远程跳板机刷机指南

本文档覆盖在 **Linux**、**macOS** 本机直连以及 **无头 Linux / 树莓派（ARM64）跳板机** 上为 **ZTE ZXHN G7615AV5** 执行全分区备份与刷入 ZWRT 的完整流程。

---

## 一、准备工作与环境依赖

1. **宿主机依赖**：
   - `python3`（3.9+）与 OpenSSH 客户端（`ssh`）
   - 若原厂光猫尚未开启 Telnet，需要 `git` 和 `go` 编译支持 V3/2026 协议的 `zteOnu`
2. **光猫接线与前提**：
   - **拔掉光猫光纤**，接通电源，等待启动完成（约 60~90 秒）。
   - 用网线直连电脑（或跳板机）与光猫的千兆 **`LAN2` / `LAN3` / `LAN4`** 口。
   - > ⚠️ **重要**：进入 `BootWeb` 恢复台或 `initramfs` 阶段时插 `LAN1`（2.5G 口）可能出现链路闪断，刷机全程请使用 **`LAN2` / `LAN3` / `LAN4`**。

---

## 二、编译 `zteOnu`（支持 V3/2026 协议）

### 为什么不能直接用 `zteOnu v0.1.3` 预编译包？
实测 2024–2026 批次的中国移动 G7615AV5 使用新版 `webFac` V3 协议。上游 `Septrum101/zteOnu` 的 `v0.1.3` Release（2026-08）尚未合入 V3/2026 补丁，直接运行会在第 2 步报错退出：

```text
step [0] reset factory: ok
step [1] request factory mode: ok
step [2] send sq: [00:07:29:55:35:57] factory flow failed: unknown error
```

仓库提供了 [`scripts/build_zteonu.sh`](../scripts/build_zteonu.sh)，默认检出包含 `sendInfoV3` 支持的提交 `84ff7b43` 并静态编译（`CGO_ENABLED=0`），还会自动校验 `sendInfoV3` 符号是否存在：

```bash
# 为当前本机 OS/CPU 架构编译（输出到 tools/zteOnu-<os>-<arch>）
./scripts/build_zteonu.sh

# 交叉编译示例：在 macOS 或 x86_64 Linux 上为 ARM64 树莓派编译
./scripts/build_zteonu.sh --os linux --arch arm64

# 交叉编译示例：为 x86_64 Linux 编译
./scripts/build_zteonu.sh --os linux --arch amd64
```

> [`scripts/backup_all_mtd.py`](../scripts/backup_all_mtd.py) 与 [`scripts/flash_g7615av5.py`](../scripts/flash_g7615av5.py) 会按 `tools/zteOnu-<os>-<arch>` → `tools/zteOnu` → `$PATH` 自动查找二进制，无需手工指定 `--zteonu`。

---

## 三、直连网口配置（静态 IP + 克隆 MAC）

中兴 `webFac` V3 开 Telnet 会校验请求方 MAC（默认要求 `00:07:29:55:35:57`），且刷机中途光猫在原厂系统、ZWRT 内存系统（或 BootWeb 恢复台）与正式系统间切换时**不提供 DHCP 服务**，因此必须在刷机前配置静态 IP `192.168.1.100/24`。

仓库提供 [`scripts/setup_net_unix.sh`](../scripts/setup_net_unix.sh)（**默认处于 `--dry-run` 只打印不修改**）：

### 1. 预览并应用配置

```bash
# 先预览将要执行的命令（把 eth0 / en0 换成你直连光猫的真实网卡名）
./scripts/setup_net_unix.sh --iface eth0 --dry-run

# 确认无误后执行应用
./scripts/setup_net_unix.sh --iface eth0 --apply
```

- **Linux（NetworkManager / `nmcli`）**：会自动设置克隆 MAC `00:07:29:55:35:57`、静态 IP `192.168.1.100/24`，并**强制开启 `ipv4.never-default yes` 与 `ipv4.ignore-auto-dns yes`**。这样在双网卡机器（例如通过 Wi-Fi 管理 SSH 的树莓派）上不会抢占默认路由或导致 SSH 断连。
- **macOS**：通过 `networksetup -setmanual` 配置静态 IP（省略网关以保留主网默认路由），并尝试使用 `ifconfig <iface> ether 00:07:29:55:35:57`。
  > **macOS 外接 USB-C 网卡提示**：部分 USB-C/Thunderbolt 有线网卡在 macOS 上不支持通过 `ifconfig ... ether` 修改 MAC，或系统会忽略修改。如遇到改 MAC 失败，可使用一台 Linux/树莓派跳板机完成开 Telnet 与刷机，或在光猫已预先开启 `root / Zte521` Telnet 后加 `--no-mac` 参数直连。

### 2. 验证连通性

```bash
# Linux
ip -brief link show dev eth0
ip -brief addr show dev eth0
ping -I eth0 -c 2 192.168.1.1

# macOS
ifconfig en0 | grep -E "ether|inet "
ping -c 2 192.168.1.1
```

---

## 四、执行备份与刷机

统一入口脚本为 [`scripts/flash_unix.sh`](../scripts/flash_unix.sh)（会自动使用 `python3 -u` 并将输出保存至当前目录的 `flash_<时间戳>.log`）。

> **命令行模式提示**：使用 `--menu` 交互菜单时默认回车选模式 `[3]`（传统两阶段直刷）；不带 `--menu` 直接传参时脚本默认仍走实验性 BootWeb，因此推荐显式加上 `--legacy-initramfs`。

### 模式 1（推荐，默认）：传统两阶段 `initramfs` 直刷（217 MiB UBI 布局）

```bash
# Full 版（高大全，主光猫/主力路由）
./scripts/flash_unix.sh --auto-build-zteonu --legacy-initramfs --bind-ip 192.168.1.100

# Lite 版（FTTR 从光猫）
./scripts/flash_unix.sh --auto-build-zteonu --legacy-initramfs --edition lite --bind-ip 192.168.1.100
```

脚本自动完成以下闭环（**切勿断电或拔网线**）：
1. 调用 `zteOnu` 通过 80 端口（默认超密 `CMCCAdmin / aDm8H%MdA`）开启临时 Telnet（已开 `root / Zte521` 自动直连）；
2. **Stage 0**：分块导出 `mtd1`~`mtd11` 全分区至 `backups/G7615AV5_<SN>_<MAC>_<时间戳>/` 并双向校验 CRC32 + SHA-256（**请妥善保存备份，作为回原厂唯一依据**）；
3. **Stage 1**：将 `initramfs.itb` 写入原厂空闲 kernel 槽（自动避让坏块并回读校验），改写 U-Boot 启动参数进入 ZWRT 内存系统；
4. **Stage 2**：通过 SSH `ubiformat` 出 217 MiB UBI 并执行 `sysupgrade -n` 刷入所选固件；
5. **Stage 3**：等待 ZWRT 上线并验证机型与 `zwrt-ppu-selftest --quick`（期望 `PASS=9 FAIL=0`）。

### 模式 2：仅全分区备份（不改写 Flash）

```bash
./scripts/flash_unix.sh --backup-only --auto-build-zteonu --bind-ip 192.168.1.100
```

### 模式 3（实验性）：BootWeb 全自动刷机（185 MiB 统一 UBI）

> ⚠️ BootWeb 目前为实验性：已发布 `bootweb-g7615av5.uImage` 的按键入口不可用（只能通过 SSH `zte-boot bootweb && reboot` 进入），且 BootWeb 布局尚未做过完整台架验收，详见 [docs/bootweb-and-recovery.md](bootweb-and-recovery.md)。

```bash
./scripts/flash_unix.sh --auto-build-zteonu --bind-ip 192.168.1.100
```

### 模式 4（实验性）：仅安装 BootWeb 网页恢复台

```bash
./scripts/flash_unix.sh --auto-build-zteonu --bootweb-only --bind-ip 192.168.1.100
```

> 在无桌面环境的 Linux（`DISPLAY` 与 `WAYLAND_DISPLAY` 均为空）上，`flash_g7615av5.py` 会自动跳过打开浏览器，可在本机使用 SSH 端口转发访问恢复台：
> ```bash
> ssh -L 8080:192.168.1.1:80 <user>@<jump-host>
> # 然后在本地浏览器访问 http://127.0.0.1:8080/
> ```

### 常见可选参数

- 非默认原厂超密：`--web-user <账号> --web-pass <密码>`
- 已知 Telnet 凭据直接跳过 `zteOnu`（如 2026 批次经串口/其他工具开 Telnet 后）：`--telnet-user root --telnet-pass Zte521`
- Stage 1 成功但 Stage 2 中断时续刷（**切勿重跑 Stage 1**）：`--stage2-only --bind-ip 192.168.1.100`
- **BOOT 版本检查**：写 U-Boot 启动参数前（模式 `[1]`/`[2]`/`[3]` 都会），脚本会从备份的 `mtd1_u-boot.bin` 读取 BOOT 版本并打印。目前仅在 `V3.0.6P1N6` 上实测过；其他版本或读不到版本（如使用了 `--skip-backup`）时需输入 `yes` 确认。无人值守运行可加 `--allow-unverified-boot` 跳过确认。
- **BootWeb 超时诊断**：刷入 BootWeb 后若 75 秒内未上线，脚本会继续探测约 2 分钟；若 `http://192.168.1.1/` 出现原厂登录页会提示「BootWeb 没接管，原厂已启动」，始终失联时列出网口、`ping`、`arp` 与指示灯排查清单（不再直接抛出堆栈）。

---

## 五、远程无头 Linux / 树莓派跳板机实操流程

如果你的主力电脑是 macOS/笔记本（或缺少兼容改 MAC 的有线网卡），最稳妥的方式是用一台带千兆网口的 Linux 设备（如树莓派）作为刷机主机，通过 Wi-Fi/主网 SSH 管理跳板机，有线口 `eth0` 直连光猫 `LAN3`：

```bash
# 1. 在开发机交叉编译 linux/arm64 版 zteOnu（如跳板机本身是 x86_64 则改为 --arch amd64）
./scripts/build_zteonu.sh --os linux --arch arm64

# 2. 同步脚本、固件与工具到跳板机（建议只同步必要目录）
ssh <user>@<jump-host> 'mkdir -p ~/zwrt-g7615av5/tools'
rsync -avz scripts firmware ~/zwrt-g7615av5/ \
  <user>@<jump-host>:~/zwrt-g7615av5/
rsync -avz tools/mtd_flash_aarch64 tools/bootweb-g7615av5.uImage \
  tools/zx_bootweb_ctl tools/zx_recv.b64 tools/zteOnu-linux-arm64 \
  <user>@<jump-host>:~/zwrt-g7615av5/tools/

# 3. 登录跳板机配置 eth0（注意保留 Wi-Fi/管理网默认路由）并执行推荐模式刷机
ssh <user>@<jump-host>
cd ~/zwrt-g7615av5
./scripts/setup_net_unix.sh --iface eth0 --apply
./scripts/flash_unix.sh --legacy-initramfs --bind-ip 192.168.1.100

# 4. 刷完后从开发机将全分区原厂备份拉回本地并校验 SHA-256（backups/ 已在 .gitignore 中忽略）
mkdir -p backups
rsync -avz --exclude='flash_staging' <user>@<jump-host>:~/zwrt-g7615av5/backups/ ./backups/
cd backups/G7615AV5_* && shasum -a 256 -c SHA256SUMS.txt
```

---

## 六、刷后网卡恢复

全部刷完且不再需要固定 `192.168.1.100` 时，恢复原网卡 MAC 与 DHCP：

```bash
# 先预览，再执行恢复
./scripts/setup_net_unix.sh --iface eth0 --restore --dry-run
./scripts/setup_net_unix.sh --iface eth0 --restore --apply
```

下一步可前往 [刷后配置、光猫迁移与排障](post-flash-migration.md) 完成 SSH 公钥、Wi-Fi 加密、宽带拨号/桥接迁移。
