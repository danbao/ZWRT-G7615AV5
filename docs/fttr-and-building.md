# FTTR 主从组网与源码复现编译

## 一、FTTR 主从组网

### 1. 接线与组网入网（`zmesh`，支持光纤分光、多级菊花链、有线 ETH 与可选无线回程）
1. 主光猫刷 **Full**，从节点刷 **Lite**。Full 首次开机默认打开 FTTR mini-OLT 与 `zmesh` 控制器（`80-zwrt-zmesh-edition`），`zmeshd` 按频段接管主光猫的 2.4G / 5G Wi-Fi（密码不变，双频合一默认关），从节点入网后自动同步。不想要 Mesh 时在 LuCI「Mesh 网络」关闭即可（关闭后 `zmeshd` 仅保留原厂从光猫 RoomPON 管理）。
2. **光纤接入（自动入网）**：从主光猫（或开启级联的前一级从光猫）的 **FTTR 口**接到从光猫的 **PON 口**。Lite 识别到主光猫后自动把 `pon` 加入 `br-lan`、开启 NPU 无标签硬件转发、关闭本机 DHCP 并自动加入 `zmesh` 同步 Wi-Fi。
3. **网线接入（需主光猫准入）**：用网线将主路由 LAN 口接到 Lite 任意以太网口（`lan1`–`lan4`）。Lite 会自动关闭本机 DHCP（`zmesh.global.wired_lan_auto=1`）并向主光猫请求入网；与旧版“插网线即自动同步”不同，`zmesh` 启用了入网门控，需要在主光猫 LuCI 的 Mesh 页面点 **「允许加入」** 或打开配对窗口后才会下发 Wi-Fi 配置。
4. **无线回程（可选，默认关闭）**：可在主光猫 Mesh 设置中开启；光纤或网线断开后已入网的从机自动切至 5G 无线回程（最高 80 MHz，走 CPU 转发），线路恢复后自动切回。

| 从节点（Lite）状态 | 行为 |
| :--- | :--- |
| 刷完或恢复出厂，未接主节点 | 独立路由：`192.168.1.1`，自带 DHCP 服务器，`zmesh-agent` 待命监听 |
| 光纤接 ZWRT 主光猫（或开启级联的中继从光猫） | `zte-pond` 热插拔 + `zmesh-agent` 自动入网，`pon` 并入 `br-lan`、开 NPU 硬件转发并同步双频 Wi-Fi（默认不开启级联） |
| 网线（ETH）接 ZWRT 主路由 | 自动关闭本机 DHCP 并等待准入，主光猫点「允许加入」或开启配对窗口后同步 Wi-Fi |
| 更换主光猫 | 约 3 分钟未收到旧控制器消息后自动重新搜索并改用新主光猫配置 |
| 显式解绑或长按 Reset 恢复出厂 | 解绑后改用默认 Wi-Fi 名称（加密和密钥不变），不再广播主光猫同名 Wi-Fi；长按 Reset 恢复独立路由状态 |

- 断纤时拿不到 DHCP 地址，可用预留的 `169.254.x.x` 应急地址访问；`lan` 网桥开了 VLAN 过滤时不会自动加入，日志里会说明。
- **原厂中兴从光猫（如 G1615）**：RoomPON 已并入 `zmeshd` / `luci-app-zmesh`（页面在「Mesh 网络 → 原厂从光猫」），不再有独立的 `zte-roompond` 服务与 `zte.roompon` ubus 对象。

> ⚠️ **`v2026.12.19-0f16238734` 及更早的 Lite 版（含 `zte-fttr-slave`）升级到新版时，必须不保留配置**（LuCI 升级时取消勾选「保留配置」，或 `sysupgrade -n`），新版不迁移这些旧版 Lite 的配置。从 `v2026.12.21-86eb748cca` 或更早版本升级也建议不保留配置并先升 Lite 再升主光猫。

### 2. 光衰
两台直接用短光纤对接时光太强：实测从光猫收光约 `-6 dBm`，超过 GPON B+ 的过载上限 `-8 dBm`。建议每跳主从之间总衰减 **13～15 dB**（1:8 分光器，或加 10 dB 固定衰减器，使收光落在 `-13 ~ -20 dBm` 最佳区间）。从光猫的收发光可在主光猫 Mesh 拓扑 / 节点卡片、FTTR 概览页与 `ubus call zte.fttr status` 中查看（已自动隐藏无效的 `-40 dBm` 占位值），偏强或弱光时给出分级提示。

### 3. 当前版本（`v2026.12.24-77b61fe908`）与上游同步说明
本仓库当前固件 **`v2026.12.24-77b61fe908`** 直接基于 **[vhu231/ZWRT-Mod](https://github.com/vhu231/ZWRT-Mod)** `next@77b61fe908` 构建，已合入上游 `fxfall/ZWRT@c8f9570536`（Linux `7.3.10`）：
- **Mesh 全面切换至 `zmesh`**：`zte-meshd` / `luci-app-zte-mesh` 替换为 `zmeshd` / `zmesh-agent` / `luci-app-zmesh`，原厂中兴从光猫 RoomPON 管理并入 `zmeshd`（页面迁至「Mesh 网络 → 原厂从光猫」）；支持光纤/网线入网（网线节点需主光猫界面点「允许加入」或打开配对窗口）、主光猫下发/展示从光猫射频参数、可选无线回程（默认关）、从机客户端上报与按频段下发。
- **核心新增与修复**：合入上游硬件 SQM v6.1、上网审计 `zte-audit` 重写、Prism v3.0、有线/PON 分段卸载（SG/GSO）、IPTV 双 VLAN 支持、G1615 从光猫组播单播化转发、ZX279201 `ffffffff` 兼容与原厂接收配置默认化、静态 DBA 卡死自愈、Wi-Fi 硬件重排卡死约 4 秒自恢复与 SER 约 1 秒恢复、OLT 重启后卡配置自重注册、首次开机调优仅执行一次，以及 `middle` 分区恢复只读。
- **历史版本更新日志、实机验收与已知风险**：完整明细自 `v2026.12.23` 起统一维护于 [`changelog/`](../changelog/README.md)（最新版：[`changelog/v2026.12.24-77b61fe908.md`](../changelog/v2026.12.24-77b61fe908.md)）。

> ⚠️ **升级提醒**：从 `v2026.12.21-86eb748cca` 或更早版本升级时，请**先逐台升级全部 Lite 从光猫，再升级主光猫**，并**建议取消勾选保留配置（`sysupgrade -n`）**后重新设置（`v2026.12.19-0f16238734` 及更早的 Lite 必须不保留配置）。

### 4. 关键已知问题速览（完整清单见最新 `changelog`）
- **客户端隔离仅限同设备同 SSID**：`isolate 1` 不隔离 2.4G 与 5G 之间、也不隔离主从光猫之间的客户端。
- **关闭 Wi-Fi 硬件转发（WOE）的设置升级后需重新配置**：`/etc/modules.d/mt7915e` 不在保留配置范围内，升级后 WOE 会恢复开启。
- **`middle` 分区自 `v2026.12.23-5c435e79eb` 起恢复只读**：`zte-boot bootweb` 仅在 `v2026.12.23-5320e025e0` 及更早固件有效。
- **SQM v6.1 / `lan1` 作 WAN 注意事项**：SQM 默认关闭；开启 SQM 时单 TCP 连接受新丢包限速机制影响可能略低于设定上限；`lan1` 作 WAN 且开启 FTTR 主光猫时不建议开 SQM。
- **2.4G / 扫描丢包 / 激光重锁**：从光猫 Wi-Fi 终端扫描期间 UDP 流可能丢 4% 左右（`zte_woe_ps_flush` 调试开关在 `v2026.12.24-f5ac04dff9` 已移除）；首次上线十几秒内主光猫可能因误码重锁 1–2 次后稳定；`zte-fttrd` 一小时内崩溃超 5 次不再拉起，需重启服务或主光猫。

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

> 可用环境变量：`ZWRT_SRC`（使用本地源码树）、`BUILD_DIR`、`BUILD_USER`、`JOBS`、`SKIP_DEPS=1`，以及 Honk 配方专属的 `HONK_GIT_TAG`（默认 `v0.1.0-beta.8`）、`HONK_VERSION`（默认 `0.1.0_beta8`）、`HONK_PREBUILT`（默认 `1` 使用官方 musl 预编译包）、`HONK_PREBUILT_VARIANT`（默认 `stock-full` 系统分配器，压低 512 MiB 光猫 RSS 峰值；追求更高吞吐可设为 `full` 使用 `jemalloc`）、`TAILSCALE_PREBUILT`、`TAILSCALE_VERSION`、`VANTAGE_REF`、`HONK_PKGS_SRC`、`HONK_SRC_LOCAL`、`VANTAGE_SRC`（详见 [`scripts/wsl_build_common.sh`](../scripts/wsl_build_common.sh)）。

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
