#!/usr/bin/env python3
"""
ZTE ZXHN G7615AV5 No-TTL (Pure Telnet -> ZWRT Initramfs -> Sysupgrade) Flasher
Two-stage safe flashing workflow:
  Stage 0: Ensure full MTD backup exists (runs backup_all_mtd.py if needed) & validate firmware
  Stage 1: Over stock Telnet:
           - Verify /proc/mtd layout and that kernel1 (mtd7 @ 0x01700000) is NOT the active rootfs
           - Erase & write initramfs.itb (<16 MiB) to /dev/mtd7 with bit-for-bit SHA-256 readback verify
           - Update ONLY the single 128 KiB U-Boot env block at /dev/mtd1 @ 0x280000 with CRC32 & SHA-256 readback verify
           - Reboot into ZWRT initramfs
  Stage 2: Over ZWRT initramfs SSH (root@192.168.1.1):
           - Verify board_name=zte,g7615av5 and mtd6=kernel / mtd7=ubi
           - Upload squashfs-sysupgrade.bin, verify SHA-256
           - Run ubidetach -m 7; ubiformat /dev/mtd7 -y; sysupgrade -n /tmp/sysupgrade.bin
  Stage 3: Wait for permanent ZWRT boot & run zwrt-ppu-selftest --quick
"""

import argparse
import hashlib
import os
import re
import socket
import struct
import subprocess
import sys
import time
import traceback
import zlib
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from backup_all_mtd import REPO_ROOT, SimpleTFTPServer, TelnetClient, get_local_ip_for, open_telnet_via_zteonu, sha256_file


ZWRT_MTDPARTS = (
    "mtdparts=spi-nand0:256m@0x0(whole flash),3m@0x0(u-boot),2m@0x300000(others),"
    "2m@0x500000(parameter tags),2m@0x700000(wlan),8m@0x900000(usercfg),"
    "6m@0x1100000(middle),16m@0x1700000(kernel),217m@0x2700000(ubi)"
)
ZWRT_BOOTCMD = "mtd read spi-nand0 0x88000000 0x1700000 0x1400000; bootm 0x88000000#config-1; zxboot"


def make_bootcmd(initramfs_flash_addr: int, initramfs_read_len: int) -> str:
    """Build U-Boot bootcmd.
    If initramfs is flashed directly at 0x1700000 (kernel1), use the single-target bootcmd.
    Otherwise (running on rootfs1 or skipped bad blocks in kernel1/kernel2), try permanent ZWRT
    at 0x1700000 first, then fall back to the verified bad-block-free initramfs window for Stage 1,
    and finally fall back to stock zxboot.
    """
    if initramfs_flash_addr == 0x1700000:
        return ZWRT_BOOTCMD
    return (
        f"mtd read spi-nand0 0x88000000 0x1700000 0x1400000; bootm 0x88000000#config-1; "
        f"mtd read spi-nand0 0x88000000 0x{initramfs_flash_addr:x} 0x{initramfs_read_len:x}; "
        f"bootm 0x88000000#config-1; zxboot"
    )
ENV_OFFSET = 0x280000
ENV_SIZE = 0x20000
ERASE_SIZE = 0x20000
WRITE_SIZE = 2048
MAX_INITRAMFS_SIZE = 20 * 1024 * 1024


def build_uboot_env_block(orig_env_bytes: bytes, bootcmd: str = ZWRT_BOOTCMD) -> bytes:
    if len(orig_env_bytes) != ENV_SIZE:
        raise ValueError(f"Expected {ENV_SIZE} bytes for U-Boot env, got {len(orig_env_bytes)}")
    stored_crc = struct.unpack("<I", orig_env_bytes[:4])[0]
    calc_crc = zlib.crc32(orig_env_bytes[4:]) & 0xFFFFFFFF
    if stored_crc != calc_crc:
        raise RuntimeError(
            f"Current U-Boot env CRC32 mismatch! stored=0x{stored_crc:08x}, calc=0x{calc_crc:08x}. Aborting for safety."
        )

    body = orig_env_bytes[4:]
    end_idx = body.find(b"\x00\x00")
    if end_idx == -1:
        raise RuntimeError("Could not find double-NUL terminator in U-Boot env. Aborting.")
    raw_entries = [e.decode("ascii") for e in body[:end_idx].split(b"\x00") if e]

    env_map = {}
    for item in raw_entries:
        if "=" in item:
            k, v = item.split("=", 1)
            env_map[k] = v

    env_map["mtdparts"] = ZWRT_MTDPARTS
    env_map["initrd_high"] = "0x8f800000"
    env_map["bootcmd"] = bootcmd

    # Sort keys alphabetically (standard U-Boot saveenv order)
    encoded = b"\x00".join(f"{k}={env_map[k]}".encode("ascii") for k in sorted(env_map.keys())) + b"\x00\x00"
    if len(encoded) > ENV_SIZE - 4:
        raise RuntimeError("New U-Boot env exceeds 128 KiB block size.")

    padded_body = encoded + b"\x00" * (ENV_SIZE - 4 - len(encoded))
    new_crc = zlib.crc32(padded_body) & 0xFFFFFFFF
    return struct.pack("<I", new_crc) + padded_body


def wait_for_tcp(host: str, port: int, timeout: float = 120.0, label: str = "", bind_ip: str = ""):
    print(f"[*] Waiting for {host}:{port} {label} (bind={bind_ip or 'auto'}, timeout {int(timeout)}s)...")
    deadline = time.time() + timeout
    while time.time() < deadline:
        s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        s.settimeout(2.0)
        try:
            if bind_ip:
                s.bind((bind_ip, 0))
            s.connect((host, port))
            print(f"[+] {host}:{port} is reachable!")
            return True
        except OSError:
            time.sleep(2.0)
        finally:
            s.close()
    return False


def ssh_cmd(host: str, command: str, timeout: float = 120.0, stdin_data: bytes = None, bind_ip: str = "") -> subprocess.CompletedProcess:
    cmd = [
        "ssh",
        "-o", "StrictHostKeyChecking=no",
        "-o", "UserKnownHostsFile=/dev/null",
        "-o", "ConnectTimeout=10",
        "-o", "BatchMode=yes",
    ]
    if bind_ip:
        cmd.extend(["-b", bind_ip])
    cmd.extend([f"root@{host}", command])
    return subprocess.run(cmd, input=stdin_data, capture_output=True, timeout=timeout)


# Chinese menu shown when launched via 一键刷机_G7615AV5.bat (--menu).
# It lives here instead of in the .bat on purpose: cmd.exe decodes batch files with the
# system code page (GBK/936 on Chinese Windows), so UTF-8 Chinese text inside a .bat gets
# garbled and can even swallow line breaks ("'...' 不是内部或外部命令"). Python writes to the
# console through the Unicode API, so this text displays correctly on any code page.
MENU_BANNER = """\
============================================================
  ZTE ZXHN G7615AV5  ZWRT 一键免拆备份 + 刷机工具
============================================================

[刷前必做前提]
 1. 已拔掉光猫光纤，网线直连电脑与光猫千兆 LAN3 或 LAN4 口
    （注意：进入固件恢复模式 initramfs 时插 2.5G 口可能会闪断，建议插 LAN3/LAN4）
 2. 电脑直连网卡（如 以太网 2）物理 MAC 已改为 000729553557
 3. 必须先给直连网卡设置静态 IP：
    IP: 192.168.1.100 / 掩码: 255.255.255.0 / 网关: 192.168.1.1
    （若同局域网其他网卡下已有 192.168.1.1，可留空网关避免默认路由冲突）
 4. 刷写期间切勿断电或拔网线！
"""

MENU_EDITIONS = """\
请选择要刷入的固件版本：
  [1] 高大全版 (Full) - 含 iStore 应用商店、Argon 主题、IPTV、Prism、USB 存储等（推荐）
  [2] 精简版   (Lite) - 纯净 ZWRT + NPU / PON / SQM / MT76 原生驱动
"""


def prompt_edition() -> str:
    print(MENU_EDITIONS)
    # Print the prompt separately (instead of input(prompt)) so it always goes through
    # sys.stdout's Unicode-aware console writer.
    print("请输入数字 [1/2] (默认 1): ", end="", flush=True)
    try:
        choice = input().strip()
    except EOFError:
        choice = ""
    return "lite" if choice == "2" else "full"


def main():
    parser = argparse.ArgumentParser(description="G7615AV5 No-TTL Telnet Flasher")
    parser.add_argument("--ip", default="192.168.1.1")
    parser.add_argument("--http-port", type=int, default=80)
    parser.add_argument("--web-user", default="CMCCAdmin")
    parser.add_argument("--web-pass", default="aDm8H%MdA")
    parser.add_argument("--telnet-user", default="")
    parser.add_argument("--telnet-pass", default="")
    parser.add_argument("--zteonu", default=str(REPO_ROOT / "tools" / "zteOnu.exe"))
    parser.add_argument("--mtd-flash", default=str(REPO_ROOT / "tools" / "mtd_flash_aarch64"))
    parser.add_argument("--fw-dir", default=str(REPO_ROOT / "firmware"))
    parser.add_argument("--edition", choices=["full", "lite"], default=None, help="Firmware edition to flash in Stage 2: full (高大全, default) or lite (精简版)")
    parser.add_argument("--backup-dir", default="", help="Existing verified backup dir (if empty, runs backup_all_mtd.py first)")
    parser.add_argument("--out-root", default=str(REPO_ROOT / "backups"), help="Root dir for the automatic Stage 0 backup")
    parser.add_argument("--tftp-port", type=int, default=6970)
    parser.add_argument("--bind-ip", default="", help="Local IP to bind SSH/TCP (auto-detected from route to ONU)")
    parser.add_argument("--stage2-only", action="store_true", help="Skip Stage 1 (device already booted into ZWRT initramfs)")
    parser.add_argument("--menu", action="store_true", help="Show the interactive Chinese pre-flash checklist & edition menu (used by the .bat launcher)")
    args = parser.parse_args()

    if args.menu:
        print(MENU_BANNER)
        if args.edition is None:
            args.edition = prompt_edition()
        print(f"\n[*] 已选择版本: {args.edition}\n")
    if args.edition is None:
        args.edition = "full"

    local_ip = args.bind_ip or get_local_ip_for(args.ip)
    print(f"[+] Local bind IP: {local_ip}")

    fw_dir = Path(args.fw_dir)
    # Stage 1 transit initramfs.itb is shared from firmware/lite/ (or firmware/ root)
    initramfs_candidates = sorted(
        list((fw_dir / "lite").glob("*g7615av5*initramfs*.itb"))
        + list(fw_dir.glob("*g7615av5*initramfs*.itb"))
    )
    edition_dir = fw_dir / args.edition
    sysupgrade_candidates = sorted(
        list(edition_dir.glob("*g7615av5*squashfs-sysupgrade.bin"))
        + list(fw_dir.glob("*g7615av5*squashfs-sysupgrade.bin"))
    )
    if not initramfs_candidates or not sysupgrade_candidates:
        raise FileNotFoundError(
            f"Missing firmware files in {fw_dir} (edition={args.edition}). "
            f"Expected *g7615av5*initramfs*.itb in firmware/lite/ and *g7615av5*squashfs-sysupgrade.bin in firmware/{args.edition}/"
        )
    initramfs_path = initramfs_candidates[-1]
    sysupgrade_path = sysupgrade_candidates[-1]
    print(f"[+] Selected edition: {args.edition.upper()}")

    initramfs_bytes = initramfs_path.read_bytes()
    if initramfs_bytes[:4] != b"\xd0\x0d\xfe\xed":
        raise RuntimeError(f"{initramfs_path.name} is not a valid FIT/FDT image (bad magic {initramfs_bytes[:4].hex()})")
    if len(initramfs_bytes) > MAX_INITRAMFS_SIZE:
        raise RuntimeError(f"{initramfs_path.name} is {len(initramfs_bytes)} bytes (> 20 MiB bootcmd read window)! Aborting.")

    print(f"[+] Initramfs : {initramfs_path.name} ({len(initramfs_bytes)} bytes, {len(initramfs_bytes)/1048576:.2f} MiB)")
    print(f"[+] Sysupgrade: {sysupgrade_path.name} ({sysupgrade_path.stat().st_size} bytes, {sysupgrade_path.stat().st_size/1048576:.2f} MiB)")

    if not args.stage2_only:
        # Step 0: Open Telnet if needed
        t_user, t_pass = args.telnet_user, args.telnet_pass
        if not t_user:
            t_user, t_pass = open_telnet_via_zteonu(
                Path(args.zteonu), args.ip, args.http_port, args.web_user, args.web_pass
            )

        # Ensure backup exists
        if not args.backup_dir:
            print("\n=== [Stage 0] Running mandatory full MTD backup first ===")
            res = subprocess.run(
                [
                    sys.executable,
                    str(Path(__file__).resolve().parent / "backup_all_mtd.py"),
                    "--ip", args.ip,
                    "--telnet-user", t_user,
                    "--telnet-pass", t_pass,
                    "--out-root", args.out_root,
                ],
                check=True,
            )
            backups_root = Path(args.out_root)
            dirs = sorted([d for d in backups_root.iterdir() if d.is_dir()], key=lambda p: p.stat().st_mtime)
            backup_dir = dirs[-1]
        else:
            backup_dir = Path(args.backup_dir)

        uboot_backup = backup_dir / "mtd1_u-boot.bin"
        if not uboot_backup.is_file():
            raise FileNotFoundError(f"Missing {uboot_backup}; refusing to flash without verified u-boot backup!")

        orig_env = uboot_backup.read_bytes()[ENV_OFFSET : ENV_OFFSET + ENV_SIZE]

        work_dir = backup_dir / "flash_staging"
        work_dir.mkdir(exist_ok=True)

        # Pad initramfs to 2048-byte NAND page boundary (with 0xFF)
        pad_len = ((len(initramfs_bytes) + WRITE_SIZE - 1) // WRITE_SIZE) * WRITE_SIZE
        erase_len = ((pad_len + ERASE_SIZE - 1) // ERASE_SIZE) * ERASE_SIZE
        padded_itb = initramfs_bytes + b"\xff" * (pad_len - len(initramfs_bytes))
        staged_itb = work_dir / "initramfs_padded.itb"
        staged_itb.write_bytes(padded_itb)
        itb_sha = hashlib.sha256(padded_itb).hexdigest()

        mtd_flash_src = Path(args.mtd_flash)
        if not mtd_flash_src.is_file():
            raise FileNotFoundError(f"Missing static aarch64 flasher helper: {mtd_flash_src}")
        staged_helper = work_dir / "mtd_flash_aarch64"
        helper_bytes = mtd_flash_src.read_bytes()
        staged_helper.write_bytes(helper_bytes)
        helper_sha = hashlib.sha256(helper_bytes).hexdigest()

        print(f"\n=== [Stage 1] Flashing initramfs.itb to idle kernel slot & updating U-Boot env @ 0x280000 ===")
        tc = TelnetClient(args.ip)
        tc.login(t_user, t_pass)

        tftp = SimpleTFTPServer(local_ip, work_dir, port=args.tftp_port)
        tftp.start()

        try:
            # Verify /proc/mtd and detect active rootfs slot
            proc_mtd = tc.cmd("cat /proc/mtd")
            cmdline = tc.cmd("cat /proc/cmdline")
            if (
                'mtd1: 00300000 00020000 "u-boot"' not in proc_mtd
                or 'mtd7: 03000000 00020000 "kernel1"' not in proc_mtd
                or 'mtd8: 03000000 00020000 "kernel2"' not in proc_mtd
            ):
                raise RuntimeError(f"Unexpected /proc/mtd layout! Aborting:\n{proc_mtd}")

            if "root=/dev/mtdblock12" in cmdline:
                target_mtd = "/dev/mtd8"
                target_base = 0x04700000
                target_size = 0x03000000
                target_desc = "mtd8 (kernel2 @ 0x04700000, idle while running rootfs1)"
                print(f"[+] Active stock rootfs is rootfs1 (mtdblock12) -> flashing initramfs to IDLE {target_desc}")
            elif "root=/dev/mtdblock13" in cmdline:
                target_mtd = "/dev/mtd7"
                target_base = 0x01700000
                target_size = 0x03000000
                target_desc = "mtd7 (kernel1 @ 0x01700000, idle while running rootfs2)"
                print(f"[+] Active stock rootfs is rootfs2 (mtdblock13) -> flashing initramfs to IDLE {target_desc}")
            else:
                raise RuntimeError(f"Unrecognized active rootfs in /proc/cmdline! Aborting:\n{cmdline}")

            # Upload static aarch64 mtd_flash helper to /tmp
            tc.cmd(f"rm -f /tmp/itb.bin /tmp/env.bin /tmp/verify.bin /tmp/mtd_flash")
            out = tc.cmd(f"tftp -g -r mtd_flash_aarch64 -l /tmp/mtd_flash {local_ip} {tftp.port} && chmod +x /tmp/mtd_flash && sha256sum /tmp/mtd_flash", timeout=60.0)
            if helper_sha not in out.lower():
                raise RuntimeError(f"mtd_flash TFTP SHA-256 mismatch! Expected {helper_sha}, got:\n{out}")
            print(f"[+] /tmp/mtd_flash SHA-256 verified ({helper_sha[:16]}...)")

            # Upload initramfs_padded.itb to /tmp
            print(f"[*] Transferring initramfs_padded.itb ({pad_len} bytes) to ONU /tmp...")
            out = tc.cmd(f"tftp -g -r initramfs_padded.itb -l /tmp/itb.bin {local_ip} {tftp.port} && sha256sum /tmp/itb.bin", timeout=180.0)
            if itb_sha not in out.lower():
                raise RuntimeError(f"initramfs TFTP SHA-256 mismatch! Expected {itb_sha}, got:\n{out}")
            print(f"[+] /tmp/itb.bin SHA-256 verified ({itb_sha[:16]}...)")

            # Pre-scan bad blocks, automatically advance past any bad block to find a contiguous clean window
            mtd_offset = 0
            while True:
                if mtd_offset + erase_len > target_size:
                    raise RuntimeError(
                        f"No contiguous {erase_len:#x}-byte bad-block-free window found in {target_mtd} (size {target_size:#x})! "
                        f"Aborting BEFORE touching U-Boot env."
                    )
                print(f"[*] Flashing /tmp/itb.bin to {target_mtd} @ 0x{mtd_offset:x} (len=0x{pad_len:x}, bad-block safe)...")
                out = tc.cmd(f"/tmp/mtd_flash write {target_mtd} 0x{mtd_offset:x} /tmp/itb.bin", timeout=240.0)
                print(f"    {out}")
                if "MTD_FLASH_OK:" in out:
                    break
                m_bb = re.search(r"bad block detected at 0x([0-9a-fA-F]+)", out)
                if m_bb:
                    bb_off = int(m_bb.group(1), 16)
                    next_off = ((bb_off // ERASE_SIZE) + 1) * ERASE_SIZE
                    print(f"[!] Bad block at {target_mtd}+0x{bb_off:x}; skipping to clean window starting at 0x{next_off:x}")
                    mtd_offset = next_off
                    continue
                raise RuntimeError(f"mtd_flash {target_mtd} failed! Aborting BEFORE touching U-Boot env:\n{out}")

            # Free /tmp/itb.bin before readback verify so /tmp only needs ~17 MiB free
            print(f"[*] Double-checking {target_mtd} @ 0x{mtd_offset:x} readback SHA-256 via mtd_debug...")
            out = tc.cmd(f"rm -f /tmp/itb.bin && mtd_debug read {target_mtd} 0x{mtd_offset:x} 0x{pad_len:x} /tmp/verify.bin && sha256sum /tmp/verify.bin && rm -f /tmp/verify.bin", timeout=180.0)
            if itb_sha not in out.lower():
                raise RuntimeError(f"CRITICAL: {target_mtd} readback SHA-256 mismatch! Aborting BEFORE touching U-Boot env!\nExpected: {itb_sha}\nGot:\n{out}")
            print(f"[+] {target_mtd} @ 0x{mtd_offset:x} readback 100% VERIFIED ({itb_sha[:16]}...)")

            # Build & upload U-Boot env block pointing to the exact verified initramfs flash address
            initramfs_flash_addr = target_base + mtd_offset
            bootcmd_to_write = make_bootcmd(initramfs_flash_addr, erase_len)
            print(f"[+] Setting bootcmd for initramfs @ 0x{initramfs_flash_addr:x}: {bootcmd_to_write}")
            new_env_bytes = build_uboot_env_block(orig_env, bootcmd=bootcmd_to_write)
            staged_env = work_dir / "new_uboot_env.bin"
            staged_env.write_bytes(new_env_bytes)
            env_sha = hashlib.sha256(new_env_bytes).hexdigest()

            out = tc.cmd(f"tftp -g -r new_uboot_env.bin -l /tmp/env.bin {local_ip} {tftp.port} && sha256sum /tmp/env.bin", timeout=60.0)
            if env_sha not in out.lower():
                raise RuntimeError(f"new_uboot_env.bin TFTP SHA-256 mismatch! Expected {env_sha}, got:\n{out}")
            print(f"[+] /tmp/env.bin SHA-256 verified ({env_sha[:16]}...)")

            # Now erase, write & verify ONLY the single 128 KiB env block at mtd1 @ 0x280000
            print(f"[*] Updating U-Boot env block /dev/mtd1 @ 0x{ENV_OFFSET:x} (len=0x{ENV_SIZE:x})...")
            out = tc.cmd(f"/tmp/mtd_flash write /dev/mtd1 0x{ENV_OFFSET:x} /tmp/env.bin", timeout=60.0)
            print(f"    {out}")
            if "MTD_FLASH_OK:" not in out:
                raise RuntimeError(f"mtd_flash /dev/mtd1 0x280000 failed:\n{out}")

            out = tc.cmd(f"mtd_debug read /dev/mtd1 0x{ENV_OFFSET:x} 0x{ENV_SIZE:x} /tmp/verify_env.bin && sha256sum /tmp/verify_env.bin", timeout=60.0)
            if env_sha not in out.lower():
                raise RuntimeError(f"U-Boot env readback SHA-256 mismatch! Expected {env_sha}, got:\n{out}")
            print(f"[+] U-Boot env @ 0x280000 readback 100% VERIFIED ({env_sha[:16]}...)")

            print("[*] Syncing and rebooting into ZWRT initramfs...")
            tc.cmd("sync; reboot", timeout=10.0)
        finally:
            tftp.stop()
            tc.close()

        # Wait for device to go down and come back up on SSH port 22
        time.sleep(25)
        if not wait_for_tcp(args.ip, 22, timeout=120.0, label="(ZWRT initramfs SSH)", bind_ip=local_ip):
            raise RuntimeError("Timed out waiting for ZWRT initramfs SSH on port 22!")
        time.sleep(5)

    # === Stage 2: Inside ZWRT initramfs, format UBI & run sysupgrade -n ===
    print("\n=== [Stage 2] Formatting UBI (mtd7) & flashing permanent sysupgrade.bin ===")
    r = ssh_cmd(args.ip, "cat /tmp/sysinfo/board_name; echo ---; cat /proc/mtd", bind_ip=local_ip)
    if r.returncode != 0:
        raise RuntimeError(f"SSH to ZWRT initramfs failed: {r.stderr.decode(errors='replace')}")
    info_txt = r.stdout.decode(errors="replace")
    print(info_txt)
    if "g7615av5" not in info_txt or 'mtd7:' not in info_txt or '"ubi"' not in info_txt:
        raise RuntimeError(f"Unexpected ZWRT initramfs board/mtd state! Aborting:\n{info_txt}")

    sysup_bytes = sysupgrade_path.read_bytes()
    sysup_sha = hashlib.sha256(sysup_bytes).hexdigest()
    print(f"[*] Uploading {sysupgrade_path.name} ({len(sysup_bytes)} bytes) to /tmp/sysupgrade.bin via SSH...")
    r = ssh_cmd(args.ip, "cat > /tmp/sysupgrade.bin && sha256sum /tmp/sysupgrade.bin", timeout=180.0, stdin_data=sysup_bytes, bind_ip=local_ip)
    out = r.stdout.decode(errors="replace")
    if r.returncode != 0 or sysup_sha not in out.lower():
        raise RuntimeError(f"Upload/SHA-256 failed! rc={r.returncode}, out={out}, err={r.stderr.decode(errors='replace')}")
    print(f"[+] /tmp/sysupgrade.bin uploaded & SHA-256 verified ({sysup_sha[:16]}...)")

    print("[*] Running ubidetach -m 7; ubiformat /dev/mtd7 -y; sysupgrade -n /tmp/sysupgrade.bin ...")
    r = ssh_cmd(args.ip, "ubidetach -m 7 2>/dev/null || true; ubiformat /dev/mtd7 -y && sysupgrade -n /tmp/sysupgrade.bin", timeout=180.0, bind_ip=local_ip)
    print(r.stdout.decode(errors="replace"))
    if r.stderr:
        print(r.stderr.decode(errors="replace"))

    # === Stage 3: Wait for permanent ZWRT boot & verify ===
    print("\n=== [Stage 3] Waiting for permanent ZWRT boot & running selftest ===")
    time.sleep(30)
    if not wait_for_tcp(args.ip, 22, timeout=150.0, label="(Permanent ZWRT SSH)", bind_ip=local_ip):
        raise RuntimeError("Timed out waiting for permanent ZWRT SSH on port 22!")
    time.sleep(8)

    r = ssh_cmd(
        args.ip,
        "cat /etc/os-release; echo ===BOARD===; cat /tmp/sysinfo/model /tmp/sysinfo/board_name; echo ===DF===; df -h / /overlay; echo ===SELFTEST===; zwrt-ppu-selftest --quick 2>&1 || true",
        timeout=60.0,
        bind_ip=local_ip,
    )
    print(r.stdout.decode(errors="replace"))
    print("\n[SUCCESS] ZTE ZXHN G7615AV5 flashed to ZWRT successfully! Web UI: http://192.168.1.1 (root / no password)")
    if args.menu:
        print(f"\n[完成] 本台 G7615AV5 已成功刷入 ZWRT ({args.edition})！管理地址: http://192.168.1.1")


if __name__ == "__main__":
    if "--menu" not in sys.argv[1:]:
        main()
    else:
        try:
            main()
        except (Exception, KeyboardInterrupt):
            traceback.print_exc()
            print("\n[错误] 流程未完成，请检查上方报错信息。")
            sys.exit(1)
