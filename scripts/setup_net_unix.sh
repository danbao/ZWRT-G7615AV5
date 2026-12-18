#!/usr/bin/env bash
set -euo pipefail

# Configure or restore the direct Ethernet interface on Linux / macOS for ONT flashing.
# Safe by default: runs in --dry-run mode unless --apply or --restore is specified.

IFACE=""
NM_CONN=""
MACOS_SERVICE=""
IP_CIDR="192.168.1.100/24"
CLONE_MAC="00:07:29:55:35:57"
SET_MAC=1
MODE="dry-run"
ACTION="apply"

usage() {
  cat <<'EOF'
Usage: setup_net_unix.sh --iface <name> [options]

Prepare or restore the direct Ethernet NIC for ZTE G7615AV5 flashing on Linux/macOS.
By default this script runs in --dry-run mode and only prints commands.

Options:
  --iface <name>     Ethernet interface name (e.g. eth0, enp3s0, en0, en5)
  --conn <name>      Linux NetworkManager connection name (default: auto-detect for --iface)
  --service <name>   macOS network service name (default: auto-detect from --iface)
  --ip <cidr>        Static IPv4 CIDR (default: 192.168.1.100/24)
  --mac <mac>        Cloned MAC for ZTE webFac V3 (default: 00:07:29:55:35:57)
  --no-mac           Do not change the interface MAC address
  --apply            Actually apply the flashing configuration (default is --dry-run)
  --restore          Restore DHCP and original hardware MAC (combine with --apply or --dry-run)
  --dry-run          Print commands without modifying the system (default)
  -h, --help         Show this help message

Examples:
  ./scripts/setup_net_unix.sh --iface eth0
  ./scripts/setup_net_unix.sh --iface eth0 --apply
  ./scripts/setup_net_unix.sh --iface eth0 --restore --apply
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --iface)
      IFACE="${2:?missing --iface value}"
      shift 2
      ;;
    --conn)
      NM_CONN="${2:?missing --conn value}"
      shift 2
      ;;
    --service)
      MACOS_SERVICE="${2:?missing --service value}"
      shift 2
      ;;
    --ip)
      IP_CIDR="${2:?missing --ip value}"
      shift 2
      ;;
    --mac)
      CLONE_MAC="${2:?missing --mac value}"
      shift 2
      ;;
    --no-mac)
      SET_MAC=0
      shift
      ;;
    --apply)
      MODE="apply"
      shift
      ;;
    --restore)
      ACTION="restore"
      shift
      ;;
    --dry-run)
      MODE="dry-run"
      shift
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

if [[ -z "$IFACE" ]]; then
  echo "[ERROR] --iface is required." >&2
  usage >&2
  exit 2
fi

if [[ "$IP_CIDR" != */* ]]; then
  IP_CIDR="${IP_CIDR}/24"
fi
IP_ADDR="${IP_CIDR%/*}"
PREFIX_LEN="${IP_CIDR#*/}"

prefix_to_netmask() {
  local bits="$1" mask="" i octet
  for i in 1 2 3 4; do
    if (( bits >= 8 )); then
      octet=255
      bits=$((bits - 8))
    elif (( bits > 0 )); then
      octet=$((256 - (1 << (8 - bits))))
      bits=0
    else
      octet=0
    fi
    mask="${mask:+${mask}.}${octet}"
  done
  printf '%s\n' "$mask"
}

run_cmd() {
  printf '[CMD] '
  printf '%q ' "$@"
  printf '\n'
  if [[ "$MODE" == "apply" ]]; then
    "$@"
  fi
}

SUDO=()
if [[ "$(id -u)" -ne 0 ]]; then
  SUDO=(sudo)
fi

OS_NAME="$(uname -s)"
echo "[*] OS=$OS_NAME iface=$IFACE action=$ACTION mode=$MODE"

if [[ "$OS_NAME" == "Linux" ]]; then
  if command -v nmcli >/dev/null 2>&1 && systemctl is-active --quiet NetworkManager 2>/dev/null; then
    if [[ -z "$NM_CONN" ]]; then
      NM_CONN="$(nmcli -t -f NAME,DEVICE con show --active 2>/dev/null | awk -F: -v dev="$IFACE" '$2 == dev {print $1; exit}')"
      if [[ -z "$NM_CONN" ]]; then
        NM_CONN="$(nmcli -t -f NAME,TYPE,DEVICE con show 2>/dev/null | awk -F: -v dev="$IFACE" '$2 == "802-3-ethernet" && ($3 == dev || $3 == "") {print $1; exit}')"
      fi
    fi
    if [[ -z "$NM_CONN" ]]; then
      echo "[ERROR] Could not determine NetworkManager connection for $IFACE; pass --conn <name>." >&2
      exit 1
    fi
    echo "[*] Using NetworkManager connection: $NM_CONN"
    if [[ "$ACTION" == "apply" ]]; then
      if [[ "$SET_MAC" -eq 1 ]]; then
        run_cmd "${SUDO[@]}" nmcli con modify "$NM_CONN" \
          802-3-ethernet.cloned-mac-address "$CLONE_MAC" \
          ipv4.method manual \
          ipv4.addresses "$IP_CIDR" \
          ipv4.gateway "" \
          ipv4.routes "" \
          ipv4.dns "" \
          ipv4.never-default yes \
          ipv4.ignore-auto-dns yes
      else
        run_cmd "${SUDO[@]}" nmcli con modify "$NM_CONN" \
          ipv4.method manual \
          ipv4.addresses "$IP_CIDR" \
          ipv4.gateway "" \
          ipv4.routes "" \
          ipv4.dns "" \
          ipv4.never-default yes \
          ipv4.ignore-auto-dns yes
      fi
      run_cmd "${SUDO[@]}" nmcli con up "$NM_CONN"
    else
      run_cmd "${SUDO[@]}" nmcli con modify "$NM_CONN" \
        802-3-ethernet.cloned-mac-address "" \
        ipv4.method auto \
        ipv4.addresses "" \
        ipv4.gateway "" \
        ipv4.routes "" \
        ipv4.dns "" \
        ipv4.never-default no \
        ipv4.ignore-auto-dns no
      run_cmd "${SUDO[@]}" nmcli con up "$NM_CONN"
    fi
  else
    echo "[*] NetworkManager not active; using iproute2 commands"
    if [[ "$ACTION" == "apply" ]]; then
      run_cmd "${SUDO[@]}" ip link set dev "$IFACE" down
      if [[ "$SET_MAC" -eq 1 ]]; then
        run_cmd "${SUDO[@]}" ip link set dev "$IFACE" address "$CLONE_MAC"
      fi
      run_cmd "${SUDO[@]}" ip addr flush dev "$IFACE"
      run_cmd "${SUDO[@]}" ip addr add "$IP_CIDR" dev "$IFACE"
      run_cmd "${SUDO[@]}" ip link set dev "$IFACE" up
    else
      run_cmd "${SUDO[@]}" ip addr flush dev "$IFACE"
      echo "[NOTE] Run your DHCP client (e.g. dhclient $IFACE) and restore hardware MAC or reboot if needed."
    fi
  fi
elif [[ "$OS_NAME" == "Darwin" ]]; then
  if [[ -z "$MACOS_SERVICE" ]]; then
    MACOS_SERVICE="$(
      networksetup -listallhardwareports 2>/dev/null | awk -v dev="$IFACE" '
        /^Hardware Port: / { sub(/^Hardware Port: /, ""); port=$0 }
        /^Device: / { sub(/^Device: /, ""); if ($0 == dev) { print port; exit } }
      '
    )"
  fi
  if [[ -z "$MACOS_SERVICE" ]]; then
    echo "[ERROR] Could not resolve macOS network service for $IFACE; pass --service \"<name>\"." >&2
    exit 1
  fi
  NETMASK="$(prefix_to_netmask "$PREFIX_LEN")"
  echo "[*] Using macOS network service: $MACOS_SERVICE (netmask=$NETMASK)"
  if [[ "$ACTION" == "apply" ]]; then
    # Omit router parameter intentionally so the primary Wi-Fi/LAN default route stays untouched
    run_cmd "${SUDO[@]}" networksetup -setmanual "$MACOS_SERVICE" "$IP_ADDR" "$NETMASK"
    if [[ "$SET_MAC" -eq 1 ]]; then
      echo "[NOTE] Some macOS USB-C Ethernet adapters ignore 'ifconfig ether'; test first or pass --no-mac if it errors."
      run_cmd "${SUDO[@]}" ifconfig "$IFACE" ether "$CLONE_MAC"
    fi
  else
    run_cmd "${SUDO[@]}" networksetup -setdhcp "$MACOS_SERVICE"
    echo "[NOTE] Re-plugging a USB Ethernet adapter or rebooting restores its factory hardware MAC on macOS."
  fi
else
  echo "[ERROR] Unsupported OS: $OS_NAME" >&2
  exit 1
fi

if [[ "$MODE" == "dry-run" ]]; then
  echo "[DRY-RUN] No changes made. Re-run with --apply to execute."
fi
