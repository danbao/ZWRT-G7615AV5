#!/usr/bin/env bash
# Build ZWRT for ZTE ZXHN G7615AV5 from source: Hardened Honk edition.
# Reduced attack surface (strips Samba4, vsftpd, CIFS, UPnP, OpenVPN, Prism,
# FlowProxy, Lumen, FileTransfer, WinBox, DDNS, WOL, Ramfree, zte-audit) while
# enabling kernel BTF, built-in honk (with embedded doona UI), Tailscale,
# Vantage theme/dashboard (+ Argon), IPTV, Diskman (ext4/exfat/ntfs3/vfat),
# vlmcsd, BBR, HTTPS LuCI and common CLI tools.
#
# Usage (WSL/Linux, in the folder where you cloned this repo):
#   sudo bash scripts/wsl_build_g7615av5_honk.sh
#   wsl -u root -- bash scripts/wsl_build_g7615av5_honk.sh
# Results go to firmware/honk/. Options: see scripts/wsl_build_common.sh.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/wsl_build_common.sh"

build_honk() {
  cd "$BUILD_DIR"

  zwrt_patch_tree
  rm -rf "$BUILD_DIR/package/luci-theme-winbox" "$BUILD_DIR/package/vantage" "$BUILD_DIR/package/daeuniverse"

  echo "[*] Staging custom rootfs overlay (files/ + files-full/: tuning, FTTR master on by default)"
  zwrt_stage_overlay files files-full
  rm -rf "$BUILD_DIR/files/www/luci-static/resources/winbox"

  echo "[*] Staging luci-theme-vantage ($VANTAGE_REF)"
  mkdir -p "$BUILD_DIR/package/vantage"
  local tmp_vantage="" vantage_dir=""
  if [ -n "${VANTAGE_SRC:-}" ]; then
    [ -d "$VANTAGE_SRC/luci-theme-vantage" ] || zwrt_die "VANTAGE_SRC=$VANTAGE_SRC is missing luci-theme-vantage/"
    vantage_dir="$VANTAGE_SRC"
  else
    tmp_vantage="$(mktemp -d)"
    git clone --depth 1 --branch "$VANTAGE_REF" "$VANTAGE_REPO" "$tmp_vantage"
    vantage_dir="$tmp_vantage"
  fi
  for pkg in luci-theme-vantage luci-app-vantage luci-app-vantage-tailscale; do
    [ -d "$vantage_dir/$pkg" ] || zwrt_die "Missing $pkg in $vantage_dir"
    cp -a "$vantage_dir/$pkg" "$BUILD_DIR/package/vantage/$pkg"
  done
  [ -z "$tmp_vantage" ] || rm -rf "$tmp_vantage"
  chmod -R a+rX,go-w "$BUILD_DIR/package/vantage"
  find "$BUILD_DIR/package/vantage" \( -path "*/etc/uci-defaults/*" -o -path "*/etc/init.d/*" -o -path "*/root/usr/libexec/*" \) -type f -exec chmod 0755 {} +

  echo "[*] Staging daeuniverse honk ($HONK_GIT_TAG) & luci-app-honk"
  mkdir -p "$BUILD_DIR/package/daeuniverse"
  local tmp_honk_pkgs="" honk_pkgs_dir=""
  if [ -n "${HONK_PKGS_SRC:-}" ]; then
    [ -d "$HONK_PKGS_SRC/honk" ] || zwrt_die "HONK_PKGS_SRC=$HONK_PKGS_SRC is missing honk/"
    honk_pkgs_dir="$HONK_PKGS_SRC"
  else
    tmp_honk_pkgs="$(mktemp -d)"
    git clone --depth 1 "$HONK_PKGS_REPO" "$tmp_honk_pkgs"
    honk_pkgs_dir="$tmp_honk_pkgs"
  fi
  for pkg in honk luci-app-honk luci-lib-daeuniverse vmlinux-btf-builtin; do
    [ -d "$honk_pkgs_dir/$pkg" ] || zwrt_die "Missing $pkg in $honk_pkgs_dir"
    cp -a "$honk_pkgs_dir/$pkg" "$BUILD_DIR/package/daeuniverse/$pkg"
  done
  [ -z "$tmp_honk_pkgs" ] || rm -rf "$tmp_honk_pkgs"

  rm -rf "$BUILD_DIR/package/daeuniverse/honk/src"
  if [ -n "${HONK_SRC_LOCAL:-}" ]; then
    [ -f "$HONK_SRC_LOCAL/Cargo.toml" ] || zwrt_die "HONK_SRC_LOCAL=$HONK_SRC_LOCAL is not a honk source tree"
    rsync -a --exclude="/target/" "${HONK_SRC_LOCAL%/}/" "$BUILD_DIR/package/daeuniverse/honk/src/"
  else
    git clone --branch "$HONK_GIT_TAG" "$HONK_REPO" "$BUILD_DIR/package/daeuniverse/honk/src"
  fi

  # Replace external vmlinux-btf blob dependency with vmlinux-btf-builtin since this kernel compiles BTF in.
  sed -i 's/+vmlinux-btf\([[:space:]]\|$\)/+vmlinux-btf-builtin\1/g' "$BUILD_DIR/package/daeuniverse/honk/Makefile"
  grep -Fq '+vmlinux-btf-builtin' "$BUILD_DIR/package/daeuniverse/honk/Makefile" \
    || zwrt_die "Failed to update +vmlinux-btf dependency in package/daeuniverse/honk/Makefile"

  chmod -R a+rX,go-w "$BUILD_DIR/package/daeuniverse"
  find "$BUILD_DIR/package/daeuniverse" \( -path "*/files/*.init" -o -path "*/files/*.uci-defaults" -o -path "*/etc/init.d/*" -o -path "*/etc/uci-defaults/*" \) -type f -exec chmod 0755 {} +
  rm -rf "$BUILD_DIR"/bin/packages/*/*/honk*.apk "$BUILD_DIR"/build_dir/target-*/honk-*

  export HONK_VERSION HONK_GIT_TAG
  zwrt_ensure_honk_rust_toolchain "$BUILD_DIR/package/daeuniverse/honk/src"

  echo "[*] Adding extension feed for luci-app-argon-config"
  zwrt_add_third_feed
  echo "[*] Updating & installing feeds"
  ./scripts/feeds update -a
  ./scripts/feeds install -a

  echo "[*] Configuring zte_g7615av5 Hardened Honk edition (builtin BTF, honk, Tailscale, Vantage)"
  cat > .config <<'EOC'
CONFIG_TARGET_zte=y
CONFIG_TARGET_zte_zx279133=y
CONFIG_TARGET_zte_zx279133_DEVICE_zte_g7615av5=y
# CONFIG_TARGET_ROOTFS_INITRAMFS is not set
CONFIG_TARGET_SQUASHFS_BLOCK_SIZE=1024
CONFIG_DEVEL=y
CONFIG_CCACHE=y
CONFIG_BUILD_LOG=y

# Built-in kernel BTF for honk CO-RE eBPF programs
CONFIG_KERNEL_DEBUG_INFO=y
# CONFIG_KERNEL_DEBUG_INFO_REDUCED is not set
CONFIG_KERNEL_DEBUG_INFO_BTF=y
CONFIG_KERNEL_DEBUG_INFO_BTF_MODULES=y
CONFIG_KERNEL_MODULE_ALLOW_BTF_MISMATCH=y

# honk eBPF transparent proxy (with embedded doona UI) & dependencies
CONFIG_PACKAGE_vmlinux-btf-builtin=y
CONFIG_PACKAGE_honk=y
CONFIG_PACKAGE_luci-app-honk=y
CONFIG_PACKAGE_luci-lib-daeuniverse=y
CONFIG_PACKAGE_luci-i18n-daeuniverse-zh-cn=y
CONFIG_PACKAGE_kmod-veth=y
CONFIG_PACKAGE_kmod-sched-core=y
CONFIG_PACKAGE_kmod-sched-bpf=y
CONFIG_PACKAGE_kmod-nft-core=y
CONFIG_PACKAGE_kmod-nft-queue=y
CONFIG_PACKAGE_kmod-nfnetlink-queue=y
CONFIG_PACKAGE_kmod-nf-conntrack=y
CONFIG_PACKAGE_v2ray-geoip=y
CONFIG_PACKAGE_v2ray-geosite=y

# Themes & HTTPS LuCI (Vantage default + Argon optional; WinBox omitted)
CONFIG_PACKAGE_luci-ssl-openssl=y
CONFIG_PACKAGE_luci-theme-vantage=y
CONFIG_PACKAGE_luci-i18n-vantage-theme-zh-cn=y
CONFIG_PACKAGE_luci-app-vantage=y
CONFIG_PACKAGE_luci-i18n-vantage-zh-cn=y
CONFIG_PACKAGE_luci-app-vantage-tailscale=y
CONFIG_PACKAGE_luci-i18n-vantage-tailscale-zh-cn=y
CONFIG_PACKAGE_luci-theme-argon=y
CONFIG_PACKAGE_luci-app-argon-config=y
CONFIG_PACKAGE_luci-i18n-argon-config-zh-cn=y

# Tailscale VPN (do NOT select kmod-tun; ZWRT kmod-npu-tun PROVIDES kmod-tun)
CONFIG_PACKAGE_tailscale=y
CONFIG_PACKAGE_luci-app-tailscale-community=y
CONFIG_PACKAGE_luci-i18n-tailscale-community-zh-cn=y

# Retained ZWRT router services
CONFIG_PACKAGE_luci-app-zte-iptv=y
CONFIG_PACKAGE_luci-i18n-zte-iptv-zh-cn=y
CONFIG_PACKAGE_luci-app-vlmcsd=y
CONFIG_PACKAGE_luci-i18n-vlmcsd-zh-cn=y
CONFIG_PACKAGE_vlmcsd=y
CONFIG_PACKAGE_luci-app-fwupdate=y
CONFIG_PACKAGE_luci-app-ttyd=y
CONFIG_PACKAGE_luci-i18n-ttyd-zh-cn=y
CONFIG_PACKAGE_luci-app-usteer=y
CONFIG_PACKAGE_luci-i18n-usteer-zh-cn=y
# Disabled on ZX279133: manual CPU frequency overrides can trigger bootloops (see #8)
# CONFIG_PACKAGE_cpufreq is not set
# CONFIG_PACKAGE_luci-app-cpufreq is not set
# CONFIG_PACKAGE_luci-i18n-cpufreq-zh-cn is not set

# Memory, BBR & diagnostics
CONFIG_PACKAGE_zram-swap=y
CONFIG_PACKAGE_kmod-zram=y
CONFIG_PACKAGE_kmod-inet-diag=y
CONFIG_PACKAGE_kmod-tcp-bbr=y
CONFIG_PACKAGE_ucode-mod-socket=y
CONFIG_PACKAGE_ss=y

# USB storage & Diskman (without Samba4 / FTP / CIFS / btrfs)
CONFIG_PACKAGE_luci-app-diskman=y
CONFIG_PACKAGE_luci-i18n-diskman-zh-cn=y
# CONFIG_PACKAGE_luci-app-diskman_INCLUDE_btrfs_progs is not set
CONFIG_PACKAGE_kmod-usb-storage=y
CONFIG_PACKAGE_kmod-usb-storage-extras=y
CONFIG_PACKAGE_kmod-usb-storage-uas=y
CONFIG_PACKAGE_kmod-fs-ext4=y
CONFIG_PACKAGE_kmod-fs-exfat=y
CONFIG_PACKAGE_kmod-fs-ntfs3=y
CONFIG_PACKAGE_kmod-fs-vfat=y
CONFIG_PACKAGE_ntfs3-mount=y
CONFIG_PACKAGE_automount=y

# Retained CLI utilities
CONFIG_PACKAGE_bash=y
CONFIG_PACKAGE_unzip=y
CONFIG_PACKAGE_coreutils-timeout=y
CONFIG_PACKAGE_curl=y
CONFIG_PACKAGE_htop=y
CONFIG_PACKAGE_iperf3=y
CONFIG_PACKAGE_openssh-sftp-server=y
CONFIG_PACKAGE_nano=y
CONFIG_PACKAGE_lsblk=y
CONFIG_PACKAGE_blkid=y
EOC
  zwrt_make_image
}

collect_honk() {
  zwrt_collect honk '*g7615av5*squashfs-sysupgrade.bin' zwrt-zte-zx279133-zte_g7615av5-honk-squashfs-sysupgrade.bin
  zwrt_collect honk '*g7615av5*.manifest'               zwrt-zte-zx279133-zte_g7615av5-honk.manifest
  zwrt_finish_collect honk
}

# CI sources this file and calls build_honk itself
[ "${BASH_SOURCE[0]}" != "$0" ] || zwrt_main build_g7615av5_honk.log build_honk collect_honk
