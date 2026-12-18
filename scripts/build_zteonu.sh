#!/usr/bin/env bash
set -euo pipefail

# Build or cross-compile Septrum101/zteOnu with V3/2026 webFac protocol support
# for Linux or macOS. Defaults to commit 84ff7b43 because v0.1.3 lacks sendInfoV3.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

ZTEONU_REPO="${ZTEONU_REPO:-https://github.com/Septrum101/zteOnu.git}"
ZTEONU_REF="${ZTEONU_REF:-84ff7b43}"
TARGET_OS=""
TARGET_ARCH=""
OUT_PATH=""

usage() {
  cat <<'EOF'
Usage: build_zteonu.sh [options]

Build Septrum101/zteOnu (with V3/2026 webFac support) for Linux or macOS.

Options:
  --os <goos>        Target GOOS (e.g. linux, darwin). Default: host go env GOOS
  --arch <goarch>    Target GOARCH (e.g. amd64, arm64, 386). Default: host go env GOARCH
  --ref <git-ref>    Upstream commit/tag/branch (default: 84ff7b43)
  -o, --output PATH  Output binary path (default: tools/zteOnu-<os>-<arch>)
  -h, --help         Show this help message

Examples:
  ./scripts/build_zteonu.sh
  ./scripts/build_zteonu.sh --os linux --arch arm64
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --os)
      TARGET_OS="${2:?missing --os value}"
      shift 2
      ;;
    --arch)
      TARGET_ARCH="${2:?missing --arch value}"
      shift 2
      ;;
    --ref)
      ZTEONU_REF="${2:?missing --ref value}"
      shift 2
      ;;
    -o|--output)
      OUT_PATH="${2:?missing --output value}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "[ERROR] Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

for cmd in git go; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "[ERROR] Required command not found: $cmd" >&2
    exit 1
  fi
done

if [[ -z "$TARGET_OS" ]]; then
  TARGET_OS="$(go env GOOS)"
fi
if [[ -z "$TARGET_ARCH" ]]; then
  TARGET_ARCH="$(go env GOARCH)"
fi

if [[ -z "$OUT_PATH" ]]; then
  OUT_PATH="$REPO_ROOT/tools/zteOnu-${TARGET_OS}-${TARGET_ARCH}"
fi

mkdir -p "$(dirname "$OUT_PATH")"

TMP_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

echo "[*] Cloning $ZTEONU_REPO (ref=$ZTEONU_REF)..."
git clone --depth 10 "$ZTEONU_REPO" "$TMP_DIR/src"
git -C "$TMP_DIR/src" checkout "$ZTEONU_REF"

echo "[*] Building zteOnu for ${TARGET_OS}/${TARGET_ARCH} (CGO_ENABLED=0)..."
(
  cd "$TMP_DIR/src"
  CGO_ENABLED=0 GOOS="$TARGET_OS" GOARCH="$TARGET_ARCH" \
    go build -trimpath -o "$OUT_PATH" .
)
chmod 0755 "$OUT_PATH"

if command -v go >/dev/null 2>&1 && go tool nm "$OUT_PATH" 2>/dev/null | grep "sendInfoV3" >/dev/null; then
  echo "[+] Verified V3/2026 protocol support (sendInfoV3 symbol present)"
elif command -v strings >/dev/null 2>&1 && strings "$OUT_PATH" | grep "sendInfoV3" >/dev/null; then
  echo "[+] Verified V3/2026 protocol support (sendInfoV3 present)"
else
  echo "[ERROR] Built binary is missing sendInfoV3 (V3/2026 protocol)! Check --ref $ZTEONU_REF." >&2
  exit 1
fi

if command -v file >/dev/null 2>&1; then
  file "$OUT_PATH"
fi

if command -v sha256sum >/dev/null 2>&1; then
  sha256sum "$OUT_PATH"
elif command -v shasum >/dev/null 2>&1; then
  shasum -a 256 "$OUT_PATH"
fi

echo "[SUCCESS] zteOnu built at: $OUT_PATH"
