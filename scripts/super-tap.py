#!/usr/bin/env python3
"""Pure Super_L (Mod) tap detector via evdev -> toggles Quickshell HomePanel.
Never fires when Super is used as a modifier for combos (Super+T, Super+V, etc.).
"""
import glob, os, select, struct, subprocess, time

EV_KEY = 0x01
KEY_LEFTMETA = 125
DOWN, UP = 1, 0
EVENT_FMT = "llHHI"
EVENT_SIZE = struct.calcsize(EVENT_FMT)

def open_keyboards():
    fds = {}
    for path in sorted(glob.glob("/dev/input/event*")):
        try:
            fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
            fds[fd] = path
        except OSError:
            pass
    return fds

def main():
    fds = open_keyboards()
    meta_down = False
    meta_time = 0.0
    other_pressed = False

    while True:
        if not fds:
            time.sleep(2)
            fds = open_keyboards()
            continue
        try:
            r, _, _ = select.select(list(fds.keys()), [], [], 5.0)
        except OSError:
            fds = open_keyboards()
            continue
        for fd in r:
            try:
                data = os.read(fd, EVENT_SIZE * 16)
            except OSError:
                os.close(fd)
                fds.pop(fd, None)
                continue
            for off in range(0, len(data) - (len(data) % EVENT_SIZE), EVENT_SIZE):
                _, _, typ, code, val = struct.unpack_from(EVENT_FMT, data, off)
                if typ != EV_KEY:
                    continue
                if code == KEY_LEFTMETA:
                    if val == DOWN:
                        meta_down = True
                        meta_time = time.monotonic()
                        other_pressed = False
                    elif val == UP:
                        if meta_down and not other_pressed and (time.monotonic() - meta_time) < 0.35:
                            subprocess.Popen(
                                ["qs", "ipc", "call", "shell", "hub"],
                                stdout=subprocess.DEVNULL,
                                stderr=subprocess.DEVNULL,
                            )
                        meta_down = False
                else:
                    if meta_down and val == DOWN:
                        other_pressed = True

if __name__ == "__main__":
    main()
