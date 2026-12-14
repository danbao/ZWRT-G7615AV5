#!/usr/bin/env bash
set -euo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
LOG="/mnt/c/Users/YuanChu/ZWRT-G7615AV5/build_g7615av5_full.log"
mkdir -p /mnt/c/Users/YuanChu/ZWRT-G7615AV5/firmware/full

echo "=== [1/4] Syncing fixed ZWRT base files & adding iStoreOS extra feeds ===" | tee "$LOG"
su - yuanchu -c '
  set -euo pipefail
  export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
  cd ~/zwrt-build

  # Sync our board.json race fix from local ZWRT repo
  cp -v /mnt/c/Users/YuanChu/ZWRT/package/base-files/files/bin/board_detect package/base-files/files/bin/board_detect
  cp -v /mnt/c/Users/YuanChu/ZWRT/package/base-files/files/etc/init.d/boot package/base-files/files/etc/init.d/boot
  cp -v /mnt/c/Users/YuanChu/ZWRT/package/base-files/files/lib/preinit/82_config_generate package/base-files/files/lib/preinit/82_config_generate
  cp -v /mnt/c/Users/YuanChu/ZWRT/package/network/config/wifi-scripts/files/usr/share/hostap/wifi-detect.uc package/network/config/wifi-scripts/files/usr/share/hostap/wifi-detect.uc
  cp -v /mnt/c/Users/YuanChu/ZWRT/package/network/config/wifi-scripts/files/usr/share/ucode/wifi/utils.uc package/network/config/wifi-scripts/files/usr/share/ucode/wifi/utils.uc

  # Fix Linux 7.3.8 kmod-fs-netfs / kmod-fs-cifs packaging
  python3 - <<'PY'
from pathlib import Path
p = Path("package/kernel/linux/modules/fs.mk")
s = p.read_text()
if "+kmod-fs-netfs\nendef" not in s:
    s = s.replace("    +kmod-dnsresolver\nendef", "    +kmod-dnsresolver \\\n    +kmod-fs-netfs\nendef")
s = s.replace("FILES:=$(if $(K618),,$(LINUX_DIR)/fs/netfs/netfs.ko)", "FILES:=$(LINUX_DIR)/fs/netfs/netfs.ko")
s = s.replace("AUTOLOAD:=$(if $(K618),,$(call AutoLoad,28,netfs))", "AUTOLOAD:=$(call AutoLoad,28,netfs)")
p.write_text(s)
PY

  # Restore clean feeds.conf.default then append iStoreOS extension feeds
  cp -f /mnt/c/Users/YuanChu/ZWRT/feeds.conf.default feeds.conf.default
  cat >> feeds.conf.default <<EOF
src-git store https://github.com/linkease/istore.git;main
src-git third https://github.com/jjm2473/openwrt-third.git;main
src-git diskman https://github.com/jjm2473/luci-app-diskman.git;dev
src-git linkease_nas https://github.com/linkease/nas-packages.git;master
src-git linkease_nas_luci https://github.com/linkease/nas-packages-luci.git;main
src-git third_party https://github.com/linkease/istore-packages.git;main
EOF

  echo "=== [2/4] Updating & installing feeds ==="
  ./scripts/feeds update -a
  ./scripts/feeds install -a

  echo "=== [3/4] Configuring zte_g7615av5 Full (高大全 + iStore) ==="
  cat > .config <<EOF
CONFIG_TARGET_zte=y
CONFIG_TARGET_zte_zx279133=y
CONFIG_TARGET_zte_zx279133_DEVICE_zte_g7615av5=y
# Use Lite transit initramfs.itb for Stage 1; Full only builds sysupgrade.bin
# CONFIG_TARGET_ROOTFS_INITRAMFS is not set

# iStoreOS core & theme (xz-utils required by luci-app-store; QuickStart omitted due to incompatibility)
CONFIG_PACKAGE_xz-utils=y
CONFIG_PACKAGE_luci-app-store=y
CONFIG_PACKAGE_luci-lib-taskd=y
CONFIG_PACKAGE_luci-theme-argon=y
CONFIG_PACKAGE_luci-app-argon-config=y
CONFIG_PACKAGE_luci-i18n-argon-config-zh-cn=y
CONFIG_PACKAGE_luci-app-diskman=y
CONFIG_PACKAGE_luci-i18n-diskman-zh-cn=y
CONFIG_PACKAGE_luci-app-filetransfer=y
CONFIG_PACKAGE_luci-i18n-filetransfer-zh-cn=y
CONFIG_PACKAGE_luci-app-samba4=y
CONFIG_PACKAGE_luci-i18n-samba4-zh-cn=y
CONFIG_PACKAGE_luci-app-cifs-mount=y
CONFIG_PACKAGE_luci-i18n-cifs-mount-zh-cn=y
CONFIG_PACKAGE_luci-compat=y
CONFIG_PACKAGE_luci-lib-ipkg=y
CONFIG_PACKAGE_luci-ssl-openssl=y

# ZWRT built-in & router apps
CONFIG_PACKAGE_luci-app-zte-iptv=y
CONFIG_PACKAGE_luci-i18n-zte-iptv-zh-cn=y
CONFIG_PACKAGE_luci-app-prism=y
CONFIG_PACKAGE_luci-app-flowproxy=y
CONFIG_PACKAGE_luci-app-fwupdate=y
CONFIG_PACKAGE_luci-app-ttyd=y
CONFIG_PACKAGE_luci-i18n-ttyd-zh-cn=y
CONFIG_PACKAGE_luci-app-ddns=y
CONFIG_PACKAGE_luci-i18n-ddns-zh-cn=y
CONFIG_PACKAGE_ddns-scripts-services=y
CONFIG_PACKAGE_luci-app-upnp=y
CONFIG_PACKAGE_luci-i18n-upnp-zh-cn=y
CONFIG_PACKAGE_luci-app-wol=y
CONFIG_PACKAGE_luci-i18n-wol-zh-cn=y
CONFIG_PACKAGE_luci-app-usteer=y
CONFIG_PACKAGE_luci-i18n-usteer-zh-cn=y
CONFIG_PACKAGE_luci-app-zte-audit=y
CONFIG_PACKAGE_luci-app-lumen=y

# Memory & diagnostics (from G100S-17N3 best practices)
CONFIG_PACKAGE_zram-swap=y
CONFIG_PACKAGE_kmod-zram=y
CONFIG_PACKAGE_kmod-inet-diag=y
CONFIG_PACKAGE_ss=y

# USB storage & filesystems (G7615AV5 has dual USB)
CONFIG_PACKAGE_kmod-usb-storage=y
CONFIG_PACKAGE_kmod-usb-storage-extras=y
CONFIG_PACKAGE_kmod-usb-storage-uas=y
CONFIG_PACKAGE_kmod-fs-ext4=y
CONFIG_PACKAGE_kmod-fs-exfat=y
CONFIG_PACKAGE_kmod-fs-ntfs3=y
CONFIG_PACKAGE_kmod-fs-vfat=y
CONFIG_PACKAGE_kmod-fs-cifs=y
CONFIG_PACKAGE_ntfs3-mount=y
CONFIG_PACKAGE_automount=y
CONFIG_PACKAGE_autosamba=y

# CLI utilities
CONFIG_PACKAGE_curl=y
CONFIG_PACKAGE_htop=y
CONFIG_PACKAGE_iperf3=y
CONFIG_PACKAGE_openssh-sftp-server=y
CONFIG_PACKAGE_nano=y
CONFIG_PACKAGE_lsblk=y
CONFIG_PACKAGE_blkid=y
EOF
  make defconfig

  echo "=== [4/4] Downloading & building Full edition (-j$(nproc)) ==="
  make download -j"$(nproc)"
  make -j"$(nproc)"

  cp -v bin/targets/zte/zx279133/*g7615av5*squashfs-sysupgrade.bin /mnt/c/Users/YuanChu/ZWRT-G7615AV5/firmware/full/
  cp -v bin/targets/zte/zx279133/*g7615av5*.manifest /mnt/c/Users/YuanChu/ZWRT-G7615AV5/firmware/full/
  cp -v bin/targets/zte/zx279133/sha256sums /mnt/c/Users/YuanChu/ZWRT-G7615AV5/firmware/full/ 2>/dev/null || true
' >> "$LOG" 2>&1
echo "=== FULL BUILD COMPLETE ===" | tee -a "$LOG"
ls -lh /mnt/c/Users/YuanChu/ZWRT-G7615AV5/firmware/full/ | tee -a "$LOG"