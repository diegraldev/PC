#!/usr/bin/env python3
"""Touchpad Edge Controls — frame-snapshot design (v2).

Gestures (zone by touch START position; safety locks gate EXECUTION):
- Right edge (X >= 87%): vertical slide -> volume +/- (wpctl) + OSD
- Left edge  (X <= 13%): vertical slide -> brightness +/- (brightnessctl) + OSD
- Top edge   (Y <= 16%): horizontal slide -> next/prev (playerctl);
                          double-tap -> play/pause

Why v2: v1 tracked touch lifecycle via edge transitions (tracking-id and
BTN_TOUCH up/down events). One lost lift event wedged `touching=True`
forever — zone frozen at "center", mouse lock self-refreshed every frame,
and every gesture silently died. v2 derives state from LEVELS at each
SYN_REPORT frame boundary (the evdev frame model): slot0 down/up is read
from the current slot snapshot, so a lost event can never wedge anything —
the next frame simply re-derives the truth. SYN_DROPPED clears the slot
snapshot (rebuilt by the next movement frames), and a >4s event silence
while touching ends the touch (re-begins on the next frame if the finger
is really still down, because lifecycle is level-triggered).

Safety locks: keyboard activity blocks gesture EXECUTION for 3s, external
mouse / center-pad use for 1.5s. Sliding from the center into an edge can
never fire (zone is fixed by start position); a touch that starts at an
edge fires as soon as the locks expire mid-slide.
"""
import fcntl, glob, os, select, struct, subprocess, time

EV_SYN = 0x00
EV_KEY = 0x01
EV_REL = 0x02
EV_ABS = 0x03

BTN_TOUCH = 330
ABS_MT_SLOT = 0x2F
ABS_MT_TRACKING_ID = 0x39
ABS_MT_POSITION_X = 0x35
ABS_MT_POSITION_Y = 0x36
ABS_X = 0x00
ABS_Y = 0x01
SYN_DROPPED = 4

EVENT_FMT = "llHHI"
EVENT_SIZE = struct.calcsize(EVENT_FMT)

KBD_SAFETY_SEC = 3.0
MOUSE_SAFETY_SEC = 1.5
EDGE_STEP = 0.045      # normalized slide distance per volume/brightness step
TOP_SLIDE = 0.09       # normalized horizontal distance for next/prev
RIGHT_X = 0.87
LEFT_X = 0.13
TOP_Y = 0.16


def log(*args):
    print(*args, flush=True)


def get_abs_range(fd, axis):
    buf = bytearray(24)
    fcntl.ioctl(fd, 0x80184540 + axis, buf)
    _val, mn, mx, _fuzz, _flat, _res = struct.unpack("6i", buf)
    return mn, mx


def dev_name(real):
    try:
        with open(f"/sys/class/input/{os.path.basename(real)}/device/name") as f:
            return f.read().strip()
    except OSError:
        return ""


def is_touchpad_node(real):
    return any(x in dev_name(real) for x in ("Touchpad", "ETPS", "SynPS", "ELAN", "FocalTech", "MSFT"))


def find_devices():
    """Return (tp_fd, bounds, [(kbd_fd, name)], [(mouse_fd, name)])."""
    tp_fd, tp_real, bounds = None, None, (0, 1000, 0, 1000)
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
                tp_fd, tp_real, bounds = fd, real, (xmin, xmax, ymin, ymax)
                break
        except OSError:
            pass
        os.close(fd)

    kbds, mice, seen = [], [], {tp_real}
    for p in sorted(glob.glob("/dev/input/by-path/*event-kbd")):
        real = os.path.realpath(p)
        if real in seen or is_touchpad_node(real):
            continue
        seen.add(real)
        try:
            kbds.append((os.open(real, os.O_RDONLY | os.O_NONBLOCK), dev_name(real)))
        except OSError:
            pass
    for p in sorted(glob.glob("/dev/input/by-path/*event-mouse")):
        real = os.path.realpath(p)
        if real in seen or is_touchpad_node(real):
            continue
        seen.add(real)
        try:
            mice.append((os.open(real, os.O_RDONLY | os.O_NONBLOCK), dev_name(real)))
        except OSError:
            pass
    return tp_fd, bounds, kbds, mice


def run_bg(cmd):
    log("action:", " ".join(str(c) for c in cmd))
    subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


class Daemon:
    def __init__(self):
        self.tp_fd, (self.xmin, self.xmax, self.ymin, self.ymax), kbds, mice = find_devices()
        self.kbd_fds = {fd for fd, _ in kbds}
        self.mouse_fds = {fd for fd, _ in mice}
        self.xr = float(max(1, self.xmax - self.xmin))
        self.yr = float(max(1, self.ymax - self.ymin))
        log(f"touchpad fd={self.tp_fd} bounds=({self.xmin},{self.xmax},{self.ymin},{self.ymax}) "
            f"kbd={[n for _, n in kbds]} mouse={[n for _, n in mice]}")
        self.last_kbd = 0.0
        self.last_mouse = 0.0
        self.last_tp_event = time.monotonic()
        # Frame snapshot state (rebuilt continuously from MT events).
        self.slots = {}          # slot -> {"id": tracking_id, "x": raw, "y": raw}
        self.cur_slot = 0
        self.btn_touch = False
        self.has_tracking = False
        # Touch session state (derived from snapshot levels each frame).
        self.touching = False
        self.touch_start = 0.0
        self.start_x = self.start_y = 0.5
        self.last_step_y = 0.5
        self.zone = None
        self.top_fired = False
        self.last_top_tap = 0.0

    # -- derived snapshot -------------------------------------------------
    def slot0(self):
        return self.slots.get(0)

    def slot0_down(self):
        s = self.slot0()
        if self.has_tracking:
            return s is not None and s.get("id", -1) >= 0
        return self.btn_touch  # fallback for non-MT devices

    def slot0_pos(self):
        """Normalized (x, y) if both axes seen for slot0, else None."""
        s = self.slot0()
        if s is None or "x" not in s or "y" not in s:
            return None
        return ((s["x"] - self.xmin) / self.xr, (s["y"] - self.ymin) / self.yr)

    def unlocked(self, now):
        return ((now - self.last_kbd) >= KBD_SAFETY_SEC
                and (now - self.last_mouse) >= MOUSE_SAFETY_SEC)

    # -- touch lifecycle (level-triggered, per SYN frame) ------------------
    def begin_touch(self, now):
        self.touching = True
        self.touch_start = now
        self.start_x = self.start_y = self.last_step_y = 0.5
        self.zone = None
        self.top_fired = False

    def end_touch(self, now, reason="lift"):
        if not self.touching:
            return
        zone = self.zone
        if zone == "top" and not self.top_fired and self.unlocked(now):
            pos = self.slot0_pos()
            if pos is not None:
                dx = abs(pos[0] - self.start_x)
                dy = abs(pos[1] - self.start_y)
                if dx < 0.08 and dy < 0.08 and (now - self.touch_start) < 0.35:
                    if (now - self.last_top_tap) < 0.45:
                        run_bg(["bash", "-c", "playerctl play-pause && qs ipc call shell mediaAction play"])
                        self.last_top_tap = 0.0
                    else:
                        self.last_top_tap = now
        if zone != "center":
            log(f"touch end zone={zone} reason={reason} dur={now-self.touch_start:.2f}s")
        self.touching = False
        self.zone = None

    def decide_zone(self, now, pos):
        x, y = pos
        if y <= TOP_Y:
            self.zone = "top"
        elif x >= RIGHT_X:
            self.zone = "right"
        elif x <= LEFT_X:
            self.zone = "left"
        else:
            self.zone = "center"
        self.start_x, self.start_y = x, y
        self.last_step_y = y
        log(f"zone {self.zone} x={x:.2f} y={y:.2f} "
            f"kbd_age={now-self.last_kbd:.2f} mouse_age={now-self.last_mouse:.2f}")

    def on_frame(self, now):
        """One SYN_REPORT boundary: derive lifecycle + zone + execution."""
        down = self.slot0_down()
        if down and not self.touching:
            self.begin_touch(now)
        if not down and self.touching:
            self.end_touch(now)
            return
        if not self.touching:
            return
        pos = self.slot0_pos()
        if pos is None:
            return
        x, y = pos
        if now - self.touch_start > 20.0:  # long slide: re-anchor, keep zone
            log("long touch >20s, re-anchor")
            self.touch_start = now
            self.start_x, self.start_y = x, y
            self.last_step_y = y
            self.top_fired = False
        if self.zone is None:
            self.decide_zone(now, pos)
        if self.zone == "center":
            self.last_mouse = now  # pad-as-mouse counts as mouse activity
            return
        if not self.unlocked(now):
            return  # locks gate execution only; zone stays decided
        if self.zone == "right":
            dy = self.last_step_y - y
            if abs(dy) >= EDGE_STEP:
                cmd = "wpctl set-volume @DEFAULT_AUDIO_SINK@ 3%+ -l 1.0" if dy > 0 else \
                      "wpctl set-volume @DEFAULT_AUDIO_SINK@ 3%- -l 1.0"
                run_bg(["bash", "-c", cmd + " && qs ipc call shell osdVolume"])
                self.last_step_y = y
        elif self.zone == "left":
            dy = self.last_step_y - y
            if abs(dy) >= EDGE_STEP:
                cmd = "brightnessctl -d intel_backlight set 4%+" if dy > 0 else \
                      "brightnessctl -d intel_backlight set 4%-"
                run_bg(["bash", "-c", cmd + " && qs ipc call shell osdBrightness"])
                self.last_step_y = y
        elif self.zone == "top" and not self.top_fired:
            dx = x - self.start_x
            if dx >= TOP_SLIDE:
                run_bg(["bash", "-c", "playerctl next && qs ipc call shell mediaAction next"])
                self.top_fired = True
            elif dx <= -TOP_SLIDE:
                run_bg(["bash", "-c", "playerctl previous && qs ipc call shell mediaAction prev"])
                self.top_fired = True

    # -- event ingestion -----------------------------------------------------
    def feed_touchpad(self, data, now):
        for i in range(0, len(data) - EVENT_SIZE + 1, EVENT_SIZE):
            _sec, _usec, etype, code, val = struct.unpack_from(EVENT_FMT, data, i)
            if etype == EV_SYN:
                if code == SYN_DROPPED:
                    log("SYN_DROPPED: clearing slot snapshot (resync on next frames)")
                    self.slots.clear()
                    self.btn_touch = False
                    self.end_touch(now, reason="syn_dropped")
                    continue
                self.last_tp_event = now
                self.on_frame(now)
            elif etype == EV_ABS:
                if code == ABS_MT_SLOT:
                    self.cur_slot = val
                    self.slots.setdefault(val, {})
                elif code == ABS_MT_TRACKING_ID:
                    self.has_tracking = True
                    self.slots.setdefault(self.cur_slot, {})["id"] = val
                elif self.cur_slot == 0:
                    s = self.slots.setdefault(0, {})
                    if code in (ABS_MT_POSITION_X, ABS_X):
                        s["x"] = val
                    elif code in (ABS_MT_POSITION_Y, ABS_Y):
                        s["y"] = val
            elif etype == EV_KEY and code == BTN_TOUCH:
                self.btn_touch = (val == 1)

    def feed_aux(self, fd, data, now):
        is_kbd = fd in self.kbd_fds
        for i in range(0, len(data) - EVENT_SIZE + 1, EVENT_SIZE):
            _s, _u, etype, _code, val = struct.unpack_from(EVENT_FMT, data, i)
            if is_kbd:
                if etype == EV_KEY and val in (1, 2):
                    self.last_kbd = now
            elif etype in (EV_REL, EV_KEY):
                self.last_mouse = now

    # -- main loop -----------------------------------------------------------
    def run(self):
        if self.tp_fd is None:
            time.sleep(5)
            return
        watch = [self.tp_fd] + sorted(self.kbd_fds) + sorted(self.mouse_fds)
        i2c_target = self._i2c_target()
        last_dev_check = time.monotonic()
        while True:
            try:
                rlist, _, _ = select.select(watch, [], [], 0.5)
            except OSError:
                return
            now = time.monotonic()
            if now - last_dev_check >= 4.0:  # udev re-enumeration check
                last_dev_check = now
                cur = self._i2c_target()
                if cur and cur != i2c_target:
                    return
            if not rlist:
                # No events for a while: if a touch is still marked down but
                # the hardware went quiet, end it (level model re-begins on
                # the next real frame if the finger is truly still there).
                if self.touching and now - self.last_tp_event > 4.0:
                    log("force touch-up (event silence >4s)")
                    self.end_touch(now, reason="silence")
                continue
            for fd in rlist:
                try:
                    data = os.read(fd, EVENT_SIZE * 64)
                except OSError:
                    if fd == self.tp_fd:
                        return
                    continue
                if not data:
                    if fd == self.tp_fd:
                        return
                    continue
                if fd == self.tp_fd:
                    self.feed_touchpad(data, now)
                else:
                    self.feed_aux(fd, data, now)

    @staticmethod
    def _i2c_target():
        paths = sorted(glob.glob("/dev/input/by-path/*i2c*event-mouse"))
        return os.path.realpath(paths[0]) if paths else None

    def close(self):
        for fd in [self.tp_fd] + sorted(self.kbd_fds) + sorted(self.mouse_fds):
            if fd is not None:
                try:
                    os.close(fd)
                except OSError:
                    pass


def main():
    while True:
        d = Daemon()
        try:
            d.run()
        finally:
            d.close()
        time.sleep(1.0)


if __name__ == "__main__":
    main()
