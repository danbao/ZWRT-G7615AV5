# shellcheck shell=bash
# Shared logic for wsl_build_g7615av5.sh (Stage-1 transit initramfs) and
# wsl_build_g7615av5_full.sh (Full edition, no iStore). Sourced by those scripts, not run directly.
#
# Mirrors .github/workflows/build-zwrt-g7615av5.yml so a local WSL/Linux build produces
# the same firmware as CI, straight from a fresh clone of this repo:
#   1. installs the apt build dependencies (needs root or sudo; skipped once present)
#   2. compiles as a NON-root user (OpenWrt refuses to build as root)
#   3. clones / updates vhu231/ZWRT-Mod@next (fxfall/ZWRT plus our FTTR master/slave
#      and other changes) in a Linux-filesystem build dir
#   4. copies the images back into <this repo>/firmware/ with the canonical
#      names the flashing scripts expect, and regenerates sha256sums
#
# Optional environment overrides:
#   ZWRT_SRC=/path    build from an existing local ZWRT tree (rsync'ed into BUILD_DIR)
#                     instead of cloning, e.g. ZWRT_SRC=/mnt/c/src/ZWRT-Mod
#   ZWRT_REPO=url     source git URL       (default https://github.com/vhu231/ZWRT-Mod.git)
#   ZWRT_BRANCH=name  source branch        (default next)
#   BUILD_USER=name   non-root user to compile as when started as root (default: auto)
#   BUILD_DIR=/path   build tree, must be on a Linux filesystem (default ~BUILD_USER/zwrt-build)
#   JOBS=N            parallel make jobs   (default: nproc)
#   SKIP_DEPS=1       don't check / install apt build dependencies
#   HONK_PKGS_REPO        daeuniverse openwrt-packages URL
#   HONK_PKGS_SRC         local checkout of daeuniverse/openwrt-packages (optional)
#   HONK_REPO             daeuniverse/honk URL
#   HONK_SRC_LOCAL        local checkout of daeuniverse/honk (optional; implies HONK_PREBUILT=0)
#   HONK_GIT_TAG          honk git tag (default v0.1.0-beta.8)
#   HONK_VERSION          honk apk version (default 0.1.0_beta8)
#   HONK_PREBUILT         1 = use official aarch64-musl honk-core release binary (default: 1)
#   HONK_PREBUILT_VARIANT stock-full (stock malloc, default) or full (jemalloc)
#   TAILSCALE_PREBUILT    1 = use official arm64 static Tailscale binaries (default: 1)
#   TAILSCALE_VERSION     override prebuilt Tailscale version (default: match feeds/packages)
#   VANTAGE_REPO          anothaDev/luci-theme-vantage URL
#   VANTAGE_REF           luci-theme-vantage git ref (default v1.3.9)
#   VANTAGE_SRC           local checkout of luci-theme-vantage (optional)

# Windows PATH entries leaked into WSL (spaces, parentheses) break the OpenWrt build.
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export LANG="C.UTF-8"
export LC_ALL="C.UTF-8"

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ZWRT_REPO="${ZWRT_REPO:-https://github.com/vhu231/ZWRT-Mod.git}"
ZWRT_BRANCH="${ZWRT_BRANCH:-next}"
ZWRT_SRC="${ZWRT_SRC:-}"
WINBOX_REPO="${WINBOX_REPO:-https://github.com/LianZiZhou/luci-theme-winbox.git}"
WINBOX_SRC="${WINBOX_SRC:-}"
HONK_PKGS_REPO="${HONK_PKGS_REPO:-https://github.com/daeuniverse/openwrt-packages.git}"
HONK_PKGS_SRC="${HONK_PKGS_SRC:-}"
HONK_REPO="${HONK_REPO:-https://github.com/daeuniverse/honk.git}"
HONK_SRC_LOCAL="${HONK_SRC_LOCAL:-}"
HONK_GIT_TAG="${HONK_GIT_TAG:-v0.1.0-beta.8}"
HONK_VERSION="${HONK_VERSION:-0.1.0_beta8}"
HONK_PREBUILT="${HONK_PREBUILT:-1}"
HONK_PREBUILT_VARIANT="${HONK_PREBUILT_VARIANT:-stock-full}"
TAILSCALE_PREBUILT="${TAILSCALE_PREBUILT:-1}"
TAILSCALE_VERSION="${TAILSCALE_VERSION:-}"
VANTAGE_REPO="${VANTAGE_REPO:-https://github.com/anothaDev/luci-theme-vantage.git}"
VANTAGE_REF="${VANTAGE_REF:-v1.3.9}"
VANTAGE_SRC="${VANTAGE_SRC:-}"
JOBS="${JOBS:-$(nproc)}"
# Marker inside .git/ proving BUILD_DIR is a clone this script manages (safe to reset).
ZWRT_MARKER=".git/zwrt-g7615av5-build"
ZWRT_OUT_SUBDIR="bin/targets/zte/zx279133"
export REPO_DIR ZWRT_REPO ZWRT_BRANCH ZWRT_SRC WINBOX_REPO WINBOX_SRC \
  HONK_PKGS_REPO HONK_PKGS_SRC HONK_REPO HONK_SRC_LOCAL HONK_GIT_TAG HONK_VERSION \
  HONK_PREBUILT HONK_PREBUILT_VARIANT TAILSCALE_PREBUILT TAILSCALE_VERSION \
  VANTAGE_REPO VANTAGE_REF VANTAGE_SRC JOBS ZWRT_MARKER ZWRT_OUT_SUBDIR

# Core OpenWrt/ZWRT build dependencies (installed with --no-install-recommends to avoid
# pulling ~1.5 GB of TeXLive/Java via asciidoc/xmlto/antlr3).
ZWRT_DEPS=(
  autoconf automake autopoint binutils bison build-essential
  bzip2 ccache cmake cpio curl device-tree-compiler flex gawk gettext
  git gperf help2man intltool libelf-dev libglib2.0-dev libgmp-dev
  libgnutls28-dev libltdl-dev libmpc-dev libmpfr-dev libncurses-dev
  libpython3-dev libreadline-dev libssl-dev libtool libyaml-dev
  ninja-build p7zip-full patch pkgconf python3 python3-docutils
  python3-ply python3-pyelftools re2c rsync squashfs-tools swig
  texinfo unzip wget xxd zlib1g-dev zstd file
)
# Extra host deps only needed when compiling honk-core from Rust/BoringSSL/eBPF source.
HONK_SRC_DEPS=(clang libbpf-dev libclang-dev lld llvm)

zwrt_log() { printf '\n=== %s ===\n' "$*"; }
zwrt_die() { printf '\n[ERROR] %s\n' "$*" >&2; exit 1; }

zwrt_as_root() {
  if [ "$(id -u)" -eq 0 ]; then
    "$@"
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$@"
  else
    zwrt_die "Root is needed to install build dependencies. Re-run as root, e.g. from PowerShell in the repo folder:
    wsl -u root -- bash scripts/$(basename "$0")
  or set SKIP_DEPS=1 if they are already installed."
  fi
}

zwrt_install_deps() {
  if [ "${SKIP_DEPS:-0}" = "1" ]; then
    echo "[*] SKIP_DEPS=1: not checking build dependencies."
    return
  fi
  if ! command -v apt-get >/dev/null 2>&1; then
    echo "[!] apt-get not found: install the OpenWrt build dependencies manually (see ZWRT_DEPS in $0)."
    return
  fi
  local pkgs=("${ZWRT_DEPS[@]}") missing=() avail=() p
  if [ "${HONK_PREBUILT:-1}" = "0" ] || [ -n "${HONK_SRC_LOCAL:-}" ]; then
    pkgs+=("${HONK_SRC_DEPS[@]}")
  fi
  if [ "$(dpkg --print-architecture)" = "amd64" ]; then
    pkgs+=(gcc-multilib g++-multilib lib32gcc-s1 libc6-dev-i386)
  fi
  for p in "${pkgs[@]}"; do
    [ "$(dpkg-query -W -f='${db:Status-Status}' "$p" 2>/dev/null)" = "installed" ] || missing+=("$p")
  done
  if [ "${#missing[@]}" -eq 0 ]; then
    echo "[+] All build dependencies are already installed."
    return
  fi
  zwrt_log "Installing ${#missing[@]} missing build dependencies"
  export DEBIAN_FRONTEND=noninteractive
  zwrt_as_root apt-get update -y
  for p in "${missing[@]}"; do
    if apt-cache show "$p" >/dev/null 2>&1; then avail+=("$p"); else echo "[!] Package not available on this distro, skipping: $p"; fi
  done
  if [ "${#avail[@]}" -gt 0 ]; then
    zwrt_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${avail[@]}"
  fi
}

# Decide which non-root account compiles, and where.
zwrt_pick_build_user() {
  if [ "$(id -u)" -ne 0 ]; then
    BUILD_USER="$(id -un)"
  elif [ -z "${BUILD_USER:-}" ]; then
    if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
      BUILD_USER="$SUDO_USER"
    else
      # WSL's default account (normally uid 1000): lowest-uid login user with a real home.
      BUILD_USER="$(getent passwd | sort -t: -k3,3n \
        | awk -F: '$3 >= 1000 && $3 < 60000 && $7 !~ /(nologin|false)$/ { print $1 ":" $6 }' \
        | while IFS=: read -r u h; do if [ -d "$h" ]; then echo "$u"; break; fi; done)"
    fi
    if [ -z "$BUILD_USER" ]; then
      BUILD_USER="zwrt"
      echo "[*] No regular user found: creating build user '$BUILD_USER'."
      useradd -m -s /bin/bash "$BUILD_USER"
    fi
  fi
  getent passwd "$BUILD_USER" >/dev/null || zwrt_die "BUILD_USER '$BUILD_USER' does not exist."
  [ "$(id -u "$BUILD_USER")" -ne 0 ] || zwrt_die "BUILD_USER must not be root (OpenWrt refuses to build as root)."
  BUILD_HOME="$(getent passwd "$BUILD_USER" | cut -d: -f6)"
  BUILD_DIR="${BUILD_DIR:-$BUILD_HOME/zwrt-build}"
  case "$BUILD_DIR" in
    /mnt/[a-zA-Z]/*|/mnt/[a-zA-Z])
      zwrt_die "BUILD_DIR=$BUILD_DIR is on a Windows drive. OpenWrt needs a case-sensitive Linux filesystem: use a path under your WSL home (the default ~/zwrt-build)." ;;
  esac
  export BUILD_USER BUILD_HOME BUILD_DIR
  if [ "$(id -u)" -eq 0 ] && [ ! -e "$BUILD_DIR" ]; then
    mkdir -p "$BUILD_DIR" && chown "$BUILD_USER": "$BUILD_DIR"
  fi
  echo "[+] Build user: $BUILD_USER   Build dir: $BUILD_DIR   Jobs: $JOBS"
}

# Run the named shell functions as BUILD_USER inside BUILD_DIR. The function definitions
# are passed inline, so the build user never needs read access to this repo's checkout.
zwrt_as_builder() {
  local script cargo_home rustup_home builder_path
  cargo_home="${CARGO_HOME:-$BUILD_HOME/.cargo}"
  rustup_home="${RUSTUP_HOME:-$BUILD_HOME/.rustup}"
  builder_path="$PATH"
  case ":$builder_path:" in
    *":$cargo_home/bin:"*) ;;
    *) builder_path="$cargo_home/bin:$builder_path" ;;
  esac
  script="set -euo pipefail; umask 022; $(declare -f); $(printf '%s; ' "$@")"
  if [ "$(id -u)" -ne 0 ]; then
    CARGO_HOME="$cargo_home" RUSTUP_HOME="$rustup_home" PATH="$builder_path" bash -c "$script"
    return
  fi
  local envs=(
    "HOME=$BUILD_HOME" "USER=$BUILD_USER" "LOGNAME=$BUILD_USER" "PATH=$builder_path"
    "CARGO_HOME=$cargo_home" "RUSTUP_HOME=$rustup_home"
    "LANG=C.UTF-8" "LC_ALL=C.UTF-8"
    "REPO_DIR=$REPO_DIR" "BUILD_DIR=$BUILD_DIR" "JOBS=$JOBS" "ZWRT_SRC=$ZWRT_SRC" "ZWRT_REPO=$ZWRT_REPO"
    "WINBOX_SRC=$WINBOX_SRC" "WINBOX_REPO=$WINBOX_REPO"
    "HONK_PKGS_REPO=$HONK_PKGS_REPO" "HONK_PKGS_SRC=$HONK_PKGS_SRC"
    "HONK_REPO=$HONK_REPO" "HONK_SRC_LOCAL=$HONK_SRC_LOCAL"
    "HONK_GIT_TAG=$HONK_GIT_TAG" "HONK_VERSION=$HONK_VERSION"
    "HONK_PREBUILT=$HONK_PREBUILT" "HONK_PREBUILT_VARIANT=$HONK_PREBUILT_VARIANT"
    "TAILSCALE_PREBUILT=$TAILSCALE_PREBUILT" "TAILSCALE_VERSION=$TAILSCALE_VERSION"
    "VANTAGE_REPO=$VANTAGE_REPO" "VANTAGE_REF=$VANTAGE_REF" "VANTAGE_SRC=$VANTAGE_SRC"
    "ZWRT_BRANCH=$ZWRT_BRANCH" "ZWRT_MARKER=$ZWRT_MARKER" "ZWRT_OUT_SUBDIR=$ZWRT_OUT_SUBDIR"
  )
  if command -v runuser >/dev/null 2>&1; then
    (cd / && runuser -u "$BUILD_USER" -- env -i "${envs[@]}" bash -c "$script")
  else
    (cd / && su -s /bin/bash "$BUILD_USER" -c "$(printf '%q ' env -i "${envs[@]}" bash -c "$script")")
  fi
}

# --- runs as BUILD_USER ---------------------------------------------------------------
zwrt_prepare_source() {
  mkdir -p "$BUILD_DIR"
  if [ -n "$ZWRT_SRC" ]; then
    echo "[*] Syncing local ZWRT tree $ZWRT_SRC -> $BUILD_DIR"
    [ -f "$ZWRT_SRC/feeds.conf.default" ] || { echo "[ERROR] ZWRT_SRC=$ZWRT_SRC is not a ZWRT source tree." >&2; exit 1; }
    # Strip group/other write bits (Windows /mnt/* DrvFs presents NTFS files as 0777,
    # which causes rpcd-mod-ucode to reject world-writable plugins with S_IWOTH).
    rsync -a --delete --chmod=go-w \
      --exclude="/bin/" --exclude="/build_dir/" --exclude="/staging_dir/" --exclude="/tmp/" \
      --exclude="/dl/" --exclude="/feeds/" --exclude="/package/feeds/" --exclude="/.ccache/" \
      --exclude="/.config" --exclude="/.config.old" \
      --exclude="/private-key.pem" --exclude="/public-key.pem" \
      "${ZWRT_SRC%/}/" "$BUILD_DIR/"
    # Restore exact 0644/0755 modes from the git index so Windows DrvFs 0777 modes
    # never leak into packaged rootfs files (matching a native Linux git clone).
    if git -C "$BUILD_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
      echo "[*] Restoring git-recorded file permissions in $BUILD_DIR"
      python3 - "$BUILD_DIR" <<'PY'
import os, subprocess, sys
from pathlib import Path

root = Path(sys.argv[1])
out = subprocess.check_output(["git", "-C", str(root), "ls-files", "-z", "-s"])
fixed = 0
for rec in out.split(b"\0"):
    if not rec:
        continue
    meta, rel = rec.split(b"\t", 1)
    mode_s = meta.split(b" ", 1)[0]
    if mode_s == b"100644":
        want = 0o644
    elif mode_s == b"100755":
        want = 0o755
    else:
        continue
    p = root / os.fsdecode(rel)
    if p.is_file() and not p.is_symlink():
        cur = p.stat().st_mode & 0o7777
        if cur != want:
            os.chmod(p, want)
            fixed += 1
print(f"[+] Normalized git file modes on {fixed} file(s)")
PY
    fi
  elif [ -f "$BUILD_DIR/$ZWRT_MARKER" ]; then
    echo "[*] Updating $BUILD_DIR to $ZWRT_REPO@$ZWRT_BRANCH (keeping dl/, staging_dir/ and build_dir/ for a faster rebuild)"
    git -C "$BUILD_DIR" fetch --depth 1 "$ZWRT_REPO" "$ZWRT_BRANCH"
    # Also reverts the previous run's edits (fs.mk fix, appended extra feeds, custom overlay).
    git -C "$BUILD_DIR" reset --hard FETCH_HEAD
    git -C "$BUILD_DIR" clean -fd -e package/feeds package/
    rm -rf "$BUILD_DIR/files"
  elif [ -z "$(ls -A "$BUILD_DIR")" ]; then
    echo "[*] Cloning $ZWRT_REPO@$ZWRT_BRANCH into $BUILD_DIR"
    git clone --depth 1 -b "$ZWRT_BRANCH" "$ZWRT_REPO" "$BUILD_DIR"
    touch "$BUILD_DIR/$ZWRT_MARKER"
  else
    cat >&2 <<EOF
[ERROR] $BUILD_DIR already exists but was not created by this script, so it will not be
        overwritten. Either:
          - build from that tree:        ZWRT_SRC=/path/to/your/ZWRT  (it is rsync'ed in), or
          - use another directory:       BUILD_DIR=\$HOME/zwrt-build-g7615av5, or
          - delete / rename $BUILD_DIR and run again.
EOF
    exit 1
  fi
  if git -C "$BUILD_DIR" rev-parse --git-dir >/dev/null 2>&1; then
    echo "[+] ZWRT source: $(git -C "$BUILD_DIR" log -1 --format='%h %s (%cd)' --date=short)"
  fi

  # Link shared dl/ and .ccache/ across build directories when configured or present
  local sdl="${SHARED_DL_DIR:-}" scc="${SHARED_CCACHE_DIR:-}"
  if [ -z "$sdl" ] && [ -d "$HOME/zwrt-shared-dl" ]; then sdl="$HOME/zwrt-shared-dl"; fi
  if [ -z "$scc" ] && [ -d "$HOME/zwrt-shared-ccache" ]; then scc="$HOME/zwrt-shared-ccache"; fi
  if [ -n "$sdl" ]; then
    mkdir -p "$sdl"
    if [ -d "$BUILD_DIR/dl" ] && [ ! -L "$BUILD_DIR/dl" ]; then
      cp -rn "$BUILD_DIR/dl/." "$sdl/" 2>/dev/null || true
      rm -rf "$BUILD_DIR/dl"
    fi
    ln -snf "$sdl" "$BUILD_DIR/dl"
    echo "[+] Shared dl/ cache    : $BUILD_DIR/dl -> $sdl"
  fi
  if [ -n "$scc" ]; then
    mkdir -p "$scc"
    if [ -d "$BUILD_DIR/.ccache" ] && [ ! -L "$BUILD_DIR/.ccache" ]; then
      cp -rn "$BUILD_DIR/.ccache/." "$scc/" 2>/dev/null || true
      rm -rf "$BUILD_DIR/.ccache"
    fi
    ln -snf "$scc" "$BUILD_DIR/.ccache"
    CCACHE_DIR="$scc" ccache -M 10G >/dev/null 2>&1 || true
    echo "[+] Shared .ccache/ dir : $BUILD_DIR/.ccache -> $scc"
  fi
}

# --- shared by the Full and Lite editions, run as BUILD_USER inside BUILD_DIR ---------

# Upstream CVE updates and packaging fixes. Our own source changes (FTTR master/slave and
# the rest) are part of vhu231/ZWRT-Mod, so nothing is patched in for them here.
zwrt_patch_tree() {
  echo "[*] Applying upstream CVE package updates (busybox 1.38.0, dropbear >=2026.94, procd 2026-06-17, ppp 2.5.3, ethtool 7.1)"
  bash "$REPO_DIR/scripts/apply_upstream_cve_updates.sh" "$BUILD_DIR"

  echo "[*] Ensuring Linux 7.3.x kmod-fs-netfs / kmod-fs-cifs packaging"
  python3 - <<'PYFS'
from pathlib import Path
p = Path("package/kernel/linux/modules/fs.mk")
s = p.read_text()
if "+kmod-fs-netfs\nendef" not in s:
    s = s.replace("    +kmod-dnsresolver\nendef", "    +kmod-dnsresolver \\\n    +kmod-fs-netfs\nendef")
s = s.replace("FILES:=$(if $(K618),,$(LINUX_DIR)/fs/netfs/netfs.ko)", "FILES:=$(LINUX_DIR)/fs/netfs/netfs.ko")
s = s.replace("AUTOLOAD:=$(if $(K618),,$(call AutoLoad,28,netfs))", "AUTOLOAD:=$(call AutoLoad,28,netfs)")
p.write_text(s)
PYFS

  # Linux 7.2 removed strncpy(); backports' mac80211 tracepoints still call it. They are
  # only compiled when kernel tracing is on (KERNEL_DEBUG_INFO_BTF -> KERNEL_BPF_EVENTS,
  # as in the Honk edition), so Full/Lite never hit it, but the patch is harmless there.
  # Skip when upstream backports (e.g. ZWRT-Mod >= 61acf5ef81) already carry strscpy_pad.
  if grep -rq 'strscpy_pad' package/kernel/mac80211/patches/build/ 2>/dev/null; then
    echo "[*] Upstream mac80211 already carries strscpy_pad fix for Linux >= 7.2; skipping toolkit 440 patch"
  else
    echo "[*] Adding mac80211 backports fixes for Linux >= 7.2 (strncpy removal)"
    install -m 0644 "$REPO_DIR"/patches/mac80211/*.patch package/kernel/mac80211/patches/build/
  fi

  # OpenWrt's rules.mk sets CCACHE_NOCOMPRESS:=true, which causes uncompressed DWARF -g
  # objects (KERNEL_DEBUG_INFO_BTF) to thrash the ccache size limit (~1k+ evictions/build).
  # Let ccache 4.x use its default zstd compression (~3.5-4x smaller on disk).
  if grep -q '^[[:space:]]*export CCACHE_NOCOMPRESS:=true' rules.mk; then
    echo "[*] Enabling ccache zstd compression in rules.mk (removing CCACHE_NOCOMPRESS:=true)"
    sed -i 's/^[[:space:]]*export CCACHE_NOCOMPRESS:=true/# export CCACHE_NOCOMPRESS:=true  # enabled zstd compression for BTF builds/' rules.mk
  fi
}

# Merge one or more overlay directories of this repo into the rootfs overlay (files/).
zwrt_stage_overlay() {  # $@ = directories below REPO_DIR, later ones win
  local d
  rm -rf "$BUILD_DIR/files"
  mkdir -p "$BUILD_DIR/files"
  for d in "$@"; do
    [ ! -d "$REPO_DIR/$d" ] || cp -a "$REPO_DIR/$d/." "$BUILD_DIR/files/"
  done
  find "$BUILD_DIR/files" -type f -exec sed -i 's/\r$//' {} +
  find "$BUILD_DIR/files" -type d -exec chmod 0755 {} +
  find "$BUILD_DIR/files" -type f -exec chmod 0644 {} +
  if [ -d "$BUILD_DIR/files/etc/uci-defaults" ]; then
    find "$BUILD_DIR/files/etc/uci-defaults" -type f -exec chmod 0755 {} +
  fi
}

# Add the feed with luci-app-filetransfer / luci-app-argon-config.
zwrt_add_third_feed() {
  if ! grep -q '^src-git third ' feeds.conf.default; then
    echo 'src-git third https://github.com/jjm2473/openwrt-third.git;main' >> feeds.conf.default
  fi
}

# Clean any prior local Makefile edits in cached/reused feeds/* git checkouts before update.
zwrt_reset_feeds_worktree() {
  local d
  for d in feeds/*; do
    if [ -d "$d/.git" ]; then
      git -C "$d" checkout -- . 2>/dev/null || true
      git -C "$d" clean -fd 2>/dev/null || true
    fi
  done
}

# Strip unused sibling subpackages whose Makefile-wide DEPENDS drag massive unshipped stacks
# into package/compile:
#   - i2c-tools/Makefile defines python3-smbus -> pulls host+target python3, 7 python host
#     build pkgs, bluez (Bluetooth!), dbus, glib2, libical, sqlite3, gdbm, libffi, etc.
#   - smartmontools/Makefile defines smartd-mail -> pulls gnutls, nail, msmtp.
# None of those packages are installed in the G7615AV5 firmware images.
zwrt_trim_unused_feed_subpackages() {
  echo "[*] Trimming unused feed subpackages (i2c-tools/python3-smbus, smartmontools/smartd-mail)"
  python3 - <<'PYTRIM'
import re
from pathlib import Path

# 1. feeds/packages/utils/i2c-tools/Makefile: drop python3-smbus binding
p = Path("feeds/packages/utils/i2c-tools/Makefile")
if p.is_file():
    s = p.read_text(encoding="utf-8")
    if "python3-smbus" in s:
        s = re.sub(r"(?m)^PYTHON3_PKG_BUILD:=.*\n", "", s)
        s = re.sub(r"(?m)^PKG_BUILD_DEPENDS:=python-setuptools/host\n", "", s)
        s = re.sub(r"(?m)^include \.\./\.\./lang/python/python3-package\.mk\n", "", s)
        s = re.sub(r"(?m)^PYTHON3_PKG_.*\n", "", s)
        s = re.sub(r"(?ms)^define Package/python3-smbus\n.*?^endef\n*", "", s)
        s = re.sub(r"(?ms)^define Package/python3-smbus/description\n.*?^endef\n*", "", s)
        s = re.sub(r"(?ms)^define Build/Install\n\t\$\(call Py3Build/Install\)\nendef\n*", "", s)
        s = re.sub(r"(?m)^\t\$\(call Py3Build/Compile\)\n", "", s)
        s = re.sub(r"(?m)^\$\(eval \$\(call Py3Package,python3-smbus\)\)\n", "", s)
        s = re.sub(r"(?m)^\$\(eval \$\(call BuildPackage,python3-smbus\)\)\n", "", s)
        if "python3" in s or "Py3" in s:
            raise SystemExit("Unexpected leftover python3 reference in feeds/packages/utils/i2c-tools/Makefile")
        p.write_text(s, encoding="utf-8")
        print("  [+] Trimmed python3-smbus from", p)

# 2. feeds/packages/utils/smartmontools/Makefile: drop smartd-mail (nail/msmtp/gnutls)
p = Path("feeds/packages/utils/smartmontools/Makefile")
if p.is_file():
    s = p.read_text(encoding="utf-8")
    if "smartd-mail" in s:
        s = re.sub(r"(?ms)^define Package/smartd-mail\n.*?^endef\n*", "", s)
        s = re.sub(r"(?ms)^define Package/smartd-mail/description\n.*?^endef\n*", "", s)
        s = re.sub(r"(?ms)^define Package/smartd-mail/install\n.*?^endef\n*", "", s)
        s = re.sub(r"(?m)^\$\(eval \$\(call BuildPackage,smartd-mail\)\)\n", "", s)
        if "smartd-mail" in s or "msmtp" in s or "+nail" in s:
            raise SystemExit("Unexpected leftover smartd-mail reference in feeds/packages/utils/smartmontools/Makefile")
        p.write_text(s, encoding="utf-8")
        print("  [+] Trimmed smartd-mail from", p)
PYTRIM
}

# Rewrite feeds/packages/net/tailscale/Makefile to package official prebuilt static arm64
# Tailscale binaries from pkgs.tailscale.com instead of building Go (5-stage bootstrap) +
# tailscale from source. Keeps upstream tailscale.init, tailscale.conf, DEPENDS, and PROVIDES.
zwrt_patch_tailscale_prebuilt() {
  local mk="feeds/packages/net/tailscale/Makefile"
  [ -f "$mk" ] || zwrt_die "Missing $mk"
  [ -f "feeds/packages/net/tailscale/files/tailscale.init" ] || zwrt_die "Missing tailscale.init"
  [ -f "feeds/packages/net/tailscale/files/tailscale.conf" ] || zwrt_die "Missing tailscale.conf"

  local ver rel sha url
  ver="${TAILSCALE_VERSION:-$(sed -n 's/^PKG_VERSION:=//p' "$mk" | head -n 1)}"
  rel="$(sed -n 's/^PKG_RELEASE:=//p' "$mk" | head -n 1)"
  rel="${rel:-1}"
  [ -n "$ver" ] || zwrt_die "Failed to determine Tailscale version from $mk"

  url="https://pkgs.tailscale.com/stable/tailscale_${ver}_arm64.tgz"
  echo "[*] Fetching SHA-256 for official prebuilt Tailscale v${ver} (arm64)"
  sha="$(curl -fsSL --retry 3 "${url}.sha256" | awk '{print $1}' | tr -d '\r\n')"
  if ! printf '%s' "$sha" | grep -Eq '^[0-9a-fA-F]{64}$'; then
    zwrt_die "Invalid SHA-256 from ${url}.sha256: '$sha'"
  fi
  echo "[+] Prebuilt Tailscale v${ver} arm64 SHA-256: ${sha}"

  cat > "$mk" <<EOF
include \$(TOPDIR)/rules.mk

PKG_NAME:=tailscale
PKG_VERSION:=${ver}
PKG_RELEASE:=${rel}

PKG_SOURCE:=tailscale_\$(PKG_VERSION)_arm64.tgz
PKG_SOURCE_URL:=https://pkgs.tailscale.com/stable
PKG_HASH:=${sha}

PKG_LICENSE:=BSD-3-Clause
PKG_CPE_ID:=cpe:/a:tailscale:tailscale
PKG_BUILD_DIR:=\$(BUILD_DIR)/tailscale-\$(PKG_VERSION)

include \$(INCLUDE_DIR)/package.mk

# sstrip corrupts Go ELF section headers; mirror golang-package.mk.
ifneq (\$(CONFIG_USE_SSTRIP),)
  STRIP:=\$(TARGET_CROSS)strip --strip-all
endif

define Package/tailscale
  SECTION:=net
  CATEGORY:=Network
  SUBMENU:=VPN
  TITLE:=Zero config VPN (official prebuilt arm64 static binaries)
  URL:=https://tailscale.com
  DEPENDS:=@aarch64 +ca-bundle +kmod-tun
  PROVIDES:=tailscaled
endef

define Package/tailscale/description
  It creates a secure network between your servers, computers,
  and cloud instances. Even when separated by firewalls or subnets.
endef

define Package/tailscale/conffiles
/etc/config/tailscale
/etc/tailscale/
endef

define Build/Prepare
	mkdir -p \$(PKG_BUILD_DIR)
	tar -xzf \$(DL_DIR)/\$(PKG_SOURCE) --strip-components=1 -C \$(PKG_BUILD_DIR)
endef

define Build/Configure
endef

define Build/Compile
	\$(TARGET_CROSS)readelf -h \$(PKG_BUILD_DIR)/tailscaled | grep -q 'AArch64'
	\$(TARGET_CROSS)readelf -h \$(PKG_BUILD_DIR)/tailscale | grep -q 'AArch64'
endef

define Package/tailscale/install
	\$(INSTALL_DIR) \$(1)/usr/sbin \$(1)/etc/init.d \$(1)/etc/config
	\$(INSTALL_BIN) \$(PKG_BUILD_DIR)/tailscaled \$(1)/usr/sbin/tailscaled
	\$(INSTALL_BIN) \$(PKG_BUILD_DIR)/tailscale \$(1)/usr/sbin/tailscale
	\$(INSTALL_BIN) ./files/tailscale.init \$(1)/etc/init.d/tailscale
	\$(INSTALL_DATA) ./files/tailscale.conf \$(1)/etc/config/tailscale
endef

\$(eval \$(call BuildPackage,tailscale))
EOF
  rm -rf "$BUILD_DIR"/bin/packages/*/*/tailscale*.apk "$BUILD_DIR"/build_dir/target-*/tailscale-*
}

# Install the pinned Rust stable + nightly eBPF toolchains and bpf-linker for honk.
zwrt_ensure_honk_rust_toolchain() {
  local honk_src="$1"
  local stable_channel ebpf_channel bpf_ver bpf_sha tmp_linker bpf_stamp
  export CARGO_HOME="${CARGO_HOME:-$HOME/.cargo}"
  export RUSTUP_HOME="${RUSTUP_HOME:-$HOME/.rustup}"
  case ":$PATH:" in
    *":$CARGO_HOME/bin:"*) ;;
    *) export PATH="$CARGO_HOME/bin:$PATH" ;;
  esac
  mkdir -p "$CARGO_HOME/bin"

  [ -f "$honk_src/rust-toolchain.toml" ] || zwrt_die "Missing $honk_src/rust-toolchain.toml"
  [ -f "$honk_src/crates/honk-ebpf/rust-toolchain.toml" ] || zwrt_die "Missing $honk_src/crates/honk-ebpf/rust-toolchain.toml"
  [ -f "$honk_src/.github/ci/pins.env" ] || zwrt_die "Missing $honk_src/.github/ci/pins.env"

  stable_channel="$(sed -n 's/^[[:space:]]*channel[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$honk_src/rust-toolchain.toml" | head -n 1)"
  ebpf_channel="$(sed -n 's/^[[:space:]]*channel[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$honk_src/crates/honk-ebpf/rust-toolchain.toml" | head -n 1)"
  bpf_ver="$(sed -n 's/^BPF_LINKER_VERSION=//p' "$honk_src/.github/ci/pins.env" | tr -d '"' | head -n 1)"
  bpf_sha="$(sed -n 's/^BPF_LINKER_SHA256=//p' "$honk_src/.github/ci/pins.env" | tr -d '"' | head -n 1)"

  [ -n "$stable_channel" ] || zwrt_die "Failed to parse stable Rust channel from $honk_src/rust-toolchain.toml"
  [ -n "$ebpf_channel" ] || zwrt_die "Failed to parse eBPF Rust channel from $honk_src/crates/honk-ebpf/rust-toolchain.toml"
  [ -n "$bpf_ver" ] || zwrt_die "Failed to parse BPF_LINKER_VERSION from $honk_src/.github/ci/pins.env"

  if ! command -v rustup >/dev/null 2>&1; then
    echo "[*] Installing rustup into $CARGO_HOME / $RUSTUP_HOME"
    curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs \
      | sh -s -- -y --profile minimal --default-toolchain none --no-modify-path
  fi

  echo "[*] Ensuring Rust $stable_channel (+ aarch64-unknown-linux-musl) and $ebpf_channel"
  rustup toolchain install "$stable_channel" --profile minimal
  rustup target add aarch64-unknown-linux-musl --toolchain "$stable_channel"
  rustup toolchain install "$ebpf_channel" --profile minimal --component rust-src,llvm-tools

  bpf_stamp="$CARGO_HOME/bin/.bpf-linker-version"
  if command -v bpf-linker >/dev/null 2>&1 && {
       [ "$(cat "$bpf_stamp" 2>/dev/null || true)" = "$bpf_ver" ] \
       || bpf-linker --version 2>/dev/null | grep -Fq "$bpf_ver";
     }; then
    echo "[+] bpf-linker $bpf_ver already installed"
  elif [ "$(uname -m)" = "x86_64" ]; then
    [ -n "$bpf_sha" ] || zwrt_die "Missing BPF_LINKER_SHA256 in $honk_src/.github/ci/pins.env"
    tmp_linker="$(mktemp)"
    echo "[*] Downloading prebuilt bpf-linker v$bpf_ver (x86_64-unknown-linux-musl)"
    curl -fsSL --retry 3 -o "$tmp_linker" \
      "https://github.com/aya-rs/bpf-linker/releases/download/v${bpf_ver}/bpf-linker-x86_64-unknown-linux-musl.tar.zst"
    echo "${bpf_sha}  ${tmp_linker}" | sha256sum -c -
    zstd -dc "$tmp_linker" | tar -xf - -C "$CARGO_HOME/bin"
    printf '%s\n' "$bpf_ver" > "$bpf_stamp"
    rm -f "$tmp_linker"
  else
    echo "[*] Installing bpf-linker v$bpf_ver via cargo install (host $(uname -m))"
    cargo "+$stable_channel" install --locked bpf-linker --version "$bpf_ver"
    printf '%s\n' "$bpf_ver" > "$bpf_stamp"
  fi

  rustup --version
  rustc "+$stable_channel" --version
  rustc "+$ebpf_channel" --version
  bpf-linker --version
}

# Build the sysupgrade image for the .config in place.
zwrt_make_image() {
  make defconfig
  rm -f "$ZWRT_OUT_SUBDIR"/*g7615av5*

  echo "[*] Downloading sources & building (-j$JOBS)"
  make download -j"$JOBS"
  bash "$REPO_DIR/scripts/apply_bootweb_support.sh" --with-userland "$BUILD_DIR"
  (set +o pipefail; yes "" | make -j"$JOBS") || make -j"$JOBS" < /dev/null
}

# ---------------------------------------------------------------------------------------

# Copy one build output (glob, relative to the OpenWrt bin dir) to firmware/<subdir>/<name>.
zwrt_collect() {  # $1 = subdir (or . for flat firmware/), $2 = glob, $3 = canonical file name
  local sub="$1" out matches
  if [ "$sub" = "." ] || [ -z "$sub" ]; then
    out="$REPO_DIR/firmware"
  else
    out="$REPO_DIR/firmware/$sub"
  fi
  mapfile -t matches < <(compgen -G "$BUILD_DIR/$ZWRT_OUT_SUBDIR/$2" || true)
  [ "${#matches[@]}" -ge 1 ] || zwrt_die "Build finished but no '$2' was produced in $BUILD_DIR/$ZWRT_OUT_SUBDIR"
  [ "${#matches[@]}" -eq 1 ] || echo "[!] Several files match '$2', using ${matches[-1]##*/}"
  mkdir -p "$out"
  cp -f "${matches[-1]}" "$out/$3"
  echo "[+] ${out#$REPO_DIR/}/$3  <-  ${matches[-1]##*/}"
}

zwrt_finish_collect() {  # $1 = subdir (or . for flat firmware/)
  local sub="${1:-.}" out
  if [ "$sub" = "." ] || [ -z "$sub" ]; then
    out="$REPO_DIR/firmware"
  else
    out="$REPO_DIR/firmware/$sub"
  fi
  (cd "$out" && sha256sum zwrt-* > sha256sums)
  # Started as root on a Linux-filesystem checkout: hand the files back to the repo owner.
  if [ "$(id -u)" -eq 0 ]; then
    chown --reference="$REPO_DIR" "$out" "$out"/* 2>/dev/null || true
  fi
  ls -lh "$out"
}

# Common entry point: zwrt_main <log name> <builder function> <collect function>
zwrt_main() {
  local log_name="$1" build_fn="$2" collect_fn="$3"
  case "$(uname -s)" in
    Linux) ;;
    *) zwrt_die "Run this inside WSL (Debian/Ubuntu) or Linux, not $(uname -s). From PowerShell in the repo folder:
    wsl -u root -- bash scripts/$(basename "$0")" ;;
  esac
  LOG="$REPO_DIR/$log_name"
  : > "$LOG"
  exec > >(tee -a "$LOG") 2>&1
  trap 'rc=$?; [ "$rc" -eq 0 ] || printf "\n[ERROR] Build failed (exit %s). Full log: %s\n" "$rc" "$LOG" >&2' EXIT
  echo "[*] Repo: $REPO_DIR   Log: $LOG"

  zwrt_log "[1/4] Build dependencies"
  zwrt_install_deps
  zwrt_pick_build_user

  local lock_file="$BUILD_HOME/.zwrt-build.lock"
  if command -v flock >/dev/null 2>&1; then
    exec 9>"$lock_file"
    if ! flock -n 9; then
      echo "[*] Another build is currently using $BUILD_DIR; waiting for lock $lock_file ..."
      flock 9
    fi
  fi

  zwrt_log "[2/4] ZWRT source"
  zwrt_as_builder zwrt_prepare_source

  zwrt_log "[3/4] Configure & build (this takes a while; first build downloads several GB)"
  zwrt_as_builder "$build_fn"

  zwrt_log "[4/4] Copying images into firmware/"
  "$collect_fn"
  zwrt_log "BUILD COMPLETE"
}
