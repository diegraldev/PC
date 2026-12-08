#!/usr/bin/env python3
"""Touchpad Edge Controls with 3-second Safety Lock (pure stdlib evdev).
- Right edge (X >= 89%): vertical slide -> Volume slider + Quickshell OSD
- Left edge  (X <= 11%): vertical slide -> Brightness slider + Quickshell OSD
- Top edge   (Y <= 13%):
    * Double-tap         -> Media Play/Pause (playerctl)
    * Slide right / left -> Next / Previous track (playerctl)
- Safety Lock: disabled for 3.0s after ANY keyboard press or normal center touchpad use!
"""
import fcntl, glob, os, select, struct, subprocess, time

EV_SYN = 0x00
EV_KEY = 0x01
EV_ABS = 0x03

BTN_TOUCH = 330
ABS_MT_SLOT = 0x2f
ABS_MT_TRACKING_ID = 0x39
ABS_MT_POSITION_X = 0x35
ABS_MT_POSITION_Y = 0x36
ABS_X = 0x00
ABS_Y = 0x01

EVENT_FMT = "llHHI"
EVENT_SIZE = struct.calcsize(EVENT_FMT)

# Linux ioctl EVIOCGABS(axis): _IOR('E', 0x40 + axis, struct input_absinfo[6 ints = 24 bytes])
def get_abs_range(fd, axis):
    req = 0x80184540 + axis
    buf = bytearray(24)
    fcntl.ioctl(fd, req, buf)
    val, mn, mx, fuzz, flat, res = struct.unpack("6i", buf)
    return mn, mx


def find_devices():
    tp_fd = None
    tp_bounds = (0, 1000, 0, 1000)
    kbd_fds = []

    # Prefer I2C touchpad by-path
    candidates = sorted(glob.glob("/dev/input/by-path/*i2c*event-mouse")) + sorted(glob.glob("/dev/input/event*"))
    seen = set()
    for p in candidates:
        real = os.path.realpath(p)
        if real in seen:
            continue
        seen.add(real)
        try:
            fd = os.open(real, os.O_RDONLY | os.O_NONBLOCK)
        except OSError:
            continue
        if tp_fd is None:
            try:
                xmin, xmax = get_abs_range(fd, ABS_MT_POSITION_X)
                ymin, ymax = get_abs_range(fd, ABS_MT_POSITION_Y)
                if xmax > xmin + 100 and ymax > ymin + 100:
                    tp_fd = fd
                    tp_bounds = (xmin, xmax, ymin, ymax)
                    continue
            except OSError:
                pass
        # Keep keyboard event devices for safety lock
        if "kbd" in p or real != (os.path.realpath(p) if tp_fd is not None else ""):
            if "kbd" in p:
                kbd_fds.append(fd)
            else:
                os.close(fd)

    # Also add platform i8042 keyboard if not already added
    for p in sorted(glob.glob("/dev/input/by-path/*event-kbd")):
        try:
            kbd_fds.append(os.open(os.path.realpath(p), os.O_RDONLY | os.O_NONBLOCK))
        except OSError:
            pass

    return tp_fd, tp_bounds, kbd_fds


def run_bg(cmd):
    subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main():
    tp_fd, (xmin, xmax, ymin, ymax), kbd_fds = find_devices()
    if tp_fd is None:
        time.sleep(5)
        return

    xr = float(max(1, xmax - xmin))
    yr = float(max(1, ymax - ymin))

    SAFETY_SEC = 3.0
    last_activity = 0.0

    touching = False
    slot = 0
    cur_x = 0.5
    cur_y = 0.5
    start_x = 0.5
    start_y = 0.5
    last_step_y = 0.5
    zone = None  # "right", "left", "top", "center"
    top_fired = False
    last_top_tap = 0.0
    touch_start_time = 0.0

    watch_fds = [tp_fd] + kbd_fds

    while True:
        try:
            rlist, _, _ = select.select(watch_fds, [], [], 1.0)
        except OSError:
            time.sleep(0.5)
            continue

        now = time.monotonic()

        for fd in rlist:
            try:
                data = os.read(fd, EVENT_SIZE * 64)
            except OSError:
                continue

            if fd != tp_fd:
                # Any keyboard activity triggers 3-second safety lock
                for i in range(0, len(data) - EVENT_SIZE + 1, EVENT_SIZE):
                    _, _, etype, code, val = struct.unpack_from(EVENT_FMT, data, i)
                    if etype == EV_KEY and val in (1, 2):
                        last_activity = now
                continue

            # Touchpad events
            for i in range(0, len(data) - EVENT_SIZE + 1, EVENT_SIZE):
                _, _, etype, code, val = struct.unpack_from(EVENT_FMT, data, i)

                if etype == EV_ABS:
                    if code == ABS_MT_SLOT:
                        slot = val
                    elif slot == 0:
                        if code in (ABS_MT_POSITION_X, ABS_X):
                            cur_x = (val - xmin) / xr
                        elif code in (ABS_MT_POSITION_Y, ABS_Y):
                            cur_y = (val - ymin) / yr
                        elif code == ABS_MT_TRACKING_ID:
                            if val >= 0 and not touching:
                                touching = True
                                touch_start_time = now
                                start_x = cur_x
                                start_y = cur_y
                                last_step_y = cur_y
                                top_fired = False
                                zone = None
                            elif val < 0 and touching:
                                # Touch ended: check top-edge tap / double-tap
                                if zone == "top" and not top_fired:
                                    dx = abs(cur_x - start_x)
                                    dy = abs(cur_y - start_y)
                                    if dx < 0.05 and dy < 0.05 and (now - touch_start_time) < 0.28:
                                        if (now - last_top_tap) < 0.38:
                                            run_bg(["playerctl", "play-pause"])
                                            last_top_tap = 0.0
                                        else:
                                            last_top_tap = now
                                touching = False
                                zone = None

                elif etype == EV_KEY and code == BTN_TOUCH:
                    if val == 0 and touching:
                        touching = False
                        zone = None

                elif etype == EV_SYN and touching:
                    # Classify zone on first valid coordinate frame
                    if zone is None:
                        start_x = cur_x
                        start_y = cur_y
                        last_step_y = cur_y
                        unlocked = (now - last_activity) >= SAFETY_SEC
                        if unlocked and cur_y <= 0.13:
                            zone = "top"
                        elif unlocked and cur_x >= 0.89:
                            zone = "right"
                        elif unlocked and cur_x <= 0.11:
                            zone = "left"
                        else:
                            zone = "center"
                            last_activity = now

                    if zone == "center":
                        last_activity = now
                    elif zone == "right":
                        dy = last_step_y - cur_y
                        if abs(dy) >= 0.045:
                            if dy > 0:
                                run_bg(["bash", "-c", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 3%+ -l 1.0 && qs ipc call shell osdVolume"])
                            else:
                                run_bg(["bash", "-c", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 3%- -l 1.0 && qs ipc call shell osdVolume"])
                            last_step_y = cur_y
                    elif zone == "left":
                        dy = last_step_y - cur_y
                        if abs(dy) >= 0.05:
                            if dy > 0:
                                run_bg(["bash", "-c", "brightnessctl set 4%+ && qs ipc call shell osdBrightness"])
                            else:
                                run_bg(["bash", "-c", "brightnessctl set 4%- && qs ipc call shell osdBrightness"])
                            last_step_y = cur_y
                    elif zone == "top" and not top_fired:
                        dx = cur_x - start_x
                        if dx >= 0.09:
                            run_bg(["playerctl", "next"])
                            top_fired = True
                        elif dx <= -0.09:
                            run_bg(["playerctl", "previous"])
                            top_fired = True


if __name__ == "__main__":
    main()
