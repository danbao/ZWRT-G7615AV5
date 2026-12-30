#!/usr/bin/env python3
"""Write the stock partitions kernel2 / osgi1 / osgi2 / plugin_data back through ZTE-BootWeb.

Why not the web page of BootWeb v2.0 / 2.0b:
  * It numbers the partitions one lower than the stock system (its mtd7 is
    kernel2, the backup file is mtd8_kernel2.bin), so the file of kernel1 fits
    the row of kernel2 without a warning.
  * BootWeb stores a file block by block into the good blocks. The backup of
    backup_all_mtd.py keeps the bad blocks in place, as 128 KiB of zeros. With
    a bad block in the partition the upload is refused ("有效容量不足"), or, if
    the end of the file is empty, the data behind the bad block moves by one.

This script picks the files by partition name, checks that they hold stock data,
takes the bad blocks out and compares the result with the number of good blocks
BootWeb counts right now. All four partitions have to pass before the first one
is erased. Without --write nothing is written.

Usage: restore_stock_bootweb.py --backup-dir backups\\G7615AV5_... [--write]
"""
import argparse
import hashlib
import json
import re
import struct
import sys
import zlib
from pathlib import Path

from flash_g7615av5 import bootweb_http_request, probe_bootweb_info, resolve_bind_ip

BLOCK = 0x20000
FF_BLOCK = b"\xff" * BLOCK
SIZES = {"kernel2": 0x3000000, "osgi1": 0x2C00000, "osgi2": 0x2C00000, "plugin_data": 0x3100000}
VOLUMES = {"osgi1": b"osgi_ubifs", "osgi2": b"osgi_ubifs", "plugin_data": b"plugin_ubifs"}
KNOWN_VERSIONS = ("v2.0", "2.0b", "2.0c")
MAX_BAD_BLOCKS = 40      # SPI-NAND of this size: at least 2008 of 2048 blocks are good. More zero blocks are lost data.

SLOT_MAGIC = bytes.fromhex("999999994444444455555555aaaaaaaa")
SLOT_ROOTFS = 0x540000   # start of the JFFS2 rootfs in a kernel slot
JFFS2_MAGIC = b"\x85\x19"
UBI_LAYOUT_VOLUME = 0x7FFFEFFF


class CheckError(Exception):
    pass


def ubi_crc(data: bytes) -> int:
    return zlib.crc32(data) ^ 0xFFFFFFFF


def split_good_blocks(data: bytes) -> tuple[list[bytes], int]:
    """The stock kernel reads a bad block as zeros; no stock data block is all zero."""
    blocks = [data[i : i + BLOCK] for i in range(0, len(data), BLOCK)]
    good = [b for b in blocks if any(b)]
    return good, len(blocks) - len(good)


def check_slot(blocks: list[bytes]) -> tuple[list[bytes], str]:
    """Returns the blocks of the firmware image in a kernel slot and how it was verified."""
    head = blocks[0] if blocks else b""
    if head[:16] != SLOT_MAGIC:
        raise CheckError("开头不是原厂内核头（可能是装过 BootWeb、重建 UBI 之后才做的备份）")
    if zlib.crc32(head[0x114:0x1E0]) != struct.unpack_from("<I", head, 0x1E0)[0]:
        raise CheckError("原厂内核头的 CRC 不对")
    if not head[0x180:].startswith(b"ZXHN G7615AV5 "):
        raise CheckError("不是 G7615AV5 的原厂固件")
    size, offset, crc = struct.unpack_from("<III", head, 0x148)
    total = size + offset
    if total <= SLOT_ROOTFS or total % BLOCK or total // BLOCK > len(blocks):
        raise CheckError("原厂内核头里的长度不对，或者文件里缺数据块")
    image = blocks[: total // BLOCK]
    version = head[0x180:0x1A0].split(b"\0")[0].decode("ascii", "replace")
    if zlib.crc32(b"".join(image)[offset:total]) == crc:
        return image, f"{version}，整个镜像 CRC 正确"
    # The CRC covers the encrypted image. The slot that is running has its rootfs decrypted in place.
    if all(b.startswith(JFFS2_MAGIC) for b in image[SLOT_ROOTFS // BLOCK :]):
        return image, f"{version}，备份时正在运行的那一份（头部 CRC 和 rootfs 逐块检查正确，内核部分没有可比的校验值）"
    raise CheckError("固件镜像 CRC 不对（文件损坏，或者少了数据块）")


def check_ubi(name: str, blocks: list[bytes]) -> tuple[int, str]:
    """Returns how many blocks the volumes need."""
    used = reserved = 0
    volume = None
    for no, b in enumerate(blocks):
        if b == FF_BLOCK:
            continue
        if b[:4] != b"UBI#" or ubi_crc(b[:60]) != struct.unpack_from(">I", b, 60)[0]:
            raise CheckError(f"第 {no} 个有效块不是 UBI 数据")
        vid_off, data_off = struct.unpack_from(">II", b, 16)
        if b[vid_off : vid_off + 4] != b"UBI!":
            continue
        used += 1
        if volume is None and struct.unpack_from(">I", b, vid_off + 8)[0] == UBI_LAYOUT_VOLUME:
            reserved = struct.unpack_from(">I", b, data_off)[0]
            volume = b[data_off + 16 : data_off + 144].split(b"\0")[0]
    if volume is None:
        raise CheckError("UBI 里没有卷表（可能是重建 UBI 之后才做的备份）")
    if volume != VOLUMES[name]:
        raise CheckError(f"UBI 里的卷是 {volume.decode('ascii', 'replace')!r}，不是原厂的 {VOLUMES[name].decode()!r}")
    # layout volume (2), wear levelling and atomic LEB change (1 each)
    return max(reserved + 4, used), f"原厂 UBI（{volume.decode()}），{used} 块有数据"


def ubi_block_is_empty(b: bytes) -> bool:
    """Erased, or only the erase counter header in front of the volume header."""
    start = struct.unpack_from(">I", b, 16)[0] if b[:4] == b"UBI#" else 0
    return b[start:] == FF_BLOCK[start:]


class Partition:
    def __init__(self, name: str, data: bytes):
        self.name = name
        if not data or len(data) % BLOCK or len(data) > SIZES[name]:
            raise CheckError(f"文件长度 {len(data)} 不对，应为 {SIZES[name]} 字节")
        blocks, self.bad_in_file = split_good_blocks(data)
        # A file that BootWeb itself produced leaves the bad blocks out: it is as long as the good blocks.
        self.short_blocks = len(data) // BLOCK if len(data) != SIZES[name] else 0
        if self.short_blocks:
            self.bad_in_file += SIZES[name] // BLOCK - self.short_blocks
        if self.bad_in_file > MAX_BAD_BLOCKS:
            raise CheckError(f"有 {self.bad_in_file} 块全是 0 或者缺失，不可能都是坏块，文件不完整")
        if name == "kernel2":
            self.blocks, self.note = check_slot(blocks)
            self.min_blocks = len(self.blocks)
        else:
            self.blocks = blocks
            self.min_blocks, self.note = check_ubi(name, blocks)

    def image_for(self, good_blocks: int) -> bytes:
        """The upload: exactly one block for every good block of the partition."""
        if self.short_blocks and self.short_blocks != good_blocks:
            raise CheckError(f"文件比分区短，又和现在的好块数（{good_blocks}）对不上，可能不完整")
        if good_blocks < self.min_blocks:
            raise CheckError(f"现在只有 {good_blocks} 个好块，原厂数据至少要 {self.min_blocks} 个")
        blocks = list(self.blocks)
        # More bad blocks than at backup time: only empty blocks may go. UBI does not care about positions.
        for i in range(len(blocks) - 1, -1, -1):
            if len(blocks) <= good_blocks:
                break
            if self.name != "kernel2" and ubi_block_is_empty(blocks[i]):
                del blocks[i]
        if len(blocks) > good_blocks:
            raise CheckError(f"现在只有 {good_blocks} 个好块，放不下备份里的 {len(blocks)} 块数据")
        return b"".join(blocks) + FF_BLOCK * (good_blocks - len(blocks))


def find_file(backup_dir: Path, name: str) -> Path:
    found = [p for p in backup_dir.iterdir() if re.fullmatch(rf"mtd\d+_{name}\.bin", p.name)]
    if len(found) != 1:
        raise CheckError(f"备份目录里应该正好有一个 mtd*_{name}.bin，找到 {len(found)} 个")
    return found[0]


def check_sha256(backup_dir: Path, path: Path, data: bytes) -> None:
    sums = backup_dir / "SHA256SUMS.txt"
    if not sums.is_file():
        return
    for line in sums.read_text(encoding="utf-8").splitlines():
        digest, _, fname = line.partition("  ")
        if fname.strip() == path.name and digest.strip().lower() != hashlib.sha256(data).hexdigest():
            raise CheckError("和备份时记录的 SHA-256 不一致，文件被改过或损坏")


def restore_request(ip: str, idx: int, body: bytes, bind_ip: str, progress: bool = False) -> dict:
    code, _, resp = bootweb_http_request(
        ip, "POST", f"/api/restore_mtd?mtd={idx}", body=body, timeout=300.0, bind_ip=bind_ip, show_progress=progress
    )
    if code != 200:
        raise RuntimeError(f"BootWeb 返回 HTTP {code}")
    return json.loads(resp.decode("utf-8", errors="replace"))


def query_good_blocks(ip: str, idx: int, name: str, bind_ip: str) -> int:
    """One byte never fits: BootWeb compares the length before it erases and answers with the size it expects."""
    msg = str(restore_request(ip, idx, b"\0", bind_ip).get("msg", ""))
    m = re.search(rf"mtd{idx} \({name}\).*期望 (\d+) 字节", msg)
    if not m or int(m.group(1)) % BLOCK or not 0 < int(m.group(1)) <= SIZES[name]:
        raise CheckError(f"BootWeb 的回答看不懂：{msg}")
    return int(m.group(1)) // BLOCK


def print_slot(backup_dir: Path) -> None:
    try:
        cmdline = (backup_dir / "proc_cmdline.txt").read_text(encoding="utf-8", errors="replace")
    except OSError:
        return
    if "root=/dev/mtdblock12" in cmdline:
        print("[i] 备份时原厂运行的是第 1 套（kernel1 + osgi1），kernel2 / osgi2 是备用的一套。")
    elif "root=/dev/mtdblock13" in cmdline:
        print("[i] 备份时原厂运行的是第 2 套（kernel2 + osgi2）。kernel2 和 osgi2 没有还原成功之前，不要卸载 BootWeb。")


def main() -> int:
    ap = argparse.ArgumentParser(description="通过 BootWeb 还原 G7615AV5 的原厂分区（默认只检查，不写入）")
    ap.add_argument("--backup-dir", required=True, help="这台机器自己的备份目录（backups\\G7615AV5_...）")
    ap.add_argument("--ip", default="192.168.1.1")
    ap.add_argument("--bind-ip", default="", help="本机网卡 IP，例如 192.168.1.100")
    ap.add_argument("--only", default=",".join(SIZES), help="只处理这些分区，逗号分隔（默认全部四个）")
    ap.add_argument("--write", action="store_true", help="检查全部通过后写入闪存")
    args = ap.parse_args()
    try:
        args.bind_ip = resolve_bind_ip(args.bind_ip, args.ip)
    except OSError:
        pass  # no network: the BootWeb check below reports it

    backup_dir = Path(args.backup_dir)
    names = [n.strip() for n in args.only.split(",") if n.strip()]
    if not backup_dir.is_dir() or not names or any(n not in SIZES for n in names):
        ap.error("备份目录不存在，或者 --only 里有不认识的分区名")

    print(f"=== 1. 检查备份文件（{backup_dir}）===")
    parts, failed = {}, False
    for name in names:
        label = name
        try:
            path = find_file(backup_dir, name)
            label = path.name
            data = path.read_bytes()
            check_sha256(backup_dir, path, data)
            parts[name] = Partition(name, data)
            print(f"[OK] {label}：{parts[name].note}；备份里有 {parts[name].bad_in_file} 个坏块")
        except (CheckError, OSError) as e:
            failed = True
            print(f"[X]  {label}：{e}")
    print_slot(backup_dir)

    print("\n=== 2. 检查 BootWeb ===")
    info = probe_bootweb_info(args.ip, bind_ip=args.bind_ip, timeout=5.0)
    if info is None:
        print(f"[X]  http://{args.ip}/ 不是 BootWeb，或者连不上。没有写入任何数据。")
        return 1
    if "G7615AV5" not in str(info.get("model")) or info.get("version") not in KNOWN_VERSIONS:
        print(f"[X]  没有验证过的机型或版本：{info.get('model')} / {info.get('version')}。没有写入任何数据。")
        return 1
    table = {p.get("name"): p for p in info.get("parts") or []}
    images = {}
    for name, part in parts.items():
        try:
            entry = table.get(name)
            if not entry or int(entry["size"]) != SIZES[name]:
                raise CheckError("BootWeb 的分区表和 G7615AV5 不一致")
            idx = int(entry["idx"])
            good = query_good_blocks(args.ip, idx, name, args.bind_ip)
            images[name] = (idx, part.image_for(good))
            bad = SIZES[name] // BLOCK - good
            print(f"[OK] {name}：共 {SIZES[name] // BLOCK} 块，现在有 {bad} 个坏块，数据放得下")
            if part.bad_in_file > bad:
                print("     [!] 备份里的坏块比现在多。如果备份目录里没有 SHA256SUMS.txt，文件可能不完整，先把输出发到 issue。")
        except (CheckError, OSError, RuntimeError, ValueError) as e:
            failed = True
            print(f"[X]  {name}：{e}")

    if failed:
        print("\n有分区没通过检查，没有写入任何数据。请不要重启，也不要点「卸载 BootWeb」，把上面的输出发到 issue。")
        return 1
    if not args.write:
        print("\n检查全部通过，没有写入任何数据。加上 --write 再运行一次就开始还原。")
        return 0

    print("\n=== 3. 还原 ===")
    print("接下来会擦写 " + "、".join(images) + "。中途不要断电、不要拔网线、不要关网页或重启。")
    if input("输入 yes 开始：").strip().lower() != "yes":
        print("已取消，没有写入任何数据。")
        return 1
    for name, (idx, image) in images.items():
        print(f"[*] {name}（{len(image)} 字节）")
        try:
            reply = restore_request(args.ip, idx, image, args.bind_ip, progress=True)
        except (OSError, RuntimeError, ValueError) as e:
            reply = {"ok": False, "msg": f"没有收到结果（{e}）；先确认 BootWeb 网页还能打开，再重新运行本脚本"}
        print(f"    BootWeb: {reply.get('msg')}")
        if reply.get("ok") is not True:
            print("\n[X] 还原没有完成。设备保持通电，不要重启，也不要点「卸载 BootWeb」，把上面的输出发到 issue。")
            return 1
    print("\n[完成] " + "、".join(images) + " 已写回，BootWeb 已逐页回读校验。")
    if set(images) == set(SIZES):
        print("现在可以在 BootWeb 网页点「卸载 BootWeb 并恢复原厂引导」，设备会自动重启进原厂。")
    else:
        print("只还原了一部分分区，先确认其余分区不需要还原，再卸载 BootWeb。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
