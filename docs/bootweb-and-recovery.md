# ZTE-BootWeb 不死引导架构、救砖与还原原厂

## 一、ZTE-BootWeb 分区架构设计

相比直接覆盖原厂 `kernel1` 的传统直刷方案，本仓库默认采用 **ZTE-BootWeb 网页版 U-Boot 恢复台架构**：

- **原厂引导与主系统 100% 只读保护**：`mtd0 ~ mtd7`（含 `bootrom`、`u-boot`、校准参数 `parameter tags` / `wlan`、`usercfg` 以及 **48 MiB 原厂主系统 `kernel1 @ 0x01700000`**）全程不改写。
- **空闲分区驻留恢复台**：`bootweb-g7615av5.uImage`（62 KiB）与 `ZXBW` 状态块仅写入原厂闲置全空分区 `mtd6 (middle @ 0x01100000, 6 MiB)`。
- **185 MiB 统一动态 UBI（`0x04700000..0x10000000`）**：将 `kernel2 + osgi1 + osgi2 + plugin_data` 合并为统一 UBI（内含 `ubi0:kernel` + `ubi0:rootfs` + `ubi0:rootfs_data`，剩余 `/overlay` 约 **140+ MiB**），兼容 BootWeb 网页刷入与后续 LuCI / SSH 在线 `sysupgrade`。

*(如需兼容早期单系统 217 MiB 布局，可使用 `--legacy-initramfs` 模式，将 16 MiB `kernel` 放于 `0x01700000`、217 MiB `ubi` 放于 `0x02700000`，会覆盖原厂 `kernel1`。)*

---

## 二、日常随时进入 BootWeb 恢复台（`http://192.168.1.1/`）

由于 U-Boot 阶段的 BootWeb **不提供 DHCP 服务**，请先将电脑网口设静态 IP `192.168.1.100/24`，并连接光猫千兆 **`LAN2` / `LAN3` / `LAN4`** 口（避免使用 2.5G 口 `lan1`），然后任选以下一种方式触发：

1. **方式 1（推荐，免卡针物理按键）**：
   - 断电状态下**按住机身侧面的 `WiFi (WLAN)` 键或 `LED` 指示灯键**再插电，约 17 秒看到**红色故障灯闪烁**后松手，约 20~25 秒后访问 `http://192.168.1.1/`。
2. **方式 2（Reset 复位孔）**：
   - 先插电等待约 **4~5 秒**（待电源绿灯亮起，避开原厂 U-Boot 通电初段的 TFTP `upgrade.bin` 探测），再按住 `Reset` 键至红灯快闪时松手。
3. **方式 3（ZWRT SSH / TTYD 命令行）**：
   ```bash
   zte-boot bootweb && reboot
   ```

---

## 三、双系统切换与彻底还原原厂

### 1. 临时引导回原厂主系统（保留 ZWRT 与 BootWeb）
- 在 BootWeb 网页点击 **「引导进入原厂系统（保留 BootWeb）」**；
- 或在 ZWRT SSH 执行：
  ```bash
  zte-boot oem && reboot
  ```
- 设备将单次引导进入原厂主系统 `kernel1`；再次重启或按住 `WiFi/LED` 键插电仍可回到 ZWRT / BootWeb。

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

仅当 U-Boot 环境变量损坏且无法进入 BootWeb 时需要拆机接 TTL（3.3V TTL，波特率 `115200 8N1`，**严禁接 VCC 引脚**）。通电后按串口提示中断进入 U-Boot 命令行，执行：

```text
setenv bootcmd 'zxboot'
setenv mtdparts 'mtdparts=spi-nand0:256m@0x0(whole flash),3m@0x0(u-boot),2m@0x300000(others),2m@0x500000(parameter tags),2m@0x700000(wlan),8m@0x900000(usercfg),6m@0x1100000(middle),48m@0x1700000(kernel1),48m@0x4700000(kernel2),44m@0x7700000(osgi1),44m@0xa300000(osgi2),49m@0xcf00000(plugin_data),48m@0x1700000(rootfs1),48m@0x4700000(rootfs2),'
saveenv
reset
```
