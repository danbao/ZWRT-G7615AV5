# 分区布局、ZTE-BootWeb（实验性）与救砖还原

## 一、分区布局对比

### 1. 默认推荐：传统两阶段直刷布局（模式 `[3]`）

刷机脚本交互菜单直接按回车即为模式 `[3]`（命令行使用 `--legacy-initramfs`）：
- 先做全分区备份（`mtd1`~`mtd11`，CRC32 + SHA-256 校验），**备份目录请妥善保存**，这是日后回原厂的唯一依据；
- 将 `initramfs.itb` 写入原厂当前**没在用**的 kernel 槽，改写 U-Boot 启动参数后进入 ZWRT 内存系统，再 `ubiformat` + `sysupgrade -n` 刷入正式固件；
- **最终布局**：`kernel @ 0x01700000`（16 MiB）+ `ubi @ 0x02700000`（217 MiB）。`u-boot`、校准参数（`parameter tags` / `wlan`）、`usercfg`、`middle` 不动；**原厂 `kernel1/2`、`osgi1/2`、`plugin_data` 会被覆盖**，原厂系统不再保留；
- 之后直接在 LuCI / SSH 在线 `sysupgrade` 即可升级，台架上的 G7615AV5 一直使用这个布局；
- 想回原厂时需通过 TTL 串口进 U-Boot，从备份写回被覆盖的分区并恢复原厂启动参数。

### 2. 实验性：ZTE-BootWeb 网页恢复台布局（模式 `[1]` / `[2]`）

> ⚠️ **BootWeb 目前按实验性功能提供，不再默认推荐**：
> - 已发布的 `tools/bootweb-g7615av5.uImage` 里按键检测入口是空函数，按机身按键**进不了**恢复台；
> - 台架尚未在 BootWeb 布局下做过完整验收，"已装过 BootWeb 再走模式 `[3]`" 或传统布局改成 BootWeb 也均未验证；
> - 修好按键入口并经过上机验证后，才会再评估是否恢复推荐。

BootWeb 布局的设计如下：
- **原厂引导与主系统保留**：`mtd0 ~ mtd7`（含 `bootrom`、`u-boot`、校准参数 `parameter tags` / `wlan`、`usercfg` 以及 **48 MiB 原厂主系统 `kernel1 @ 0x01700000`**）不改写；
- **空闲分区驻留恢复台**：`bootweb-g7615av5.uImage`（62 KiB）与 `ZXBW` 状态块仅写入原厂闲置全空分区 `mtd6 (middle @ 0x01100000, 6 MiB)`；
- **185 MiB 统一动态 UBI（`0x04700000..0x10000000`）**：将 `kernel2 + osgi1 + osgi2 + plugin_data` 合并为统一 UBI（内含 `ubi0:kernel` + `ubi0:rootfs` + `ubi0:rootfs_data`，剩余 `/overlay` 约 **140+ MiB**），兼容 BootWeb 网页刷入与后续 LuCI / SSH 在线 `sysupgrade`；
- **在线升级的版本要求**：BootWeb 布局（统一 UBI）下用 LuCI / SSH `sysupgrade` 在线升级，需要本仓库 `v2026.12.17-ba90ad2c4f` 及以后的固件。更早的固件、上游 `fxfall/ZWRT` 自行编译的固件，或直接用 `ZWRT-Mod` 源码编译（未运行 `scripts/apply_bootweb_support.sh`）的固件不认这种布局，会报 `unsupported ZTE board layout`。遇到该报错时请回到 BootWeb 网页刷入，**不要用 `sysupgrade -F` 强刷**。

---

## 二、进入 BootWeb 恢复台（仅适用实验性模式 `[1]` / `[2]`）

> 本节与第三节**仅适用于通过模式 `[1]` / `[2]` 安装了 BootWeb 的机器**；默认模式 `[3]` 刷的机器没有 BootWeb。

电脑网口设静态 IP `192.168.1.100/24` 并插光猫千兆 **`LAN2` / `LAN3` / `LAN4`** 口（避免使用 2.5G 口 `lan1`），然后在 ZWRT 的 SSH / TTYD 命令行执行：

```bash
zte-boot bootweb && reboot
```

约 20~25 秒后访问 `http://192.168.1.1/`。

> ⚠️ **这条命令只在 `v2026.12.23-5320e025e0` 及更早的固件里有效**：之后的固件和上游一致，把 `middle` 分区设为只读，防止误擦。`zte-boot status` 照常可用，但 `zte-boot owrt` / `bootweb` / `oem` 和 `zte-boot update-bootweb` 会因为打不开分区而失败，不能再从 ZWRT 里切换到恢复台或更新 BootWeb。

> ⚠️ **按键进恢复台目前不可用**：本仓库已发布的 `tools/bootweb-g7615av5.uImage` 里，按键检测入口是一个直接返回"未按下"的空函数，所以按住 `WiFi`、`LED` 或 `Reset` 键插电都**进不了** BootWeb（旧版文档写的按键方法不成立）。修好按键入口的版本验证后会随新版发布并更新这里；在此之前，ZWRT 起不来时只能用 TTL 串口处理（见第四节）。

---

## 三、双系统切换与彻底还原原厂（BootWeb 布局）

### 1. 临时引导回原厂主系统：目前不要用
> ⚠️ **高危警告**：ZWRT 已经装进统一 `ubi` 之后，**不要执行 `zte-boot oem`，也不要点 BootWeb 网页里的「引导进入原厂系统（保留 BootWeb）」**。
>
> 原厂 `V3.0.6P3N3` 的启动脚本会把最后 49 MiB（原厂 `plugin_data`）重新格式化，而这一段现在属于 ZWRT 的统一 `ubi`，之后 ZWRT 很可能无法启动。该风险由分析原厂启动脚本得出，尚未在实机验证；其他原厂版本未核查。如需回到原厂，请先按下方第 2 节还原原厂分区。

### 2. 彻底恢复原厂分区并卸载 BootWeb
1. `mtd0 ~ mtd7`（含引导、校准及原厂主系统 `kernel1`）未被改动，无需恢复；
2. 若曾执行过「重建 UBI」，进入 BootWeb 网页并展开 **「展开原厂分区还原列表」**，依次选齐备份目录 `backups/G7615AV5_*/` 下的：
   - `mtd8_kernel2.bin`
   - `mtd9_osgi1.bin`
   - `mtd10_osgi2.bin`
   - `mtd11_plugin_data.bin`
   点击 **「上传并还原」** 自动写回并逐页校验；
3. 点击 **「卸载 BootWeb 并恢复原厂引导」**，校验 `kernel1` 通过后将自动恢复原厂 U-Boot 环境变量并清空 `middle` 分区，重启即彻底回到出厂状态。

---

## 四、极端情况：3.3V USB-TTL 救回原厂

当使用默认模式 `[3]`（传统布局）需要还原原厂，或 BootWeb 布局下系统无法启动且无法进入恢复台时，需拆机接 TTL（3.3V TTL，波特率 `115200 8N1`，**严禁接 VCC 引脚**）。通电后按串口提示中断进入 U-Boot 命令行：
- 若为传统模式 `[3]` 布局，需先从本地全分区备份写回被覆盖的原厂分区，再恢复如下启动参数；
- 若为 BootWeb 布局且原厂 `kernel1` 完好，可直接恢复原厂 U-Boot 启动参数：

```text
setenv bootcmd 'zxboot'
setenv mtdparts 'mtdparts=spi-nand0:256m@0x0(whole flash),3m@0x0(u-boot),2m@0x300000(others),2m@0x500000(parameter tags),2m@0x700000(wlan),8m@0x900000(usercfg),6m@0x1100000(middle),48m@0x1700000(kernel1),48m@0x4700000(kernel2),44m@0x7700000(osgi1),44m@0xa300000(osgi2),49m@0xcf00000(plugin_data),48m@0x1700000(rootfs1),48m@0x4700000(rootfs2),'
saveenv
reset
```
