# FTTR 主从组网与源码复现编译

## 一、FTTR 主从组网

### 1. 接线与零配置自动入网（支持光纤分光、多级菊花链与有线 ETH 接入）
1. 主光猫刷 **Full**，从节点刷 **Lite**。Full 默认开启 Mesh 主路由（新装、恢复出厂，以及从没开过 Mesh 的旧版保留配置升级都会生效）：`zte-meshd` 启动时接管主光猫的 Wi-Fi，密码不变，名称去掉末尾的 `-2G` / `-5G` 后作为 2.4G 名称，5G 名称为「<名称>_5G」，从节点入网后自动同步，无需再手动开启。不想要 Mesh 时在 LuCI「无线与组网」关闭即可，之后升级不会再自动打开。
2. **光纤接入**：从主光猫（或前一级从光猫）的 **FTTR 口**接到从光猫的 **PON 口**（支持分光器星型与多级菊花链，Lite 默认同时开启本机下行 FTTR 光口）；**网线接入**：直接用网线将主路由 LAN 口接到 Lite 任意以太网口（`lan1`–`lan4`）。
3. **Lite 侧零配置即插即用（默认关闭无线回程 `backhaul_mode=wired`）**：
   - **光纤 FTTR 接入**：识别到主光猫后自动把 `pon` 加入 `br-lan`、开 STP 且光纤优先、开 NPU 无标签硬件转发（`l2br_gpon_untagged=Y`）、关本机 DHCP 并改 DHCP 客户端（保留 `169.254.x.x` 应急地址）；随后免按 WPS 约 6–12 秒自动加入主光猫 Mesh 并同步 Wi-Fi。
   - **有线 ETH 接入**：Lite 默认以 `role=agent` + `onboard_state=unconfigured` + `backhaul_mode=wired` 监听有线口，网线探测到主路由后约 **3–8 秒**自动关闭本机 DHCP、切换 LAN 为 DHCP 客户端、完成 DH-1536 加密配对并同步 Wi-Fi（未探测到主节点前保持 `192.168.1.1` 独立路由）。

| 从节点（Lite）状态 | 行为 |
| :--- | :--- |
| 刷完或恢复出厂，未接主节点 | 普通独立路由：`192.168.1.1`，自带 DHCP 服务器，`zte-meshd` 待命监听有线/光口（默认关闭无线回程、`fttr_cascade=0` 严格 1:N 星型） |
| 光纤接 ZWRT 主光猫（或开启级联的中继从光猫） | `zte-pond` 收到 `ZWRT-FTTR` OLT-G 身份后零轮询触发热插拔，`zte-meshd` 通过裸 `pon` 完成 DH 密钥协商（约 6–12 秒），自动增量并入 `br-lan`、开 NPU `l2br_gpon_untagged=Y` 并同步双频 Wi-Fi（默认自动停用本地 `zte-fttrd`） |
| 网线（ETH）接 ZWRT 主路由 | 自动探测主路由、关闭本机 DHCP、LAN 改 DHCP 取址并免按键自动加入 Mesh 同步 Wi-Fi（无线回程保持关闭） |
| 光纤 / 网线断开或改插到另一台主光猫 | 断链保持子节点配置；改插到新主光猫后自动判定旧主控失联、清理陈旧 `ssid_override` 并原地无损重绑同步新 SSID |
| 显式解绑或长按 Reset 恢复出厂 | 在网 FTTR 从猫显式解绑时保留 `br-lan` 与 DHCP 并标记 `user_disabled=1` 防止自动重绑；长按 Reset 恢复第一行独立路由状态 |

- 断纤时拿不到 DHCP 地址，可用 `zte-meshd` 预留的 `169.254.x.x` 救援地址访问（电脑设成自动获取即可访问）；旧的轮询式 `zte-fttr-slave` 守护进程已移除，从光猫只走 `zte-pond` 热插拔 + `zte-meshd` 的事件驱动路径。
- 级联中继默认关闭（`zte_mesh.global.fttr_cascade=0`，严格 1:N 星型）；若需二级光口级联中继，可在 LuCI「Mesh 组网 → 快速配置」勾选「允许 FTTR 级联中继」。
- `lan` 网桥开了 VLAN 过滤时不会自动加入，日志里会说明。

> ⚠️ **`v2026.12.19-0f16238734` 及更早的 Lite 版（含 `zte-fttr-slave`）升级到新版时，必须不保留配置**（LuCI 升级时取消勾选「保留配置」，或 `sysupgrade -n`），即升级并恢复出厂设置。新版删除了 `fttr_slave` / `fttr_hw_bridge` / `fttr_auto_mesh` 这些选项，也不迁移旧版 Lite 的配置。恢复出厂后接上主光猫即可零操作自动入网。

### 2. 光衰
两台直接用短光纤对接时光太强：实测从光猫收光约 `-6 dBm`，超过 GPON B+ 的过载上限 `-8 dBm`。建议每跳主从之间总衰减 **13～15 dB**（1:8 分光器，或加 10 dB 固定衰减器，使收光落在 `-13 ~ -20 dBm` 最佳区间）。从光猫的收发光可在主光猫 Mesh 拓扑 / 节点卡片、FTTR 概览页与 `ubus call zte.fttr status` 中查看（已自动隐藏无效的 `-40 dBm` 占位值），偏强或弱光时给出分级提示。

### 3. ZWRT-Mod 与上游 `fxfall/ZWRT` 的区别及上游 PR 进度
本仓库当前固件 `v2026.12.21-86eb748cca` 直接基于 **[vhu231/ZWRT-Mod](https://github.com/vhu231/ZWRT-Mod)** `next@86eb748cca` 构建，已合入上游 `fxfall/ZWRT@e8e63f4f56`（2026-12-20），不再另外打补丁。

早先提交的 FTTR / PON / Mesh 系列（[#326](https://github.com/fxfall/ZWRT/pull/326)–[#335](https://github.com/fxfall/ZWRT/pull/335) 后来合并成 [#336](https://github.com/fxfall/ZWRT/pull/336)），上游维护者大多改写成自己的提交合入了 `next`，原 PR 因此显示为"已关闭"而不是"已合并"。下表的"上游现状"指 `e8e63f4f56` 时的情况：

| 功能 | 本项目 `ZWRT-Mod` / `ZWRT-G7615AV5` | 上游现状 |
| :--- | :--- | :--- |
| **FTTR 误码相位自愈** | `zte-fttrd` 持续监控 `URX_BIP_ERR`，异常时自动重锁（`zx201_relock()`），约 6 秒恢复 | 已合入（[#327](https://github.com/fxfall/ZWRT/pull/327) 改写为 `60bf50b6cf`，含激光租约保护） |
| **FTTR 从光猫零轮询入网 & 迁移修复** | `zte-pond` 热插拔 + `zte-meshd` 裸 `pon` 1905.1 纳管（默认 `fttr_cascade=0` 严格星型、显式解绑）；换主光猫时自动重绑并清掉旧的 `ssid_override` | 迁移修复已合入（[#335](https://github.com/fxfall/ZWRT/pull/335)）。入网部分按维护者要求整改后在 [#387](https://github.com/fxfall/ZWRT/pull/387) 待审；上游已在 `e8e63f4f56` 之后把 `zte-meshd` 换成 `zmesh` |
| **NPU 硬件转发（从光猫 / 主光猫 / 组播）** | 从光猫无标签 GPON 二层桥 + STP/`BR_ISOLATED` 防环；主光猫光口上行二层/NAT 硬件转发 + 3 分钟异常重启 `held` 保护；组播硬件复制到 `fttr0` 与 2.5G `lan1` | 二层桥（[#331](https://github.com/fxfall/ZWRT/pull/331)）、组播复制（[#333](https://github.com/fxfall/ZWRT/pull/333)）、2.5G 上联限速（`d61c1b5ac0`）已合入；主光猫上行硬件转发（[#332](https://github.com/fxfall/ZWRT/pull/332)）按维护者要求整改后的版本已在本版固件中 |
| **Mesh 漫游保活** | `keep_iface` 保留新接口的 Wi-Fi 卸载，单终端漫游不再触发全局 `topology_reset()`，用 `nl80211` 关联时长挡住过期的漫游声明 | 已合入（[#330](https://github.com/fxfall/ZWRT/pull/330)） |
| **双 BoB GPON APD 探测 & 移除调频** | `gpio2.4` 懒探测扩展到 GPON 模式（单字节 I2C 读 `GN25L95` 判暗）；Full 与 Lite 都不带 `cpufreq` / `luci-app-cpufreq` | APD 探测已合入（[#329](https://github.com/fxfall/ZWRT/pull/329)，见 [#4](https://github.com/vhu231/ZWRT-G7615AV5/issues/4)）。上游后来恢复了 `luci-app-cpufreq`（加了 60 秒熔断），本项目继续不带（见 [#8](https://github.com/vhu231/ZWRT-G7615AV5/issues/8)） |
| **Full 冷启 Wi-Fi 60s EEPROM 修复** | 校准数据提前到 `preinit` 准备，冷启无超时；去掉 `autosamba` 30 秒死等 | 已合入（[#325](https://github.com/fxfall/ZWRT/pull/325) 改写为 `9941fd1ad9`、`038a5efa53`，见 [#10](https://github.com/vhu231/ZWRT-G7615AV5/issues/10)） |
| **PON 同口 ONU 统计 & OLT 校时** | 被动记录同一 PON 口注册过的 ONU（`zte-ponctl peers`）；注册时从 OLT OMCI ME 256 校时（`olt_time=1`） | 已合入（[#326](https://github.com/fxfall/ZWRT/pull/326)、[#328](https://github.com/fxfall/ZWRT/pull/328)） |
| **原厂中兴从光猫（如 G1615）接入** | 零接触入网、Mesh 同步、RoomPON 状态上报（`zte-roompon`） | 待审（[#381](https://github.com/fxfall/ZWRT/pull/381)、[#388](https://github.com/fxfall/ZWRT/pull/388)） |
| **从光猫 LOID 认证** | `zte-fttrd` 可选按 LOID 准入 | 待审（[#385](https://github.com/fxfall/ZWRT/pull/385)） |

上游在 `e8e63f4f56` 之后的新提交（`zmesh`、11k/v/r 漫游、BootWeb 统一 UBI 在线升级、ZX279051 千兆协商修复 [#376](https://github.com/fxfall/ZWRT/pull/376) 等）本版固件都不含，会在下一个版本合入。

### 4. 实测记录（2026-12-18，三台 G7615AV5 菊花链，`ZWRT-Mod`；旧版，当时还有 `zte-fttr-slave`，本版已移除）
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

**已知限制**
- 打开「双频合一」后同一设备 2.4G/5G 间的 802.11r 切换尚未在新版上重新压测，因此新装默认保持关闭（`smart_connect=0`、`backhaul_mode=wired`），可在 Mesh 页面按需开启。
- 组播走 NPU 硬件复制需在 `br-lan` 开启 IGMP snooping（默认未开，未开时由 CPU 正常转发）；运营商 IPTV 组播 VLAN 尚未实测（原厂 G1615 从光猫接 ZWRT 主光猫已在 `v2026.12.21-86eb748cca` 实测入网）。
- 主光猫硬件转发的 3 分钟重启保护（`held`）仅对异常硬复位生效（死机/看门狗/断电），正常 `reboot` 不触发；打开后可在 LuCI「FTTR 全光组网 → 从光猫准入与业务」重新保存恢复。
- FTTR 开启且 2.5G 口协商在 10M/100M 时不做上联限速（与上游一致），大流量下可能有少量重传。

### 5. 实测记录（2026-12-19，`v2026.12.19-ea4b77b506`）
两组台架：G7615AV5 主光猫 Full + G7615AV5 从光猫 Lite（AV5 组）；G100P-17N3 主光猫 Full + G7615AV5 从光猫 Lite（G100P 组）。除注明外均为 `v2026.12.19-ea4b77b506` 固件（`r38569+358`）。当前版本 `v2026.12.21-86eb748cca` 的实测结果见它的 [Release 说明](https://github.com/vhu231/ZWRT-G7615AV5/releases/tag/v2026.12.21-86eb748cca)。
- **长时间打流**（关闭主光猫 Mesh，手机连从光猫 5G，`iperf3 -P 2 --bidir`，流量只能走光纤）：
  - AV5 组：服务端为主光猫本机 `iperf3`（受主光猫 CPU 限制，最低空闲约 20%），35 分钟双向平均 350 / 400 Mbit/s（共约 184 GB），relock 0、不掉线，BIP 35 分钟增加 62 个。
  - G100P 组：服务端为有线接主光猫的电脑，本版固件 10 分钟双向平均 423 / 450 Mbit/s；上一个中间构建（从光猫 `zte-meshd` 为同样修改的热补丁）35 分钟 411 / 431 Mbit/s（30 秒最低 385 Mbit/s，共约 205 GB）。BIP 无新增、relock 0、漂移 0、不掉线，从光猫内存稳定。
  - 从光猫重启后光口仍走 NPU 硬件转发（`l2br_gpon_untagged=Y`，本版修复）。
- **零接触入网**（G100P 组从光猫）：`sysupgrade -n` 后首次注册即上线，自动成为 Mesh 子节点、`pon` 入桥、开硬件转发、同步 Wi-Fi，`zwrt-ppu-selftest` 9/9 PASS，`dmesg` 零告警。
- **主光猫重启**：两组各 3 次，主光猫 OLT 初始化后 2–9 秒从光猫首次回到 O5（整个重启期间从光猫离线约 1 分钟）；AV5 组有一次首次上线后又因 BIP 重启激光 2 次，约 15 秒后稳定。
- **断纤与进程被杀**（G100P 组）：关光约 20 秒，开光后 5 秒内恢复，硬件转发与 Mesh 绑定保持；`kill -9 zte-fttrd` 内核立即关光，约 5 秒后 procd 重启服务，从光猫 8–10 秒回到 O5。
- **Full 默认 Mesh 主路由**：Mesh 开启后接管主光猫 Wi-Fi，LuCI 修改 SSID 后从光猫 6–7 秒同步。
- **未复测**：AV5 组的断纤与 `kill -9`、运营商 OLT 下的隔离、从光猫在两台主光猫之间迁移、主光猫 Wi-Fi 侧打流、G7615AV5 主光猫有线口与光口之间的硬件转发、XG-PON 上行。

### 6. 当前版本（`v2026.12.21-86eb748cca`）已知问题
- **不要 `rmmod` / `modprobe` 重载 `mt7915e`**：本版卸载 `mt7915e` 时会因 WOE 调试文件的释放顺序问题触发内核 Oops 并整机重启。改 Wi-Fi 模块参数后请直接重启光猫。修复已写好，随下一个版本发布。
- **关闭 WOE 的设置在保留配置升级后会丢**：`/etc/modules.d/mt7915e` 里的 `zte_woe_en=0` 不在保留配置的文件列表里，升级后 WOE 会恢复为开启，需要重新设置后重启。
- **2.5G 口（`lan1`）接纯千兆设备约 10 秒后掉到 100M**：上游修复 [#376](https://github.com/fxfall/ZWRT/pull/376)（`15ce9546e8`）不在本版，下一个版本带上。
- 开机或恢复出厂后首次上线的十几秒内，主光猫常因 BIP 误码重启激光 1–2 次（`relocks`），之后稳定。
- 主光猫空闲时 BIP 以约每 20–40 秒 1 个的速度缓慢增长，不触发重锁。原厂固件也是这样，属正常现象。
- `zte-fttrd` 一小时内崩溃超过 5 次时 procd 不再拉起它，激光保持关闭，需要 `/etc/init.d/zte-fttrd restart`（或重启主光猫）恢复。
- 2026-12-19 记录过的 G100P 主光猫偶发 `garbled PLOAMu`（从光猫要 50 秒到 8 分钟才重新上线），本版已包含修复（发现阶段重启激光）。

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
