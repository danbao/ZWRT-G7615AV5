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
import os
import re
import stat
import struct
import sys
import zlib
from pathlib import Path

from flash_g7615av5 import WRITE_SIZE, bootweb_http_request, probe_bootweb_info, resolve_bind_ip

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


# Linux drivers/mtd/ubi/ubi-media.h and vtbl.c. With 128 KiB eraseblocks
# the layout holds the full 128 records, including CRC-protected empty slots.
VTBL_RECORD = 172
VTBL_SLOTS = 128
VTBL_BYTES = VTBL_RECORD * VTBL_SLOTS


def header_ok(header: bytes, magic: bytes) -> bool:
    return (len(header) == 64 and header[:4] == magic and header[4] == 1
            and ubi_crc(header[:60]) == int.from_bytes(header[60:], "big"))


def layout_offsets_ok(vid: int, data: int) -> bool:
    # The VID may be in a subpage. Data follows at the next complete page.
    start = (vid + 64 + WRITE_SIZE - 1) // WRITE_SIZE * WRITE_SIZE
    return 64 <= vid and vid % 4 == 0 and data == start and data + VTBL_BYTES <= BLOCK


def record_name(record: bytes) -> bytes:
    if ubi_crc(record[:-4]) != int.from_bytes(record[-4:], "big"):
        raise CheckError("校验异常")
    if record[:4] == b"\0" * 4:
        if any(record[:-4]):
            raise CheckError("字段异常")
        return b""
    length = int.from_bytes(record[14:16], "big")
    if not 1 <= length <= 127 or record[16 + length] or b"\0" in record[16:16 + length]:
        raise CheckError("字段异常")
    return bytes(record[16:16 + length])


def check_volume_table(name: str, table: bytes, leb_size: int) -> int:
    names = set()
    total = 0
    for index in range(VTBL_SLOTS):
        record = table[index * VTBL_RECORD:(index + 1) * VTBL_RECORD]
        try:
            volume = record_name(record)
        except CheckError as exc:
            raise CheckError(f"UBI 卷表记录 {index} {exc}") from exc
        if index == 0 and volume != VOLUMES[name]:
            label = volume.decode("ascii") if volume in (b"", b"kernel", b"rootfs", b"rootfs_data") else "其他"
            raise CheckError(f"UBI 里的卷是 {label!r}，不是原厂的 {VOLUMES[name].decode()!r}")
        if not volume:
            continue
        reserved, alignment, pad, kind, updating = struct.unpack_from(">IIIBB", record)
        if (volume in names or not 1 <= alignment <= leb_size
                or (alignment != 1 and alignment % WRITE_SIZE) or pad != leb_size % alignment
                or kind not in (1, 2) or updating):
            raise CheckError(f"UBI 卷表记录 {index} 异常或更新未完成")
        names.add(volume)
        total += reserved
    return total


def check_ubi(name: str, blocks: list[bytes]) -> tuple[int, str]:
    """Require unambiguous stock layout evidence before contacting BootWeb."""
    used = 0
    offsets = table = None
    image_seq = 0
    seen = set()
    for no, b in enumerate(blocks):
        if b == FF_BLOCK:
            continue
        if not header_ok(b[:64], b"UBI#"):
            raise CheckError(f"第 {no} 个有效块不是 UBI 数据")
        vid, data, seq = struct.unpack_from(">III", b, 16)
        # Older EC headers may use sequence zero. Check even unmapped PEBs.
        if image_seq and seq and image_seq != seq:
            raise CheckError("同一分区出现不同的 UBI 镜像序号")
        image_seq = image_seq or seq
        if not layout_offsets_ok(vid, data) or (offsets and offsets != (vid, data)):
            raise CheckError(f"第 {no} 个有效块的 UBI 偏移异常")
        offsets = (vid, data)
        header = b[vid:vid + 64]
        if header == b"\xff" * 64:
            continue
        if not header_ok(header, b"UBI!"):
            raise CheckError(f"第 {no} 个有效块的 UBI VID 头异常")
        used += 1
        volume, lnum = struct.unpack_from(">II", header, 8)
        key = (volume, lnum, struct.unpack_from(">Q", header, 40)[0])
        if key in seen:
            raise CheckError("UBI 逻辑块和序号重复")
        seen.add(key)
        if volume != UBI_LAYOUT_VOLUME:
            continue
        # The layout is a dynamic internal volume with UBI_COMPAT_REJECT.
        if lnum not in (0, 1) or header[5] != 1 or header[7] != 5:
            raise CheckError(f"第 {no} 个有效块的 UBI 卷表头异常")
        size, used_ebs, pad, crc = struct.unpack_from(">IIII", header, 20)
        copied = header[6]
        if (used_ebs or pad or copied not in (0, 1)
                or (not copied and (size or crc))
                or (copied and (not VTBL_BYTES <= size <= BLOCK - data or ubi_crc(b[data:data + size]) != crc))):
            raise CheckError(f"第 {no} 个有效块的 UBI 卷表数据异常")
        candidate = b[data:data + VTBL_BYTES]
        if table is not None and candidate != table:
            raise CheckError("UBI 卷表记录不一致，无法确认原厂布局")
        table = candidate
    if table is None:
        raise CheckError("UBI 里没有卷表（可能是重建 UBI 之后才做的备份）")
    reserved = check_volume_table(name, table, BLOCK - offsets[1])
    # Layout volume (2), wear levelling and atomic LEB change (1 each).
    minimum = max(reserved + 4, used)
    if minimum > len(blocks):
        raise CheckError("UBI 卷表所需块数超过备份中的有效块数")
    return minimum, f"原厂 UBI（{VOLUMES[name].decode()}），{used} 块有数据"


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


def is_link(st):
    return stat.S_ISLNK(st.st_mode) or bool(
        getattr(st, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT
    )


def local_directory(raw):
    if raw.startswith(("\\\\", "//")):
        raise OSError
    directory = Path(os.path.abspath(raw))
    if os.name == "nt":
        import ctypes

        if not re.fullmatch(r"[A-Za-z]:", directory.drive):
            raise OSError
        # Removable, fixed, optical or RAM disk. Reject network and device paths.
        if ctypes.windll.kernel32.GetDriveTypeW(directory.anchor) not in (2, 3, 5, 6):
            raise OSError
    for path in (*reversed(directory.parents), directory):
        info = path.lstat()
        if is_link(info) or not stat.S_ISDIR(info.st_mode):
            raise OSError
    return directory


def regular(path):
    st = path.lstat()
    if is_link(st) or not stat.S_ISREG(st.st_mode) or st.st_nlink != 1:
        raise OSError
    return st


def read_file(path, st):
    # Bound the read even if the file grows while it is being checked.
    flags = os.O_RDONLY | getattr(os, "O_BINARY", 0) | getattr(os, "O_NOFOLLOW", 0)
    with os.fdopen(os.open(path, flags), "rb") as stream:
        if not os.path.samestat(st, os.fstat(stream.fileno())):
            raise OSError
        data = stream.read(st.st_size + 1)
    current = regular(path)
    if (not os.path.samestat(st, current) or len(data) != st.st_size
            or st.st_size != current.st_size or st.st_mtime_ns != current.st_mtime_ns):
        raise OSError
    return data


def read_manifest(directory):
    path = directory / "SHA256SUMS.txt"
    try:
        st = regular(path)
    except FileNotFoundError:
        return {}, "清单缺失"
    except OSError:
        return {}, "清单不可读"
    if not 0 < st.st_size <= 64 * 1024:
        return {}, "格式异常"
    try:
        lines = read_file(path, st).decode("utf-8-sig").splitlines()
    except UnicodeError:
        return {}, "格式异常"
    except OSError:
        return {}, "清单不可读"

    expected = {}
    seen = set()
    for line in lines:
        match = re.fullmatch(r"([a-fA-F0-9]{64}) [ *](mtd[0-9]+_[a-zA-Z0-9._-]+\.bin)", line)
        if not match or match[2].lower() in seen:
            return {}, "格式异常"
        seen.add(match[2].lower())
        expected[match[2]] = match[1].lower()
    return (expected, "") if expected else ({}, "格式异常")


def find_file(backup_dir: Path, name: str) -> Path:
    found = [p for p in backup_dir.iterdir() if re.fullmatch(rf"mtd[0-9]+_{name}\.bin", p.name, re.ASCII | re.I)]
    if len(found) != 1:
        raise CheckError(f"备份目录里应该正好有一个 mtd*_{name}.bin，找到 {len(found)} 个")
    if found[0].name != found[0].name.lower():
        raise CheckError("备份分区文件名大小写不符合")
    return found[0]


def read_partition(path: Path, name: str, expected: dict[str, str]) -> bytes:
    if path.name not in expected:
        raise CheckError("原始 SHA256SUMS.txt 缺少该分区")
    st = regular(path)
    if not 0 < st.st_size <= SIZES[name]:
        raise CheckError("备份文件大小异常")
    data = read_file(path, st)
    if hashlib.sha256(data).hexdigest() != expected[path.name]:
        raise CheckError("和备份时记录的 SHA-256 不一致")
    return data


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
        path = backup_dir / "proc_cmdline.txt"
        st = regular(path)
        if st.st_size > 64 * 1024:
            return
        cmdline = read_file(path, st).decode("utf-8", errors="replace")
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
    names = [n.strip() for n in args.only.split(",") if n.strip()]
    if not args.backup_dir.strip() or not names or any(n not in SIZES for n in names):
        ap.error("备份目录为空，或者 --only 里有不认识的分区名")
    try:
        backup_dir = local_directory(args.backup_dir)
    except (OSError, ValueError):
        print("无法读取本地备份目录。未连接设备。")
        return 1
    expected, issue = read_manifest(backup_dir)
    if issue:
        print(f"原始 SHA256SUMS.txt {issue}，未连接设备。请保留原件，不要重新生成清单。")
        return 1

    print(f"=== 1. 检查备份文件（{backup_dir}）===")
    parts, failed = {}, False
    for name in names:
        label = name
        try:
            path = find_file(backup_dir, name)
            label = path.name
            data = read_partition(path, name, expected)
            parts[name] = Partition(name, data)
            print(f"[OK] {label}：{parts[name].note}；备份里有 {parts[name].bad_in_file} 个坏块")
        except (CheckError, OSError) as e:
            failed = True
            print(f"[X]  {label}：{e}")
    print_slot(backup_dir)
    if failed:
        print("备份未通过本地检查。未连接设备，也未写入数据。请保留原件。")
        return 1

    try:
        args.bind_ip = resolve_bind_ip(args.bind_ip, args.ip)
    except OSError:
        pass  # no network: the BootWeb check below reports it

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
                print("     [!] 备份里的坏块比现在多。请先核对原始备份，反馈时隐去路径与设备信息。")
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
