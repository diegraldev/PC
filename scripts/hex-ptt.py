#!/usr/bin/env python3
"""Hold-to-talk bridge for Hex on niri (Wayland).

niri 26.04 cannot bind key release, and the GlobalShortcuts portal backend in
use (GNOME) does not implement that interface, so Hex never sees Shift+Space.
This daemon reads the raw evdev keyboards directly and drives:

    hex dictation start   on Shift+Space key-down
    hex dictation stop    on key-up

It needs membership in the `input` group (already present) and nothing else.
"""

import fcntl
import glob
import os
import select
import struct
import subprocess
import sys
import time

# Linux input-event codes.
EV_KEY = 0x01
KEY_LEFTSHIFT = 0x2A
KEY_RIGHTSHIFT = 0x36
KEY_SPACE = 0x39

DOWN = 1   # EV_KEY value for press
UP = 0     # EV_KEY value for release
REPEAT = 2

HEX = "/usr/bin/hex"
LOG = os.path.expanduser("~/.local/share/hex/ptt.log")


def log(msg: str) -> None:
    line = f"{time.strftime('%Y-%m-%d %H:%M:%S')} {msg}\n"
    try:
        os.makedirs(os.path.dirname(LOG), exist_ok=True)
        with open(LOG, "a") as fh:
            fh.write(line)
    except OSError:
        pass
    print(line, end="", flush=True)


def _ioc(dir_: int, type_: int, nr: int, size: int) -> int:
    return (dir_ << 30) | (size << 16) | (type_ << 8) | nr


EVIOCGNAME = lambda length: _ioc(2, ord("E"), 0x06, length)
EVIOCGBIT = lambda ev, length: _ioc(2, ord("E"), 0x20 + ev, length)


def device_name(fd: int) -> str:
    buf = bytearray(256)
    try:
        fcntl.ioctl(fd, EVIOCGNAME(len(buf)), buf, True)
        return bytes(buf).split(b"\0", 1)[0].decode("utf-8", "replace")
    except OSError:
        return "?"


def has_key(fd: int, code: int) -> bool:
    size = 0x300 // 8
    buf = bytearray(size)
    try:
        fcntl.ioctl(fd, EVIOCGBIT(EV_KEY, size), buf, True)
    except OSError:
        return False
    return bool(buf[code // 8] & (1 << (code % 8)))


def open_keyboards():
    devices = {}
    for path in sorted(glob.glob("/dev/input/event*")):
        try:
            fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
        except OSError:
            continue
        # Only devices that can emit both Space and a Shift key are relevant.
        if has_key(fd, KEY_SPACE) and (
            has_key(fd, KEY_LEFTSHIFT) or has_key(fd, KEY_RIGHTSHIFT)
        ):
            devices[fd] = (path, device_name(fd))
        else:
            os.close(fd)
    return devices


def call_hex(action: str) -> None:
    try:
        result = subprocess.run(
            [HEX, "dictation", action],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            timeout=10,
        )
        log(f"hex dictation {action}: rc={result.returncode} "
            f"{result.stdout.decode('utf-8', 'replace').strip()}")
    except Exception as exc:  # noqa: BLE001 - keep the daemon alive
        log(f"hex dictation {action} failed: {exc}")


def main() -> int:
    devices = open_keyboards()
    if not devices:
        log("no suitable keyboard found; is the user in the 'input' group?")
        return 1
    log("watching: " + ", ".join(f"{p} ({n})" for p, n in devices.values()))

    shift_down = False
    space_down = False
    recording = False

    while True:
        readable, _, _ = select.select(list(devices), [], [], 1.0)
        for fd in readable:
            try:
                data = os.read(fd, 24 * 32)
            except OSError as exc:
                log(f"read error on {devices[fd][0]}: {exc}; dropping device")
                os.close(fd)
                devices.pop(fd, None)
                continue

            for offset in range(0, len(data) - 23, 24):
                _sec, _usec, typ, code, value = struct.unpack(
                    "llHHi", data[offset : offset + 24]
                )
                if typ != EV_KEY or code not in (
                    KEY_LEFTSHIFT, KEY_RIGHTSHIFT, KEY_SPACE
                ):
                    continue
                if value == REPEAT:
                    continue

                if code in (KEY_LEFTSHIFT, KEY_RIGHTSHIFT):
                    shift_down = (value == DOWN)
                    if value == UP and recording and not space_down:
                        # Shift released before Space: finish the dictation.
                        log("Shift released -> stop")
                        recording = False
                        call_hex("stop")
                elif code == KEY_SPACE:
                    if value == DOWN:
                        space_down = True
                        if shift_down and not recording:
                            log("Shift+Space down -> start")
                            recording = True
                            call_hex("start")
                    else:  # UP
                        space_down = False
                        if recording:
                            log("Space up -> stop")
                            recording = False
                            call_hex("stop")


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(0)
