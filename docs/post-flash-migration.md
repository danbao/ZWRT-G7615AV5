# 刷后配置、运营商光猫迁移与排障手册

本文档基于在 **ZTE ZXHN G7615AV5（ZWRT Full）** 上替换运营商原厂光猫并接入下挂主路由的实际过程整理，所有示例参数均已脱敏为占位符。

---

## 一、初始登录、SSH 公钥与 Wi-Fi 加密

1. **Web 管理台与默认密码**：
   - 刷机完成后管理地址为 `http://192.168.1.1/`，用户名 `root`，默认无密码；首次登录后请立即在「系统 → 管理权」设置 `root` 密码。
2. **配置 Dropbear SSH 公钥与跳板机免密登录**：
   - 将本机公钥写入 ZWRT 的 `/etc/dropbear/authorized_keys`（权限 `0600`）：
     ```bash
     # 在本机（如通过跳板机）推送公钥
     cat ~/.ssh/<your_key>.pub | ssh -J <user>@<jump-host> root@192.168.1.1 \
       'umask 077 && cat >> /etc/dropbear/authorized_keys'
     ```
   - 本机 `~/.ssh/config` 常用跳板配置示例：
     ```sshconfig
     Host zwrt
         HostName 192.168.1.1
         User root
         IdentityFile ~/.ssh/<your_key>
         IdentitiesOnly yes
         ProxyJump <user>@<jump-host>
     ```
3. **开启双频 Wi-Fi WPA2-PSK 加密**（新刷系统默认开放无密码，若不关闭 Wi-Fi 务必先设密码）：
   ```bash
   uci set wireless.default_radio0.encryption='psk2'
   uci set wireless.default_radio0.key='<WIFI_PASSWORD>'
   uci set wireless.default_radio1.encryption='psk2'
   uci set wireless.default_radio1.key='<WIFI_PASSWORD>'
   uci commit wireless
   wifi reload
   ```

---

## 二、从原运营商光猫迁移到 ZWRT Combo PON

### 1. 迁机前从旧光猫记录的参数清单

在拔掉旧光猫光纤前，先从旧光猫管理界面（或配置文件）抄录以下参数：

| 参数类别 | 对应 ZWRT 配置项 | 说明与示例 |
| :--- | :--- | :--- |
| PON 制式 | `pon.main.mode` | `gpon` / `xgpon` / `10gepon_asym`（G7615AV5 支持三模） |
| 运营商代码 | `pon.main.operator_id` | 4 位代码：`CTC`（电信）/ `CUCC`（联通）/ `CMCC`（移动） |
| PON SN | `pon.main.serial_number` | GPON 12 位 SN（如 `XXXX12345678`）或 16 位 Hex |
| 厂商 / 型号标识 | `vendor_id`、`equipment_id` | OMCI ME 256 上报标识（例如 `vendor_id` 为 SN 前 4 位） |
| 软硬件版本 | `hardware_version`、`software_version_a/b` | 与旧光猫设备信息页一致（部分地区 OLT 会校验） |
| 逻辑认证 | `pon.main.loid`、`loid_password` | 常见为纯 LOID 或 LOID + 密码 |
| PON MAC | `pon` 设备 MAC（`pon.main.macaddr`） | 建议与旧光猫设备 MAC 一致 |
| 宽带 WAN 参数 | `network.wan` + `pon.<VID>` | VLAN ID（如 `140` / `41`）、PPPoE 账号密码、WAN MAC、IPv6 是否启用 |

### 2. 配置 PON 身份并启用光口

```bash
uci set pon.main.enabled='1'
uci set pon.main.mode='gpon'                       # 按实际线路选择 gpon / xgpon / 10gepon_asym
uci set pon.main.operator_id='<OPERATOR_ID>'       # CTC / CUCC / CMCC
uci set pon.main.serial_number='<ONT_SN>'
uci set pon.main.vendor_id='<VENDOR_4CHARS>'
uci set pon.main.equipment_id='<MODEL_ID>'
uci set pon.main.hardware_version='<HW_VER>'
uci set pon.main.software_version_a='<SW_VER>'
uci set pon.main.software_version_b='<SW_VER>'
uci set pon.main.loid='<LOID>'
uci set pon.main.loid_password='<LOID_PASS_OR_EMPTY>'
uci set pon.main.macaddr='<PON_MAC>'
uci commit pon

/etc/init.d/zte-pon-mac start
/etc/init.d/zte-pond restart
```

### 3. 选择上网模式：方案 A（路由模式） vs 方案 B（D-13 硬件桥接）

#### 方案 A：路由模式（1:1 替换旧光猫，下游主路由无需改配置）

```bash
# 创建带克隆 WAN MAC 的 802.1Q VLAN 子接口（示例 VLAN ID = 140）
uci set network.pon_vlan140=device
uci set network.pon_vlan140.name='pon.<VID>'
uci set network.pon_vlan140.type='8021q'
uci set network.pon_vlan140.ifname='pon'
uci set network.pon_vlan140.vid='<VID>'
uci set network.pon_vlan140.macaddr='<WAN_MAC>'

# 配置 PPPoE 双栈拨号
uci set network.wan=interface
uci set network.wan.device='pon.<VID>'
uci set network.wan.proto='pppoe'
uci set network.wan.username='<PPPOE_USER>'
uci set network.wan.password='<PPPOE_PASS>'
uci set network.wan.ipv6='1'
uci set network.wan.mtu='1492'
uci set network.wan.peerdns='1'
uci set network.wan.defaultroute='1'
uci set network.wan.auto='1'

# 配置 IPv6 DHCPv6-PD，并在 LAN 侧开启 DHCPv6 Server 以便下游路由器继续获取前缀
uci set network.wan6=interface
uci set network.wan6.device='@wan'
uci set network.wan6.proto='dhcpv6'
uci set network.wan6.reqaddress='try'
uci set network.wan6.reqprefix='auto'
uci set network.wan6.auto='1'
uci commit network

uci set dhcp.lan.dhcpv6='server'
uci commit dhcp

ubus call network reload
/etc/init.d/odhcpd reload
```

#### 方案 B：桥接模式（由下游主路由拨号）
- 如不希望光猫负责拨号或防火墙NAT，可在 LuCI **「PON 光口接入」** 页面对已下发的业务 VLAN（如 `pon.<VID>`）使用 **D-13 光口 L2 线速硬件桥接（`zte-pon-mgr bind-bridge`）**，将 `pon.<VID>` 无标签桥接到指定物理口（例如 `lan1` 2.5G 口），其余网口仍保留 `192.168.1.1` 管理访问。

---

## 三、下挂主路由 / 家庭内网必查项（实测避坑）

如果你在光猫下游接了自己的主路由、旁路由或自建 DNS（如 `MosDNS` / `AdGuard Home` / `dnsmasq`），建议重点核查以下 3 项：

1. **关闭 ZWRT 默认全量 UDP 53 DNS 劫持（关键）**
   - ZWRT 默认开启 `dhcp.@dnsmasq[0].dns_redirect='1'`，会在 `nftables` 中写入：
     `meta nfproto { ipv4, ipv6 } udp dport 53 redirect to :53 comment "DNSMASQ HIJACK"`
   - 若下游主路由或旁路由向公网 DNS（如 `223.5.5.5`、`119.29.29.29`、`1.1.1.1`）发起普通 UDP 53 查询，数据包会被光猫强行劫持到光猫本地 `dnsmasq`，导致分流/去广告/解析策略失效；同时默认 `rebind_protection='1'` 会丢弃返回私网 IP 的解析结果。
   - **建议关闭**：
     ```bash
     uci set dhcp.@dnsmasq[0].dns_redirect='0'
     uci set dhcp.@dnsmasq[0].rebind_protection='0'
     uci commit dhcp
     /etc/init.d/dnsmasq restart
     ```
2. **按最小暴露原则清理默认防火墙附加规则**
   - 若不使用光猫内置 OpenVPN 或无需强制劫持局域网 NTP，可关闭对应规则：
     ```bash
     uci set firewall.openvpn.enabled='0'
     uci set firewall.zwrt_ntp_hijack.enabled='0'
     uci commit firewall
     /etc/init.d/firewall reload
     ```
   - 完成后核验 `nft list ruleset | grep -iE "DNSMASQ HIJACK|NTP-Redirect|dport 1194"` 应无输出。
3. **为下游主路由预留固定 LAN IP（可选）**
   - 若下游主路由 WAN 口通过 DHCP 从光猫取址（常见为 `192.168.1.2`），可添加静态租约保持与原光猫一致：
     ```bash
     uci set dhcp.main_router=host
     uci set dhcp.main_router.name='main-router'
     uci set dhcp.main_router.mac='<ROUTER_WAN_MAC>'
     uci set dhcp.main_router.ip='192.168.1.2'
     uci commit dhcp
     /etc/init.d/dnsmasq restart
     ```

---

## 四、PON 注册与 PPPoE 拨号排障

### 1. 先用 `zte-pon-mgr status-json` 区分“光路/OMCI”还是“PPPoE 认证”

```bash
zte-pon-mgr status-json
```

依次核对以下字段：
- **物理光路与注册**：`driver.rx_los == "0"`、`driver.onu_state == "O5 (Operation)"`、光衰在合理范围（如 `-8 ~ -27 dBm`）；
- **OLT 鉴权**：`pond.authentication_meaning == "authenticated"`；
- **OMCI 业务流下发**：`driver.service_ready == "1"`、`pond.parse_errors == 0`，且 `pond.vlan_ids` 包含你的宽带 VLAN；
- **二层收发计数**：`netdevs.vlans` 中 `pon.<VID>` 的 `rx_packets` 与 `tx_packets` 均大于 `0`（说明光猫与 BRAS 之间二层已双向互通，问题不在 PON）。

### 2. 典型现象：前几次建链后 3~4 秒断开，随后一直 `Unable to complete PPPoE Discovery phase 2`

在运营商单账号并发限制 = 1 的环境下，直接拔旧光猫光纤会导致以下连锁反应：
1. 旧光猫未发 `PADT` 报文即断纤，BRAS 端旧会话仍存活（需等 LCP 超时 2~5 分钟才自动释放）；
2. 新光猫每隔几秒快速重拨，前几次能收到 PADO/PADS（日志出现 `Connect: pppoe-wan <--> pon.<VID>`），但在认证阶段被 BRAS 踢断（密码错误或账号已在线）；
3. 短时间内连续多次失败会触发 BRAS **防暴力拨号静默惩罚**，在 5~15 分钟内直接丢弃该线路/MAC 的 `PADI` 包，导致后续变成 `Unable to complete PPPoE Discovery phase 2`。

**标准排查与处理步骤**：
1. **切线前先在旧光猫界面点“断开 PPPoE”**，或拔掉旧光猫后**等待 3~5 分钟**再插新光猫光纤，同时核实宽带账号密码无误（旧光猫普通用户页密码会显示 `******`，如不确定建议通过运营商官方 App 重置）。
2. 在 ZWRT 上放缓重连间隔并开启 `pppd` 详细协议日志（必要时开启断电可保留的磁盘日志）：
   ```bash
   uci set network.wan.pppd_options='debug'
   uci set network.wan.persist='1'
   uci set network.wan.holdoff='20'
   uci set network.wan.maxfail='0'
   uci commit network

   # 可选：断电切回排查时保留日志到 /overlay
   uci set system.@system[0].log_file='/root/pppd-debug.log'
   uci set system.@system[0].log_size='256'
   uci commit system

   /etc/init.d/log restart
   ubus call network reload
   ```
3. 观察 `logread | grep -i pppd`（或 `/root/pppd-debug.log`）中 BRAS 返回的 **`Remote message:`** 即可精确确认是密码错误、并发超限还是 `LCP`/`IPv6CP` 协商问题。
4. 排障完成后记得关闭持久化落盘日志以减少闪存写入：
   ```bash
   uci delete system.@system[0].log_file
   uci delete network.wan.pppd_options
   uci commit system
   uci commit network
   /etc/init.d/log restart
   ubus call network reload
   rm -f /root/pppd-debug.log /root/pppd-debug.log.old
   ```
