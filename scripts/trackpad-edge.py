#!/usr/bin/env python3
"""Touchpad Edge Controls with dual Safety Lock (3.0s keyboard / 1.5s mouse & center touchpad).
- Right edge (X >= 89%): vertical slide -> Volume slider + Quickshell OSD
- Left edge  (X <= 11%): vertical slide -> Brightness slider (intel_backlight) + Quickshell OSD
- Top edge   (Y <= 16%):
    * Double-tap         -> Media Play/Pause (playerctl)
    * Slide right / left -> Next / Previous track (playerctl)
"""
import fcntl, glob, os, select, struct, subprocess, sys, time

EV_SYN = 0x00
EV_KEY = 0x01
EV_REL = 0x02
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


def get_abs_range(fd, axis):
    req = 0x80184540 + axis
    buf = bytearray(24)
    fcntl.ioctl(fd, req, buf)
    val, mn, mx, fuzz, flat, res = struct.unpack("6i", buf)
    return mn, mx


def find_devices():
    tp_fd = None
    tp_real = None
    tp_bounds = (0, 1000, 0, 1000)
    kbd_fds = set()
    mouse_fds = set()

    # 1. Find I2C precision touchpad
    for p in sorted(glob.glob("/dev/input/by-path/*i2c*event-mouse")) + sorted(glob.glob("/dev/input/event*")):
        real = os.path.realpath(p)
        try:
            fd = os.open(real, os.O_RDONLY | os.O_NONBLOCK)
        except OSError:
            continue
        try:
            xmin, xmax = get_abs_range(fd, ABS_MT_POSITION_X)
            ymin, ymax = get_abs_range(fd, ABS_MT_POSITION_Y)
            if xmax > xmin + 100 and ymax > ymin + 100:
                tp_fd = fd
                tp_real = real
                tp_bounds = (xmin, xmax, ymin, ymax)
                break
        except OSError:
            pass
        os.close(fd)

    def dev_name(real):
        try:
            ev = os.path.basename(real)
            with open(f"/sys/class/input/{ev}/device/name") as f:
                return f.read().strip()
        except OSError:
            return ""

    def is_touchpad_node(real):
        return any(x in dev_name(real) for x in ("Touchpad", "ETPS", "SynPS", "ELAN", "FocalTech", "MSFT"))

    # 2. Keyboards (3.0s safety lock)
    seen_real = {tp_real}
    for p in sorted(glob.glob("/dev/input/by-path/*event-kbd")):
        real = os.path.realpath(p)
        if real in seen_real or is_touchpad_node(real):
            continue
        seen_real.add(real)
        try:
            kbd_fds.add(os.open(real, os.O_RDONLY | os.O_NONBLOCK))
        except OSError:
            pass

    # 3. External mice (1.5s safety lock)
    for p in sorted(glob.glob("/dev/input/by-path/*event-mouse")):
        real = os.path.realpath(p)
        if real in seen_real or is_touchpad_node(real):
            continue
        seen_real.add(real)
        try:
            mouse_fds.add(os.open(real, os.O_RDONLY | os.O_NONBLOCK))
        except OSError:
            pass

    return tp_fd, tp_bounds, kbd_fds, mouse_fds


def log(*args):
    print(*args, flush=True)


def run_bg(cmd):
    log("action:", " ".join(str(c) for c in cmd))
    subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main():
    tp_fd, (xmin, xmax, ymin, ymax), kbd_fds, mouse_fds = find_devices()
    log(f"touchpad fd={tp_fd} bounds=({xmin},{xmax},{ymin},{ymax}) kbd={len(kbd_fds)} mouse={len(mouse_fds)}")
    if tp_fd is None:
        time.sleep(5)
        return

    xr = float(max(1, xmax - xmin))
    yr = float(max(1, ymax - ymin))

    KBD_SAFETY_SEC = 3.0
    MOUSE_SAFETY_SEC = 1.5
    last_kbd = 0.0
    last_mouse = 0.0

    touching = False
    btn_touch = False
    slot = 0
    slot_touch = {}
    cur_x = 0.5
    cur_y = 0.5
    pos_valid_x = False
    pos_valid_y = False
    slot_up_since = None  # when slot0 tracking last went to "up" mid-touch
    btn_up_since = None   # when BTN_TOUCH last went to "up" mid-touch
    start_x = 0.5
    start_y = 0.5
    last_step_y = 0.5
    zone = None  # "right", "left", "top", "center"
    top_fired = False
    last_top_tap = 0.0
    touch_start_time = 0.0

    def handle_touch_up(now):
        nonlocal touching, zone, last_top_tap, pos_valid_x, pos_valid_y, slot_up_since, btn_up_since
        if not touching:
            return
        unlocked_up = ((now - last_kbd) >= KBD_SAFETY_SEC) and ((now - last_mouse) >= MOUSE_SAFETY_SEC)
        if zone == "top" and not top_fired and unlocked_up:
            dx = abs(cur_x - start_x)
            dy = abs(cur_y - start_y)
            if dx < 0.08 and dy < 0.08 and (now - touch_start_time) < 0.35:
                if (now - last_top_tap) < 0.45:
                    run_bg(["bash", "-c", "playerctl play-pause && qs ipc call shell mediaAction play"])
                    last_top_tap = 0.0
                else:
                    last_top_tap = now
        touching = False
        zone = None
        pos_valid_x = False
        pos_valid_y = False
        slot_up_since = None
        btn_up_since = None

    def begin_touch(now):
        nonlocal touching, touch_start_time, start_x, start_y, last_step_y
        nonlocal top_fired, zone, pos_valid_x, pos_valid_y, slot_up_since, btn_up_since
        touching = True
        touch_start_time = now
        start_x = cur_x
        start_y = cur_y
        last_step_y = cur_y
        top_fired = False
        zone = None
        pos_valid_x = False
        pos_valid_y = False
        slot_up_since = None
        btn_up_since = None

    def close_all():
        for fd in [tp_fd] + list(kbd_fds) + list(mouse_fds):
            if fd is not None:
                try:
                    os.close(fd)
                except OSError:
                    pass

    def get_i2c_target():
        paths = sorted(glob.glob("/dev/input/by-path/*i2c*event-mouse"))
        return os.path.realpath(paths[0]) if paths else None

    i2c_target = get_i2c_target()
    last_dev_check = time.monotonic()

    watch_fds = [tp_fd] + list(kbd_fds) + list(mouse_fds)

    while True:
        try:
            rlist, _, _ = select.select(watch_fds, [], [], 1.0)
        except OSError:
            close_all()
            return

        now = time.monotonic()

        # Auto-rebind if udev/resume re-enumerated the I2C touchpad device!
        if now - last_dev_check >= 4.0:
            last_dev_check = now
            cur_target = get_i2c_target()
            if cur_target and cur_target != i2c_target:
                close_all()
                return

        for fd in rlist:
            try:
                data = os.read(fd, EVENT_SIZE * 64)
                if not data:
                    if fd == tp_fd:
                        close_all()
                        return
                    continue
            except OSError:
                if fd == tp_fd:
                    close_all()
                    return
                continue

            if fd in kbd_fds:
                for i in range(0, len(data) - EVENT_SIZE + 1, EVENT_SIZE):
                    _, _, etype, code, val = struct.unpack_from(EVENT_FMT, data, i)
                    if etype == EV_KEY and val in (1, 2):
                        last_kbd = now
                continue

            if fd in mouse_fds:
                for i in range(0, len(data) - EVENT_SIZE + 1, EVENT_SIZE):
                    _, _, etype, code, val = struct.unpack_from(EVENT_FMT, data, i)
                    if etype in (EV_REL, EV_KEY):
                        last_mouse = now
                continue

            # Touchpad events
            for i in range(0, len(data) - EVENT_SIZE + 1, EVENT_SIZE):
                _, _, etype, code, val = struct.unpack_from(EVENT_FMT, data, i)

                if etype == EV_ABS:
                    if code == ABS_MT_SLOT:
                        slot = val
                    elif code == ABS_MT_TRACKING_ID:
                        # Track every slot independently: a 2nd finger changes
                        # the current slot, and slot-0's lift must still register
                        # (otherwise `touching` wedges True forever).
                        was_touch = slot_touch.get(slot, False)
                        slot_touch[slot] = val >= 0
                        if slot == 0:
                            if val >= 0:
                                slot_up_since = None
                                if not touching:
                                    begin_touch(now)
                            else:
                                if touching and was_touch and slot_up_since is None:
                                    slot_up_since = now
                                if touching and not btn_touch:
                                    handle_touch_up(now)
                    elif slot == 0:
                        if code in (ABS_MT_POSITION_X, ABS_X):
                            cur_x = (val - xmin) / xr
                            pos_valid_x = True
                        elif code in (ABS_MT_POSITION_Y, ABS_Y):
                            cur_y = (val - ymin) / yr
                            pos_valid_y = True

                elif etype == EV_KEY and code == BTN_TOUCH:
                    was_btn = btn_touch
                    btn_touch = (val == 1)
                    if val == 1:
                        btn_up_since = None
                        if not touching:
                            begin_touch(now)
                    elif val == 0 and touching:
                        if was_btn and btn_up_since is None:
                            btn_up_since = now
                        if not slot_touch.get(0, False):
                            handle_touch_up(now)

                elif etype == EV_SYN:
                    if code == 4:  # SYN_DROPPED: events were lost, resync state
                        log("SYN_DROPPED: force touch-up resync")
                        handle_touch_up(now)
                        slot_touch.clear()
                        btn_touch = False
                        continue
                    if not touching:
                        continue
                    # Reconcile missed lift events. A wedged `touching=True`
                    # (both up-signals lost/stuck) previously froze the zone
                    # decision forever and self-refreshed the mouse lock.
                    if not slot_touch.get(0, False) and not btn_touch:
                        log("force touch-up (reconcile: slot0 up + BTN released)")
                        handle_touch_up(now)
                        continue
                    if slot_up_since is not None and now - slot_up_since > 1.5:
                        log("force touch-up (watchdog: slot0 up >1.5s, BTN_TOUCH stuck)")
                        handle_touch_up(now)
                        continue
                    if btn_up_since is not None and now - btn_up_since > 1.5:
                        log("force touch-up (watchdog: BTN_TOUCH up >1.5s, tracking stuck)")
                        handle_touch_up(now)
                        continue
                    if now - touch_start_time > 20.0:
                        # Long slide: re-anchor instead of killing the touch
                        # (the old 8s watchdog reset left the finger dead
                        # until lift+retouch, which read as "broken").
                        log("long touch >20s, re-anchor")
                        touch_start_time = now
                        start_x = cur_x
                        start_y = cur_y
                        last_step_y = cur_y
                        top_fired = False

                    # Zone is decided ONCE from the touch START position.
                    # Sliding into an edge mid-touch (moving the cursor to the
                    # pad edge) therefore never fires. The safety locks gate
                    # EXECUTION (below), not the decision: a touch that starts
                    # at an edge while locked still gestures once the lock
                    # expires mid-slide, instead of being dead for that touch.
                    unlocked = ((now - last_kbd) >= KBD_SAFETY_SEC) and ((now - last_mouse) >= MOUSE_SAFETY_SEC)
                    if zone is None and touching and pos_valid_x and pos_valid_y:
                        start_x = cur_x
                        start_y = cur_y
                        last_step_y = cur_y
                        if cur_y <= 0.16:
                            zone = "top"
                        elif cur_x >= 0.87:
                            zone = "right"
                        elif cur_x <= 0.13:
                            zone = "left"
                        else:
                            zone = "center"
                        log(f"zone {zone} x={cur_x:.2f} y={cur_y:.2f} kbd_age={now-last_kbd:.2f} mouse_age={now-last_mouse:.2f}")

                    if zone == "center":
                        last_mouse = now
                    elif zone == "right" and unlocked:
                        dy = last_step_y - cur_y
                        if abs(dy) >= 0.045:
                            if dy > 0:
                                run_bg(["bash", "-c", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 3%+ -l 1.0 && qs ipc call shell osdVolume"])
                            else:
                                run_bg(["bash", "-c", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 3%- -l 1.0 && qs ipc call shell osdVolume"])
                            last_step_y = cur_y
                    elif zone == "left" and unlocked:
                        dy = last_step_y - cur_y
                        if abs(dy) >= 0.045:
                            if dy > 0:
                                run_bg(["bash", "-c", "brightnessctl -d intel_backlight set 4%+ && qs ipc call shell osdBrightness"])
                            else:
                                run_bg(["bash", "-c", "brightnessctl -d intel_backlight set 4%- && qs ipc call shell osdBrightness"])
                            last_step_y = cur_y
                    elif zone == "top" and not top_fired and unlocked:
                        dx = cur_x - start_x
                        if dx >= 0.09:
                            run_bg(["bash", "-c", "playerctl next && qs ipc call shell mediaAction next"])
                            top_fired = True
                        elif dx <= -0.09:
                            run_bg(["bash", "-c", "playerctl previous && qs ipc call shell mediaAction prev"])
                            top_fired = True


if __name__ == "__main__":
    while True:
        main()
        time.sleep(1.0)
