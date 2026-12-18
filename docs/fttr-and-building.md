# FTTR 主从组网与源码复现编译

## 一、FTTR 主从组网

### 1. 接线与零配置自动入网（支持光纤分光、多级菊花链与有线 ETH 接入）
1. 主光猫刷 **Full**（若需全屋统一 Wi-Fi，在主光猫 LuCI「无线与组网」开启一次 Mesh 并设置主 Wi-Fi 名称与密码），从节点刷 **Lite**。
2. **光纤接入**：从主光猫（或前一级从光猫）的 **FTTR 口**接到从光猫的 **PON 口**（支持分光器星型与多级菊花链，Lite 默认同时开启本机下行 FTTR 光口）；**网线接入**：直接用网线将主路由 LAN 口接到 Lite 任意以太网口（`lan1`–`lan4`）。
3. **Lite 侧零配置即插即用（默认关闭无线回程 `backhaul_mode=wired`）**：
   - **光纤 FTTR 接入**：识别到主光猫后自动把 `pon` 加入 `br-lan`、开 STP 且光纤优先、开 NPU 无标签硬件转发（`l2br_gpon_untagged=Y`）、关本机 DHCP 并改 DHCP 客户端（保留 `169.254.x.x` 应急地址）；随后免按 WPS 约 **3.4 秒**自动加入主光猫 Mesh 并同步 Wi-Fi。
   - **有线 ETH 接入**：Lite 默认以 `role=agent` + `onboard_state=unconfigured` + `backhaul_mode=wired` 监听有线口，网线探测到主路由后约 **3–8 秒**自动关闭本机 DHCP、切换 LAN 为 DHCP 客户端、完成 DH-1536 加密配对并同步 Wi-Fi（未探测到主节点前保持 `192.168.1.1` 独立路由）。

| 从节点（Lite）状态 | 行为 |
| :--- | :--- |
| 刷完或恢复出厂，未接主节点 | 普通独立路由：`192.168.1.1`，自带 DHCP 服务器，`zte-meshd` 处于仅监听有线口待命态（默认关闭无线回程） |
| 光纤接 ZWRT 主光猫（或级联中继从光猫） | 自动切为从光猫桥接并开 NPU 硬件转发；若主光猫已开 Mesh，随后约 3.4 秒免按键自动加入 Mesh 并同步 Wi-Fi |
| 网线（ETH）接 ZWRT 主路由 | 自动探测主路由、关闭本机 DHCP、LAN 改 DHCP 取址并免按键自动加入 Mesh 同步 Wi-Fi（无线回程保持关闭） |
| 光纤 / 网线断开 | 保持子节点与 Mesh 设置，不会自己变回路由；接回后自动恢复 |
| PON 口改接运营商或其他 OLT（或关闭从光猫模式） | 自动恢复加入前的网络、DHCP 与 Mesh 配置 |
| 长按 Reset 恢复出厂 | 回到第一行，再接上主节点会重新自动加入 |

- 断纤时拿不到 DHCP 地址，可以用固定的备用地址登录：`zte-fttr-slave status` 或 LuCI「PON 光口接入」状态卡片会显示 `169.254.x.x`（电脑设成自动获取即可访问）。
- 手动开关：LuCI「PON 光口接入 → 参数配置」中的「FTTR 从光猫模式」「FTTR 从光猫硬件转发」「FTTR 从光猫自动加入 Mesh」，或命令 `zte-fttr-slave enable` / `zte-fttr-slave disable`。Full 版也可手动打开当作从光猫使用。
- `lan` 网桥开了 VLAN 过滤时不会自动加入，日志里会说明。

### 2. 光衰要求
两台直接用短光纤对接时光太强：实测从光猫收光约 `-6 dBm`，超过 GPON B+ 的过载上限 `-8 dBm`。建议每跳主从之间总衰减 **13～15 dB**（1:8 分光器，或加 10 dB 固定衰减器，使收光落在 `-13 ~ -20 dBm` 最佳区间）。从光猫的收发光可在主光猫 Mesh 拓扑 / 节点卡片、FTTR 概览页与 `ubus call zte.fttr status` 中查看，偏强或弱光时给出分级提示。

### 3. ZWRT-Mod 与上游 `fxfall/ZWRT` 的区别及上游 PR 进度
本仓库固件基于 **[vhu231/ZWRT-Mod](https://github.com/vhu231/ZWRT-Mod)** `next` 分支（已同步上游 `fxfall/ZWRT@665d5841a3`）构建，不再另外打补丁：

| 差异项 | 上游 `fxfall/ZWRT` | `ZWRT-Mod` / `ZWRT-G7615AV5` | 对应上游 PR |
| :--- | :--- | :--- | :--- |
| **FTTR mini-OLT & 误码相位自愈** | 基础 mini-OLT 框架，上行异常测距相位需手动重拔光纤 | 2 倍过采样、完整测距/OMCI 闭环 + `zte-fttrd r16` 持续 `URX_BIP_ERR` 监控与自动 `zx201_relock()` 6 秒自愈 | [#304](https://github.com/fxfall/ZWRT/pull/304) |
| **FTTR / ETH 从节点自动入网 + 自动入 Mesh** | 需手工桥接与手工按 WPS 配对 Mesh | `zte-fttr-slave` 零配置自动桥接 LAN，且 Lite 默认开启有线/光纤自动探测入 Mesh（ETH 与 FTTR 均免按键配对，`backhaul_mode=wired`） | [#309](https://github.com/fxfall/ZWRT/pull/309)、[#317](https://github.com/fxfall/ZWRT/pull/317) |
| **NPU 硬件加速与稳定性加固** | FTTR 伴随光口上行/从光猫桥接/组播未走 NPU；2.5G 上联限速与若干边界未加固 | 从光猫 + 主光猫二层/NAT/组播全 NPU 硬件转发（带 3 分钟异常重启保护 `held`）；`pon` STP/`BR_ISOLATED` 防环、单终端漫游免全局 `topology_reset()` 等 | [#307](https://github.com/fxfall/ZWRT/pull/307)、[#308](https://github.com/fxfall/ZWRT/pull/308) |
| **Mesh/FTTR 节点合并与 LuCI 修订** | 从光猫在 Mesh 中重复显示两次；子节点模式强迫填密码；`lan_pool` 混入 `fttr0` | 按 GPON SN 自动合并 FTTR+Mesh 节点并展示真实多跳菊花链树；子节点免密码；`lan_pool` 排除 `fttr*`/`mini-olt`；全面修订遥测与汉化 | [#306](https://github.com/fxfall/ZWRT/pull/306)、[#315](https://github.com/fxfall/ZWRT/pull/315)、[#317](https://github.com/fxfall/ZWRT/pull/317) |
| **Full 冷启 Wi-Fi 60s EEPROM 修复** | Full 固件冷启偶尔出现 60s EEPROM 超时 | `zte-wlan-caldata r3` 提前至 `preinit` 准备校准，冷启 18–21s 零超时；移除 `autosamba` 30s 死等 | Mod 专属（[#10](https://github.com/vhu231/ZWRT-G7615AV5/issues/10)） |
| **PON 同口 ONU 统计 & OLT 校时** | 无 | 被动记录同 PON 口注册过的 ONU 列表 + 注册时从 OLT 自动校时（`olt_time=1`） | Mod 专属 |

### 4. 实测记录与已知限制（三台 G7615AV5 菊花链）
- **三机两跳菊花链硬件转发（主光猫 Full → 从光猫 1 Lite 中继 → 从光猫 2 Lite 叶子）**：3 台全部 `zwrt-ppu-selftest` `9/9 PASS`，两跳下行 `958 Mbit/s`（CPU 空闲 96%）；异常测距相位 `zte-fttrd` 6 秒自动重锁自愈后，1 跳上行 `931 Mbit/s`、2 跳上行 `928 Mbit/s`（0 重传、0 BIP 误码）。
- **零配置自动加入 LAN + 自动加入 Mesh**：清空从光猫 2 配置后仅重启 `zte-fttr-slave`，3.4 秒穿透 2 跳光路自动完成 `onboard_state=bound`、同步 `mesh_token` 与 Wi-Fi，主光猫精确显示 `online_nodes=3`。
- **已知限制**：
  - 「双频合一」开启后在同一台设备 2.4G/5G 间的 802.11r 切换尚未在新版重新压测，默认关闭（`smart_connect=0`、`backhaul_mode=wired`），可在 Mesh 页面按需开启。
  - 组播走 NPU 硬件复制需在 `br-lan` 开启 IGMP snooping（默认未开时由 CPU 转发）；运营商 IPTV 组播 VLAN 与原厂从光猫混接尚未实测。
  - 主光猫硬件转发的 3 分钟重启保护（`held`）仅对异常硬复位生效，打开后可在 LuCI「FTTR 全光组网 → 从光猫准入与业务」重新保存恢复。
  - FTTR 开启且 2.5G 口协商在 10M/100M 时不做上联限速，大流量下可能有少量重传。

---

## 二、在 Linux / WSL 从源码复现编译

与 GitHub Actions 同一套构建流程，支持原生 Linux（Debian / Ubuntu）以及 Windows WSL（请预留 50 GiB 以上磁盘空间；编译 `Honk` 精简加固版时会自动准备 Rust 与 `bpf-linker`）：

| 配方脚本 | 输出位置 | 定位与主要组件差异 |
| :--- | :--- | :--- |
| `scripts/wsl_build_g7615av5_full.sh` | `firmware/` | **Full 高大全版**（FTTR 主光猫；含 Prism / FlowProxy / Lumen / Samba4 / vsftpd / UPnP / OpenVPN / DDNS / WOL / FileTransfer / WinBox + Argon） |
| `scripts/wsl_build_g7615av5_honk.sh` | `firmware/honk/` | **Honk 精简加固版**（FTTR 主光猫低攻击面配方；开启内核内建 BTF，内置 `honk` + `doona`、`Tailscale`、`Vantage` 主题/仪表盘 + `Argon`，保留 IPTV / Diskman（关 Btrfs）/ `vlmcsd` / BBR / HTTPS LuCI / 运维 CLI；剔除 Samba4 / vsftpd / CIFS / UPnP / OpenVPN / Prism / FlowProxy / Lumen / FileTransfer / WinBox / DDNS / WOL / Ramfree / `zte-audit`） |
| `scripts/wsl_build_g7615av5_lite.sh` | `firmware/lite/` | **Lite 版**（FTTR 从光猫 / 极简纯路由；仅核心转发、基础运维与默认主题） |
| `scripts/wsl_build_g7615av5.sh` | `firmware/` | **传统两阶段过渡 `initramfs.itb`** |

```bash
# Linux 原生（以 root 安装依赖，内部自动切换普通用户编译）
sudo bash scripts/wsl_build_g7615av5_full.sh   # 高大全版 / 主光猫（无 iStore，含 BootWeb 支持）→ firmware/
sudo bash scripts/wsl_build_g7615av5_honk.sh   # Honk 精简加固版 / 主光猫（内建 BTF + honk + Tailscale + Vantage）→ firmware/honk/
sudo bash scripts/wsl_build_g7615av5_lite.sh   # Lite 版 / 从光猫                                                → firmware/lite/
sudo bash scripts/wsl_build_g7615av5.sh        # 传统过渡 initramfs.itb                                         → firmware/
```

Windows PowerShell 下通过 WSL 调用：
```powershell
wsl -u root -- bash scripts/wsl_build_g7615av5_full.sh
wsl -u root -- bash scripts/wsl_build_g7615av5_honk.sh
wsl -u root -- bash scripts/wsl_build_g7615av5_lite.sh
wsl -u root -- bash scripts/wsl_build_g7615av5.sh
```

也可以在 GitHub Actions 手动触发 **`Build ZWRT G7615AV5 (Honk Hardened)`** 工作流（[`build-zwrt-g7615av5-honk.yml`](../.github/workflows/build-zwrt-g7615av5-honk.yml)）在云端构建。

> 可用环境变量：`ZWRT_SRC`（使用本地源码树）、`BUILD_DIR`、`BUILD_USER`、`JOBS`、`SKIP_DEPS=1`，以及 Honk 配方专属的 `HONK_GIT_TAG`、`HONK_VERSION`、`VANTAGE_REF`、`HONK_PKGS_SRC`、`HONK_SRC_LOCAL`、`VANTAGE_SRC`（详见 [`scripts/wsl_build_common.sh`](../scripts/wsl_build_common.sh)）。

---

## 三、`honk` + `Tailscale` 精简加固版部署与排查要点

1. **建议全新配置刷入并核验攻击面**：
   - 从 Full 切换到 Honk 精简加固版时，建议在 LuCI「系统 → 备份/升级」**取消勾选保留配置**（避免原 `prism` / `flowproxy` / `samba4` / `openvpn` 等残留 UCI 与防火墙规则干扰），随后按 [刷后配置、光猫迁移与排障](post-flash-migration.md) 恢复宽带参数。
   - 刷入启动后可通过 SSH 验证内核 BTF 与监听端口收敛情况：
     ```sh
     ls -lh /sys/kernel/btf/vmlinux
     ss -tulnp
     ```
2. **启用 `honk` 与访问内置 `doona` 面板**：
   - 为避免未配置代理节点前阻断常规上网，首次刷机后 `honk.config.enabled` 默认为 `0`。
   - 先编辑 `/etc/honk/config.dae`（确认 `lan_interface` 包含 `br-lan` 且保留 `pname(dnsmasq) -> direct(must)` 防环路规则），然后在 LuCI「服务 → honk」启用开机自启，或执行：
     ```sh
     uci set honk.config.enabled='1'
     uci commit honk
     /etc/init.d/honk start
     ```
   - 默认保持上游配置，在 LAN 内通过浏览器访问 `http://<路由器LAN-IP>:9527/` 打开 `doona` 面板（需使用 IP 地址，不能使用主机名；WAN 侧由 `fw4` 默认阻断）。
3. **与 `Tailscale` 共存**：
   - `Tailscale` 通过 ZWRT 的 `kmod-npu-tun` 运行，Vantage 仪表盘内置只读 `Tailscale` 磁贴展示节点与子网状态。
   - 建议在 `honk` 规则中为 `tailscaled` 进程与 `100.64.0.0/10` 网段显式保留直连（例如 `pname(tailscaled) -> direct(must)` 与 `dip(100.64.0.0/10) -> direct`），防止 Tailscale 控制面或组网流量被透明代理劫持。
4. **与 ZTE NPU 硬件流表卸载（`kmod-zte-fnoffload`）交互**：
   - 已被 NPU 硬件流表接管的连接会绕过 Linux TC eBPF 钩子；若发现部分分流规则未命中或流量统计缺失，请在 LuCI「网络 → 防火墙」检查硬件流表卸载开关并结合实测按需调整。
