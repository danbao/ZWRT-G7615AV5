#!/usr/bin/env bash
# Build ZWRT for ZTE ZXHN G7615AV5 from source: Lite edition + Stage-1 transit initramfs.itb.
# Same recipe as the "Build Stage 1" step of .github/workflows/build-zwrt-g7615av5.yml.
#
# Usage (PowerShell, in the folder where you cloned this repo):
#   wsl -u root -- bash scripts/wsl_build_g7615av5.sh
# Root is only used to apt-install build dependencies; compiling runs as your normal WSL user.
# Results go to firmware/lite/. Options (ZWRT_SRC, BUILD_DIR, ...): see wsl_build_common.sh.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/wsl_build_common.sh"

build_lite() {
  cd "$BUILD_DIR"
  echo "[*] Updating & installing feeds"
  ./scripts/feeds update -a
  ./scripts/feeds install -a

  echo "[*] Configuring zte_g7615av5 Lite (+ initramfs)"
  cat > .config <<'EOF'
CONFIG_TARGET_zte=y
CONFIG_TARGET_zte_zx279133=y
CONFIG_TARGET_zte_zx279133_DEVICE_zte_g7615av5=y
CONFIG_TARGET_ROOTFS_INITRAMFS=y
CONFIG_CCACHE=y
EOF
  make defconfig
  make tools/missing-macros/clean
  rm -f "$ZWRT_OUT_SUBDIR"/*g7615av5*

  echo "[*] Downloading sources & building (-j$JOBS)"
  make download -j"$JOBS"
  make -j"$JOBS" < /dev/null
}

collect_lite() {
  zwrt_collect lite '*g7615av5*initramfs*.itb'          zwrt-zte-zx279133-zte_g7615av5-initramfs.itb
  zwrt_collect lite '*g7615av5*squashfs-sysupgrade.bin' zwrt-zte-zx279133-zte_g7615av5-squashfs-sysupgrade.bin
  zwrt_collect lite '*g7615av5*.manifest'               zwrt-zte-zx279133-zte_g7615av5.manifest
  zwrt_finish_collect lite
}

zwrt_main build_g7615av5.log build_lite collect_lite
