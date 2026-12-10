//! Hold-to-talk bridge for Hex on Niri (Rust) — Shift+Space -> `hex dictation start|stop`.
//!
//! Build:
//!   rustc --edition 2024 -O -o ~/.local/bin/hex-ptt ~/PC/scripts/hex-ptt.rs
//! Test:
//!   rustc --edition 2024 --test -O -o /tmp/hex-ptt-test ~/PC/scripts/hex-ptt.rs && /tmp/hex-ptt-test
//!
//! Improvements over hex-ptt.py:
//! - Dynamic hotplug rescanning every 3s (USB/Bluetooth keyboards) + safe stop if a keyboard
//!   disconnects mid-recording.
//! - Tracks left & right Shift independently (`left_shift || right_shift`).
//! - Non-blocking worker thread with 10s timeout (never stalls evdev poll loop).
//! - Logs to journald only (no duplicate unbounded ~/.local/share/hex/ptt.log).

use std::collections::{HashMap, HashSet};
use std::ffi::CString;
use std::fs;
use std::io::{self, Write};
use std::mem::size_of;
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, SyncSender};
use std::thread;
use std::time::{Duration, Instant};

const EV_KEY: u16 = 0x01;
const KEY_LEFTSHIFT: u16 = 0x2a;
const KEY_RIGHTSHIFT: u16 = 0x36;
const KEY_SPACE: u16 = 0x39;

const UP: i32 = 0;
const DOWN: i32 = 1;
const REPEAT: i32 = 2;
const RESCAN_SEC: f64 = 3.0;

static SHUTDOWN: AtomicBool = AtomicBool::new(false);

fn log_line(msg: &str) {
    let mut out = io::stdout().lock();
    let _ = writeln!(out, "{msg}");
    let _ = out.flush();
}

mod sys {
    use std::ffi::c_void;

    pub const O_RDONLY: i32 = 0;
    pub const O_NONBLOCK: i32 = 0o4000;
    pub const O_CLOEXEC: i32 = 0o2000000;

    pub const POLLIN: i16 = 0x0001;
    pub const POLLERR: i16 = 0x0008;
    pub const POLLHUP: i16 = 0x0010;
    pub const POLLNVAL: i16 = 0x0020;

    pub const EAGAIN: i32 = 11;
    pub const EINTR: i32 = 4;
    pub const CLOCK_MONOTONIC: i32 = 1;
    pub const SIGINT: i32 = 2;
    pub const SIGTERM: i32 = 15;

    #[repr(C)]
    #[derive(Clone, Copy)]
    pub struct PollFd {
        pub fd: i32,
        pub events: i16,
        pub revents: i16,
    }

    #[repr(C)]
    #[derive(Clone, Copy, Default)]
    pub struct Timespec {
        pub tv_sec: i64,
        pub tv_nsec: i64,
    }

    unsafe extern "C" {
        pub fn open(pathname: *const i8, flags: i32, ...) -> i32;
        pub fn close(fd: i32) -> i32;
        pub fn read(fd: i32, buf: *mut c_void, count: usize) -> isize;
        pub fn ioctl(fd: i32, request: u64, ...) -> i32;
        pub fn poll(fds: *mut PollFd, nfds: u64, timeout: i32) -> i32;
        pub fn clock_gettime(clk_id: i32, tp: *mut Timespec) -> i32;
        pub fn signal(sig: i32, handler: extern "C" fn(i32)) -> usize;
        fn __errno_location() -> *mut i32;
    }

    pub fn last_errno() -> i32 {
        unsafe { *__errno_location() }
    }

    pub fn monotonic() -> f64 {
        let mut ts = Timespec::default();
        if unsafe { clock_gettime(CLOCK_MONOTONIC, &mut ts) } == 0 {
            ts.tv_sec as f64 + (ts.tv_nsec as f64) * 1e-9
        } else {
            0.0
        }
    }
}

extern "C" fn handle_signal(_sig: i32) {
    SHUTDOWN.store(true, Ordering::SeqCst);
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct InputEvent {
    tv_sec: i64,
    tv_usec: i64,
    kind: u16,
    code: u16,
    value: i32,
}

fn eviocgbit(ev: u16, len: usize) -> u64 {
    0x8000_4520u64 | ((ev as u64) & 0xff) | ((len as u64) << 16)
}

fn eviocgname(len: usize) -> u64 {
    0x8000_4506u64 | ((len as u64) << 16)
}

fn has_bit(bits: &[u8], bit: u16) -> bool {
    let idx = (bit as usize) / 8;
    let off = (bit as usize) % 8;
    idx < bits.len() && (bits[idx] & (1u8 << off)) != 0
}

fn open_nonblock(path: &Path) -> Option<i32> {
    let cpath = CString::new(path.as_os_str().as_bytes()).ok()?;
    let fd = unsafe { sys::open(cpath.as_ptr(), sys::O_RDONLY | sys::O_NONBLOCK | sys::O_CLOEXEC) };
    if fd >= 0 { Some(fd) } else { None }
}

fn device_name(fd: i32) -> String {
    let mut buf = [0u8; 256];
    let rc = unsafe { sys::ioctl(fd, eviocgname(buf.len()), buf.as_mut_ptr()) };
    if rc > 0 {
        let end = buf.iter().position(|&b| b == 0).unwrap_or(buf.len());
        String::from_utf8_lossy(&buf[..end]).trim().to_string()
    } else {
        String::new()
    }
}

fn is_ptt_keyboard(fd: i32) -> bool {
    let mut ev_bits = [0u8; 8];
    if unsafe { sys::ioctl(fd, eviocgbit(0, ev_bits.len()), ev_bits.as_mut_ptr()) } < 0 {
        return false;
    }
    if !has_bit(&ev_bits, EV_KEY) {
        return false;
    }
    let mut key_bits = [0u8; 96];
    if unsafe { sys::ioctl(fd, eviocgbit(EV_KEY, key_bits.len()), key_bits.as_mut_ptr()) } < 0 {
        return false;
    }
    has_bit(&key_bits, KEY_SPACE)
        && (has_bit(&key_bits, KEY_LEFTSHIFT) || has_bit(&key_bits, KEY_RIGHTSHIFT))
}

fn discover_keyboards() -> Vec<(PathBuf, String)> {
    let mut found = Vec::new();
    let Ok(rd) = fs::read_dir("/dev/input") else {
        return found;
    };
    let mut paths: Vec<PathBuf> = rd
        .flatten()
        .map(|e| e.path())
        .filter(|p| {
            p.file_name()
                .and_then(|n| n.to_str())
                .map_or(false, |s| s.starts_with("event") && s[5..].chars().all(|c| c.is_ascii_digit()))
        })
        .collect();
    paths.sort();

    for path in paths {
        let Some(fd) = open_nonblock(&path) else {
            continue;
        };
        if is_ptt_keyboard(fd) {
            let name = device_name(fd);
            found.push((path, name));
        }
        unsafe { sys::close(fd) };
    }
    found
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum HexCmd {
    Start,
    Stop,
}

#[derive(Default)]
struct PttState {
    left_shift: bool,
    right_shift: bool,
    space_down: bool,
    recording: bool,
}

impl PttState {
    fn shift_down(&self) -> bool {
        self.left_shift || self.right_shift
    }

    fn feed(&mut self, ev: InputEvent) -> Option<HexCmd> {
        if ev.kind != EV_KEY || ev.value == REPEAT {
            return None;
        }
        match ev.code {
            KEY_LEFTSHIFT => {
                self.left_shift = ev.value == DOWN;
                if !self.shift_down() && self.recording && !self.space_down {
                    self.recording = false;
                    return Some(HexCmd::Stop);
                }
            }
            KEY_RIGHTSHIFT => {
                self.right_shift = ev.value == DOWN;
                if !self.shift_down() && self.recording && !self.space_down {
                    self.recording = false;
                    return Some(HexCmd::Stop);
                }
            }
            KEY_SPACE => {
                if ev.value == DOWN {
                    self.space_down = true;
                    if self.shift_down() && !self.recording {
                        self.recording = true;
                        return Some(HexCmd::Start);
                    }
                } else if ev.value == UP {
                    self.space_down = false;
                    if self.recording {
                        self.recording = false;
                        return Some(HexCmd::Stop);
                    }
                }
            }
            _ => {}
        }
        None
    }

    fn reset_on_disconnect(&mut self) -> Option<HexCmd> {
        self.left_shift = false;
        self.right_shift = false;
        self.space_down = false;
        if self.recording {
            self.recording = false;
            Some(HexCmd::Stop)
        } else {
            None
        }
    }
}

fn spawn_hex_worker() -> SyncSender<HexCmd> {
    let (tx, rx) = mpsc::sync_channel::<HexCmd>(8);
    thread::spawn(move || {
        while let Ok(cmd) = rx.recv() {
            let action = match cmd {
                HexCmd::Start => "start",
                HexCmd::Stop => "stop",
            };
            log_line(&format!("hex dictation {action}"));
            let Ok(mut child) = Command::new("/usr/bin/hex")
                .args(["dictation", action])
                .stdin(Stdio::null())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .spawn()
            else {
                log_line(&format!("error: failed to spawn /usr/bin/hex dictation {action}"));
                continue;
            };
            let deadline = Instant::now() + Duration::from_secs(10);
            loop {
                match child.try_wait() {
                    Ok(Some(st)) => {
                        if !st.success() {
                            log_line(&format!("hex dictation {action} exited {st}"));
                        }
                        break;
                    }
                    Ok(None) if Instant::now() >= deadline => {
                        let _ = child.kill();
                        let _ = child.wait();
                        log_line(&format!("timeout: killed hex dictation {action}"));
                        break;
                    }
                    Ok(None) => thread::sleep(Duration::from_millis(10)),
                    Err(_) => break,
                }
            }
        }
    });
    tx
}

struct OpenDev {
    fd: i32,
    name: String,
}

fn sync_devices(devs: &mut HashMap<PathBuf, OpenDev>, state: &mut PttState, tx: &SyncSender<HexCmd>) {
    let found = discover_keyboards();
    let desired: HashSet<PathBuf> = found.iter().map(|(p, _)| p.clone()).collect();
    let gone: Vec<PathBuf> = devs.keys().filter(|p| !desired.contains(*p)).cloned().collect();
    for p in gone {
        if let Some(d) = devs.remove(&p) {
            log_line(&format!("kbd removed: {} [{}]", p.display(), d.name));
            unsafe { sys::close(d.fd) };
            if let Some(cmd) = state.reset_on_disconnect() {
                let _ = tx.try_send(cmd);
            }
        }
    }
    for (p, name) in found {
        if devs.contains_key(&p) {
            continue;
        }
        if let Some(fd) = open_nonblock(&p) {
            log_line(&format!("kbd added: {} [{}]", p.display(), name));
            devs.insert(p, OpenDev { fd, name });
        }
    }
}

fn main() {
    unsafe {
        sys::signal(sys::SIGINT, handle_signal);
        sys::signal(sys::SIGTERM, handle_signal);
    }

    log_line("hex-ptt (rust) starting");
    let tx = spawn_hex_worker();
    let mut devs: HashMap<PathBuf, OpenDev> = HashMap::new();
    let mut state = PttState::default();
    sync_devices(&mut devs, &mut state, &tx);
    let mut last_rescan = sys::monotonic();

    let mut buf = [InputEvent::default(); 32];
    let byte_cap = buf.len() * size_of::<InputEvent>();

    while !SHUTDOWN.load(Ordering::SeqCst) {
        let paths: Vec<PathBuf> = devs.keys().cloned().collect();
        let mut pfds: Vec<sys::PollFd> = paths
            .iter()
            .map(|p| sys::PollFd {
                fd: devs[p].fd,
                events: sys::POLLIN,
                revents: 0,
            })
            .collect();

        if pfds.is_empty() {
            thread::sleep(Duration::from_secs(1));
            sync_devices(&mut devs, &mut state, &tx);
            last_rescan = sys::monotonic();
            continue;
        }

        let rc = unsafe { sys::poll(pfds.as_mut_ptr(), pfds.len() as u64, 1000) };
        let now = sys::monotonic();

        if rc > 0 {
            for (i, path) in paths.iter().enumerate() {
                let rev = pfds[i].revents;
                if (rev & (sys::POLLERR | sys::POLLHUP | sys::POLLNVAL)) != 0 {
                    if let Some(d) = devs.remove(path) {
                        log_line(&format!("kbd disconnected: {} [{}]", path.display(), d.name));
                        unsafe { sys::close(d.fd) };
                        if let Some(cmd) = state.reset_on_disconnect() {
                            let _ = tx.try_send(cmd);
                        }
                    }
                    continue;
                }
                if (rev & sys::POLLIN) == 0 {
                    continue;
                }
                let fd = devs[path].fd;
                loop {
                    let n = unsafe { sys::read(fd, buf.as_mut_ptr() as *mut _, byte_cap) };
                    if n < 0 {
                        let err = sys::last_errno();
                        if err == sys::EAGAIN || err == sys::EINTR {
                            break;
                        }
                        if let Some(d) = devs.remove(path) {
                            log_line(&format!("kbd read error errno={err}: {} [{}]", path.display(), d.name));
                            unsafe { sys::close(d.fd) };
                            if let Some(cmd) = state.reset_on_disconnect() {
                                let _ = tx.try_send(cmd);
                            }
                        }
                        break;
                    }
                    if n == 0 {
                        break;
                    }
                    let count = (n as usize) / size_of::<InputEvent>();
                    for &ev in &buf[..count] {
                        if let Some(cmd) = state.feed(ev) {
                            let _ = tx.try_send(cmd);
                        }
                    }
                }
            }
        }

        if now - last_rescan >= RESCAN_SEC {
            last_rescan = now;
            sync_devices(&mut devs, &mut state, &tx);
        }
    }

    if let Some(cmd) = state.reset_on_disconnect() {
        let _ = tx.try_send(cmd);
    }
    for (_, d) in devs.drain() {
        unsafe { sys::close(d.fd) };
    }
    log_line("hex-ptt (rust) stopped");
}

#[cfg(test)]
mod tests {
    use super::*;

    fn key(code: u16, value: i32) -> InputEvent {
        InputEvent { tv_sec: 0, tv_usec: 0, kind: EV_KEY, code, value }
    }

    #[test]
    fn shift_space_starts_and_release_stops() {
        let mut st = PttState::default();
        assert_eq!(st.feed(key(KEY_SPACE, DOWN)), None);
        assert_eq!(st.feed(key(KEY_SPACE, UP)), None);

        assert_eq!(st.feed(key(KEY_LEFTSHIFT, DOWN)), None);
        assert_eq!(st.feed(key(KEY_SPACE, DOWN)), Some(HexCmd::Start));
        // Key repeat must not re-trigger
        assert_eq!(st.feed(key(KEY_SPACE, REPEAT)), None);
        assert_eq!(st.feed(key(KEY_SPACE, UP)), Some(HexCmd::Stop));
        assert_eq!(st.feed(key(KEY_LEFTSHIFT, UP)), None);

        // Disconnect while recording stops cleanly
        assert_eq!(st.feed(key(KEY_RIGHTSHIFT, DOWN)), None);
        assert_eq!(st.feed(key(KEY_SPACE, DOWN)), Some(HexCmd::Start));
        assert_eq!(st.reset_on_disconnect(), Some(HexCmd::Stop));
    }
}
