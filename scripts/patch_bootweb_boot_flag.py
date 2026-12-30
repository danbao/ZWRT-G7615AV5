#!/usr/bin/env python3
"""Keep the "enter BootWeb" flag of bootweb-g7615av5.uImage for up to three boots.

`zx_bootweb_ctl install` stores mode 2 (bootweb) in the ZXBW state block. The
original BootWeb resets it to 0 (owrt) before its web server is up. One more
reset at that point and the next boot finds no flag, no OpenWrt firmware and a
valid stock kernel1, so it starts the stock system; BootWeb is then out of
reach until it is installed again.

Patched:
  * While the flash holds no valid OpenWrt firmware the mode counts
    2 -> 3 -> 4 -> 0, so the flag lasts for three boots. The fourth boot starts
    the stock system as before, which keeps the way out for units where the web
    server has no working Ethernet port. With valid firmware the flag stays
    one-shot.
  * Rebuilding the UBI no longer clears the mode, so a reset between the rebuild
    and the firmware upload returns to BootWeb too. A successful upload still
    clears it.
  * The version reads 2.0b instead of v2.0.

Usage: patch_bootweb_boot_flag.py <original.uImage> <patched.uImage>
"""
import hashlib
import struct
import sys
import zlib

HDR, BASE = 64, 0x8F000000
ORIG_SHA256 = "50733d11ac01b25ce84fb8f631845090b9ea8f81fe3461bae76dddc4f306df9c"

CAVE = 0x00D8        # cache invalidate helper, 14 words, never referenced
CAVE_WORDS = 14
CLEAR_FLAG = 0x8C94  # add x0, sp, #0xc; str wzr, [sp, #0x14]; bl state_write
LOAD_FW = 0x34F0     # what the normal boot uses to load the kernel from UBI
WRITE_STATE = 0x8C9C  # bl state_write, then the web server


def branch(at: int, to: int) -> int:
    return 0x14000000 | (((to - at) >> 2) & 0x03FFFFFF)


def main() -> None:
    src, dst = sys.argv[1], sys.argv[2]
    img = bytearray(open(src, "rb").read())
    if hashlib.sha256(img).hexdigest() != ORIG_SHA256:
        sys.exit(f"{src}: not the original G7615AV5 BootWeb image")

    def put(off: int, new: int, old: int) -> None:
        cur = struct.unpack_from("<I", img, HDR + off)[0]
        if cur != old:
            sys.exit(f"unexpected instruction at {off:#x}: {cur:#010x}")
        struct.pack_into("<I", img, HDR + off, new)

    # state_read: accept modes 0..4 instead of 0..2
    put(0x1E40, 0x7100151F, 0x71000D1F)  # cmp w8, #3 -> cmp w8, #5
    # main: modes 2..4 enter BootWeb instead of mode 2 only (b.ne -> b.lo)
    put(0x8BE4, 0x540000A3, 0x540000A1)
    # /api/rebuild_ubi: do not reset the mode (str wzr, [sp, #0x10] -> nop)
    put(0x3C78, 0xD503201F, 0xB90013FF)
    put(0x8BF4, branch(0x8BF4, CAVE), branch(0x8BF4, CLEAR_FLAG))

    zero = CAVE + 12 * 4
    code = [
        0xB9000BFF,                                             # str  wzr, [sp, #8]
        0x910023E1,                                             # add  x1, sp, #8
        0x52B18000,                                             # mov  w0, #0x8c000000
        0x94000000 | (((LOAD_FW - (CAVE + 12)) >> 2) & 0x03FFFFFF),  # bl load_fw, 0 = valid
        0xB94017E8,                                             # ldr  w8, [sp, #0x14]  mode
        0x34000000 | (((zero - (CAVE + 20)) >> 2) << 5),        # cbz  w0, zero
        0x7100111F,                                             # cmp  w8, #4
        0x54000002 | (((zero - (CAVE + 28)) >> 2) << 5),        # b.hs zero
        0x11000508,                                             # add  w8, w8, #1
        0xB90017E8,                                             # str  w8, [sp, #0x14]
        0x910033E0,                                             # add  x0, sp, #0xc
        branch(CAVE + 44, WRITE_STATE),
        branch(zero, CLEAR_FLAG),
    ]
    code += [0xD4200000] * (CAVE_WORDS - len(code))             # brk #0
    if struct.unpack_from("<I", img, HDR + CAVE)[0] != 0xB4000181:
        sys.exit("unexpected code in the unused helper")
    struct.pack_into(f"<{CAVE_WORDS}I", img, HDR + CAVE, *code)

    old = b"[BootWeb] One-shot BootWeb flag detected -> resetting to OWRT\n\0"
    new = b"[BootWeb] BootWeb flag detected -> entering Web recovery\n\0"
    at = img.find(old)
    if at < 0 or img.count(old) != 1:
        sys.exit("flag message not found")
    img[at:at + len(old)] = new.ljust(len(old), b"\0")

    ver = b"\0v2.0\0serverip="
    if img.count(ver) != 1:
        sys.exit("version string not found")
    at = img.find(ver)
    img[at + 1:at + 5] = b"2.0b"

    struct.pack_into(">I", img, 24, zlib.crc32(bytes(img[HDR:])))
    struct.pack_into(">I", img, 4, 0)
    struct.pack_into(">I", img, 4, zlib.crc32(bytes(img[:HDR])))
    open(dst, "wb").write(img)
    print(f"{dst}: sha256 {hashlib.sha256(img).hexdigest()}")


if __name__ == "__main__":
    main()
