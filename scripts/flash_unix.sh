#!/usr/bin/env bash
set -euo pipefail

# Unified Linux / macOS launcher for ZTE ZXHN G7615AV5 backup and ZWRT flashing.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

BACKUP_ONLY=0
AUTO_BUILD_ZTEONU=0
NO_LOG=0
PASS_ARGS=()

usage() {
  cat <<'EOF'
Usage: flash_unix.sh [wrapper-options] [flash_g7615av5.py / backup_all_mtd.py options]

Linux / macOS launcher for ZTE ZXHN G7615AV5 backup & ZWRT flashing.

Wrapper Options:
  --backup-only         Run full MTD backup only (scripts/backup_all_mtd.py)
  --auto-build-zteonu   Auto-run scripts/build_zteonu.sh if zteOnu is missing
  --no-log              Do not tee output to a timestamped flash_*.log file
  -h, --help            Show this help message

Common Passthrough Options:
  --bind-ip <ip>        Local source IP on the NIC connected to the ONT (e.g. 192.168.1.100)
  --edition <full|lite> Firmware edition (default: full)
  --bootweb-only        Install experimental ZTE-BootWeb recovery console only
  --legacy-initramfs    Use recommended two-stage initramfs -> 217 MiB UBI flow
  --stage2-only         Skip Stage 0/1 (device already in BootWeb or initramfs)
  --skip-backup         Skip Stage 0 backup
  --web-user <user>     Stock ONT web super-admin user (default: CMCCAdmin)
  --web-pass <pass>     Stock ONT web super-admin password
  --telnet-user <user>  Existing Telnet username (skips zteOnu)
  --telnet-pass <pass>  Existing Telnet password
  --zteonu <path>       Custom zteOnu binary path
  --menu                Interactive Chinese checklist & mode selection (defaults to [3])

Examples:
  ./scripts/flash_unix.sh --auto-build-zteonu --legacy-initramfs --bind-ip 192.168.1.100
  ./scripts/flash_unix.sh --backup-only --bind-ip 192.168.1.100
  ./scripts/flash_unix.sh --legacy-initramfs --edition lite --bind-ip 192.168.1.100
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --backup-only)
      BACKUP_ONLY=1
      shift
      ;;
    --auto-build-zteonu)
      AUTO_BUILD_ZTEONU=1
      shift
      ;;
    --no-log)
      NO_LOG=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      PASS_ARGS+=("$1")
      shift
      ;;
  esac
done

for cmd in python3 ssh; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "[ERROR] Required command not found: $cmd" >&2
    exit 1
  fi
done

NEED_ZTEONU=1
for arg in "${PASS_ARGS[@]+"${PASS_ARGS[@]}"}"; do
  case "$arg" in
    --telnet-user|--stage2-only|--zteonu)
      NEED_ZTEONU=0
      ;;
  esac
done

if [[ "$NEED_ZTEONU" -eq 1 ]]; then
  RESOLVED_ZTEONU="$(python3 -c '
import sys
sys.path.insert(0, sys.argv[1])
from backup_all_mtd import resolve_default_zteonu
print(resolve_default_zteonu())
' "$SCRIPT_DIR")"

  if [[ ! -x "$RESOLVED_ZTEONU" ]]; then
    if [[ "$AUTO_BUILD_ZTEONU" -eq 1 ]]; then
      echo "[*] zteOnu not found at $RESOLVED_ZTEONU; building via scripts/build_zteonu.sh..."
      "$SCRIPT_DIR/build_zteonu.sh" -o "$RESOLVED_ZTEONU"
    else
      echo "[WARN] zteOnu binary not found at: $RESOLVED_ZTEONU"
      echo "       If Telnet is not already open (root/Zte521), build it first with:"
      echo "         ./scripts/build_zteonu.sh"
      echo "       Or re-run with --auto-build-zteonu"
    fi
  fi
fi

TARGET_PY="$SCRIPT_DIR/flash_g7615av5.py"
LOG_PREFIX="flash"
if [[ "$BACKUP_ONLY" -eq 1 ]]; then
  TARGET_PY="$SCRIPT_DIR/backup_all_mtd.py"
  LOG_PREFIX="backup"
fi

if [[ "$NO_LOG" -eq 1 ]]; then
  exec python3 -u "$TARGET_PY" "${PASS_ARGS[@]+"${PASS_ARGS[@]}"}"
fi

TS="$(date +%Y%m%d_%H%M%S)"
LOG_FILE="$REPO_ROOT/${LOG_PREFIX}_${TS}.log"
echo "[*] Logging output to: $LOG_FILE"
python3 -u "$TARGET_PY" "${PASS_ARGS[@]+"${PASS_ARGS[@]}"}" 2>&1 | tee "$LOG_FILE"
exit "${PIPESTATUS[0]}"
