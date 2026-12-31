#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# G7615AV5 #17. Leave the USB 3 socket empty throughout usb2 or restore.
# Changes only the SuperSpeed side until rebind/reboot. No storage I/O.
# The root hub setting is not proof of the speed negotiated by a device.

export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
sys=/sys
proc=/proc
ctrl=$sys/devices/platform/soc/15010000.usb3

fail() { echo "$*" >&2; exit 1; }
usage() { echo "Usage: sh g7615av5-usb-mode.sh [status|usb2|restore]" >&2; exit 2; }

[ "$#" -le 1 ] || usage
case ${1-status} in
	status) want= ;;
	usb2) want=1 ;;
	restore) want=0 ;;
	*) usage ;;
esac

tr '\000' '\n' < "$proc/device-tree/compatible" | grep -qx 'zte,g7615av5' ||
	fail "Requires a G7615AV5"
[ -d "$ctrl" ] && [ ! -L "$ctrl" ] || fail "USB 3 controller not found"
if [ -n "$want" ]; then
	exec 9< "$ctrl"
	flock -n 9 || fail "Controller lock unavailable"
fi

# Bus numbers may change. Require exactly one single-port hub of each type.
hs= ss=
for hub in "$ctrl"/usb[0-9]*; do
	n=${hub##*/usb}
	case "$n" in ''|0*|*[!0-9]*) fail "Unexpected USB bus" ;; esac
	intf=$hub/$n-0:1.0
	port=$intf/usb$n-port1
	for dir in "$hub" "$intf" "$port"; do
		[ -d "$dir" ] && [ ! -L "$dir" ] || fail "Unexpected root hub path"
	done
	set -- "$intf/usb$n"-port*
	[ "$#" -eq 1 ] && [ "$1" = "$port" ] || fail "Unexpected ports"
	read -r count < "$hub/maxchild" && [ "$count" = 1 ] || fail "Expected a single port"
	read -r speed < "$hub/speed" || fail "Cannot read root hub speed"
	case "$speed" in
		480) [ -z "$hs" ] || fail "Duplicate USB 2 hub"; hs=$port ;;
		5000|10000|20000) [ -z "$ss" ] || fail "Duplicate SuperSpeed hub"; ss=$port ;;
		*) fail "Unexpected root hub speed" ;;
	esac
done
[ -n "$hs" ] && [ -n "$ss" ] || fail "Missing companion hub"
[ "$(readlink -f "$hs/peer")" = "$ss" ] &&
	[ "$(readlink -f "$ss/peer")" = "$hs" ] || fail "USB ports are not paired"
attr=$ss/disable

read_mode() {
	[ -f "$attr" ] && [ ! -L "$attr" ] && read -r disabled < "$attr" ||
		fail "Cannot read SuperSpeed port setting"
	case "$disabled" in 0|1) ;; *) fail "Unexpected SuperSpeed port setting" ;; esac
}

# disable_store() disconnects a child. Check both buses, including devices
# still enumerating before their device symlink or disk node appears.
check_empty() {
	for p in "$hs" "$ss"; do
		IFS= read -r state < "$p/state" || fail "Cannot read port state"
		[ "$state" = 'not attached' ] || fail "USB 3 socket busy"
		for child in "$p/device" "${p%/*/*}"/[0-9]*-[1-9]*; do
			[ ! -e "$child" ] && [ ! -L "$child" ] || fail "USB 3 socket busy"
		done
	done
}

read_mode
if [ -n "$want" ]; then
	if [ "$want" = 1 ]; then
		read -r d < "$hs/disable" && [ "$d" = 0 ] || fail "USB 2 companion unavailable"
	fi
	check_empty
	if [ "$want" != "$disabled" ]; then
		printf '%s\n' "$want" > "$attr" || fail "Cannot set SuperSpeed port"
		read_mode
		[ "$disabled" = "$want" ] || fail "Setting did not take effect. Leave the socket empty"
	fi
fi
echo "superspeed_disable=$disabled"
for dev in "$ctrl"/usb[0-9]*/[0-9]*-[1-9]*; do
	[ -d "$dev" ] && [ ! -L "$dev" ] || continue
	read -r speed 2>/dev/null < "$dev/speed" || continue
	case "$speed" in 1.5|12|480|5000|10000|20000) echo "device_speed_mbps=$speed" ;; esac
done
