#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Simulated sysfs only. Also run with TEST_SH='busybox ash'."""
import sys
import os
from pathlib import Path
import shlex
import subprocess
import tempfile
import unittest

if sys.platform != "linux":
    raise unittest.SkipTest("requires Linux shell and sysfs semantics")

import fcntl

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "g7615av5-usb-mode.sh"


class USBModeTest(unittest.TestCase):
    def hub(self, n, speed):
        h = self.ctrl / f"usb{n}"
        p = h / f"{n}-0:1.0/usb{n}-port1"
        p.mkdir(parents=True)
        (h / "speed").write_text(f"{speed}\n")
        (h / "maxchild").write_text("1\n")
        (p / "disable").write_text("0\n")
        (p / "state").write_text("not attached\n")
        return p

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.ctrl = self.root / "sys/devices/platform/soc/15010000.usb3"
        self.board = self.root / "proc/device-tree/compatible"
        self.board.parent.mkdir(parents=True)
        self.board.write_text("zte,g7615av5\0zte,zx279133\0")
        self.hs, self.ss = self.hub(3, 480), self.hub(4, 10000)
        (self.hs / "peer").symlink_to(self.ss)
        (self.ss / "peer").symlink_to(self.hs)
        self.attr = self.ss / "disable"
        self.script = self.root / "test.sh"
        src = SCRIPT.read_text()
        for fs in ("sys", "proc"):
            line = f"{fs}=/{fs}\n"
            self.assertIn(line, src)
            src = src.replace(line, f'{fs}="{self.root}/{fs}"\n')
        self.script.write_text(src)

    def call(self, *args, ok=False):
        p = subprocess.run([*shlex.split(os.getenv("TEST_SH", "sh")), self.script, *args],
                           capture_output=True, text=True, timeout=4,
                           env=dict(os.environ, sys="/bogus", ctrl="/bogus", proc="/bogus"))
        self.assertEqual(p.returncode == 0, ok, (args, p))
        self.assertEqual((self.hs / "disable").read_text(), "0\n")
        return p.stdout

    def test_status_and_toggle(self):
        other = self.ctrl.parent / "15008000.usb"
        other.mkdir()
        self.assertEqual(self.call(ok=True), "superspeed_disable=0\n")
        for arg, bit in (("usb2", "1"), ("usb2", "1"), ("restore", "0")):
            self.assertEqual(self.call(arg, ok=True), f"superspeed_disable={bit}\n")
            self.assertEqual(self.attr.read_text(), bit + "\n")
        self.assertEqual(list(other.iterdir()), [])

    def test_reordered_buses(self):
        self.ss = self.hub(12, 5000)
        (self.hs / "peer").unlink()
        (self.hs / "peer").symlink_to(self.ss)
        (self.ss / "peer").symlink_to(self.hs)
        self.attr = self.ss / "disable"
        (self.ctrl / "usb4").rename(self.root / "removed")
        self.call("usb2", ok=True)
        self.assertEqual(self.attr.read_text(), "1\n")

    def test_missing_companion_or_wrong_pair(self):
        (self.hs / "disable").write_text("1\n")
        p = subprocess.run([*shlex.split(os.getenv("TEST_SH", "sh")), self.script, "usb2"],
                           capture_output=True, text=True, timeout=4)
        self.assertNotEqual(p.returncode, 0)
        self.assertEqual((self.hs / "disable").read_text(), "1\n")
        (self.hs / "disable").write_text("0\n")
        (self.ss / "peer").unlink()
        self.call("usb2")
        (self.ss / "peer").symlink_to(self.ss)
        self.call("usb2")
        self.assertEqual(self.attr.read_text(), "0\n")

    def test_invalid_arguments_and_board(self):
        for args in (("",), ("usb2", "x"), ("--sys=/tmp",), ("status", "restore")):
            self.call(*args)
        self.board.write_text("zte,g7615av5-other\0zte,zx279133\0")
        self.call("usb2")
        self.assertEqual(self.attr.read_text(), "0\n")

    def test_enumerating_and_symlink(self):
        for p in (self.hs, self.ss):
            (p / "state").write_text("powered\n")
            self.call("usb2")
            (p / "state").write_text("not attached\n")
            (p / "device").symlink_to("unlinked")
            self.call("usb2")
            (p / "device").unlink()
        self.assertEqual(self.attr.read_text(), "0\n")

    def test_attached_on_either_bus(self):
        for n, speed, action, initial in ((3, "480", "restore", "1"), (4, "5000", "usb2", "0")):
            self.attr.write_text(initial + "\n")
            dev = self.ctrl / f"usb{n}/{n}-1"
            (dev / f"{n}-1.1/host1/block/sda/sda1").mkdir(parents=True)
            (dev / "speed").write_text(speed + "\n")
            (dev / "serial").write_text("private")
            self.assertEqual(self.call("status", ok=True),
                             f"superspeed_disable={initial}\ndevice_speed_mbps={speed}\n")
            self.call(action)
            self.assertEqual(self.attr.read_text(), initial + "\n")
            dev.rename(self.root / f"removed{n}")

    def test_invalid_topology(self):
        (self.ss.parent / "usb4-port2").mkdir()
        self.call("usb2")
        (self.ss.parent / "usb4-port2").rmdir()
        self.hub(5, 5000)
        self.call("usb2")
        (self.ctrl / "usb5").rename(self.root / "gone")
        (self.hs.parents[1] / "speed").unlink()
        self.call("usb2")
        self.assertEqual(self.attr.read_text(), "0\n")

    def test_unusable_setting(self):
        self.attr.write_text("invalid\n")
        self.call("usb2")
        self.attr.unlink()
        self.call("usb2")
        self.assertFalse(self.attr.exists())
        self.attr.symlink_to(self.hs / "disable")
        self.call("usb2")

    def test_lock_and_readback(self):
        lock = os.open(self.ctrl, os.O_RDONLY)
        try:
            fcntl.flock(lock, fcntl.LOCK_EX)
            self.call("usb2")
        finally:
            os.close(lock)
        line = "printf '%s\\n' \"$want\" > \"$attr\""
        src = self.script.read_text()
        self.assertIn(line, src)
        self.script.write_text(src.replace(line, ":"))
        self.call("usb2")


if __name__ == "__main__":
    unittest.main()
