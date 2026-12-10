//! Pure Super_L tap detector (Rust) -> toggles Quickshell HomePanel (`qs ipc call shell hub`).
//!
//! Build:
//!   rustc --edition 2024 -O -o ~/.local/bin/super-tap ~/PC/scripts/super-tap.rs
//! Test:
//!   rustc --edition 2024 --test -O -o /tmp/super-tap-test ~/PC/scripts/super-tap.rs && /tmp/super-tap-test
//!
//! Improvements over super-tap.py:
//! - Filters strictly to keyboards (EVIOCGBIT: KEY_LEFTMETA + KEY_A + KEY_SPACE) instead of
//!   opening every /dev/input/event* device (fixes 1000Hz mouse/touchpad wakeup burn).
//! - Dynamic hotplug rescanning every 3s (USB/Bluetooth keyboards) + immediate disconnect cleanup.
//! - Typed signed `InputEvent`, non-blocking worker thread with 2s timeout (zero zombies).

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
const KEY_A: u16 = 30;
const KEY_SPACE: u16 = 57;
const KEY_LEFTMETA: u16 = 125;

const UP: i32 = 0;
const DOWN: i32 = 1;
const TAP_MAX_SEC: f64 = 0.35;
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

fn is_keyboard_with_meta(fd: i32) -> bool {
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
    has_bit(&key_bits, KEY_LEFTMETA) && has_bit(&key_bits, KEY_A) && has_bit(&key_bits, KEY_SPACE)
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
        if is_keyboard_with_meta(fd) {
            let name = device_name(fd);
            found.push((path, name));
        }
        unsafe { sys::close(fd) };
    }
    found
}

#[derive(Default)]
struct TapState {
    meta_down: bool,
    meta_time: f64,
    other_pressed: bool,
}

impl TapState {
    /// Returns true when a pure Super_L tap completed.
    fn feed(&mut self, ev: InputEvent, now: f64) -> bool {
        if ev.kind != EV_KEY {
            return false;
        }
        if ev.code == KEY_LEFTMETA {
            if ev.value == DOWN {
                self.meta_down = true;
                self.meta_time = now;
                self.other_pressed = false;
            } else if ev.value == UP {
                let fire = self.meta_down
                    && !self.other_pressed
                    && (now - self.meta_time) < TAP_MAX_SEC;
                self.meta_down = false;
                return fire;
            }
        } else if self.meta_down && ev.value == DOWN {
            self.other_pressed = true;
        }
        false
    }
}

fn spawn_hub_worker() -> SyncSender<()> {
    let (tx, rx) = mpsc::sync_channel::<()>(2);
    thread::spawn(move || {
        while rx.recv().is_ok() {
            let Ok(mut child) = Command::new("qs")
                .args(["ipc", "call", "shell", "hub"])
                .stdin(Stdio::null())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .spawn()
            else {
                log_line("error: failed to spawn qs");
                continue;
            };
            let deadline = Instant::now() + Duration::from_secs(2);
            loop {
                match child.try_wait() {
                    Ok(Some(_)) => break,
                    Ok(None) if Instant::now() >= deadline => {
                        let _ = child.kill();
                        let _ = child.wait();
                        log_line("timeout: killed qs ipc call");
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

fn sync_devices(devs: &mut HashMap<PathBuf, OpenDev>) {
    let found = discover_keyboards();
    let desired: HashSet<PathBuf> = found.iter().map(|(p, _)| p.clone()).collect();
    let gone: Vec<PathBuf> = devs.keys().filter(|p| !desired.contains(*p)).cloned().collect();
    for p in gone {
        if let Some(d) = devs.remove(&p) {
            log_line(&format!("kbd removed: {} [{}]", p.display(), d.name));
            unsafe { sys::close(d.fd) };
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

    log_line("super-tap (rust) starting");
    let tx = spawn_hub_worker();
    let mut devs: HashMap<PathBuf, OpenDev> = HashMap::new();
    let mut state = TapState::default();
    sync_devices(&mut devs);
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
            sync_devices(&mut devs);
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
                        }
                        break;
                    }
                    if n == 0 {
                        break;
                    }
                    let count = (n as usize) / size_of::<InputEvent>();
                    for &ev in &buf[..count] {
                        if state.feed(ev, now) {
                            let _ = tx.try_send(());
                        }
                    }
                }
            }
        }

        if now - last_rescan >= RESCAN_SEC {
            last_rescan = now;
            sync_devices(&mut devs);
        }
    }

    for (_, d) in devs.drain() {
        unsafe { sys::close(d.fd) };
    }
    log_line("super-tap (rust) stopped");
}

#[cfg(test)]
mod tests {
    use super::*;

    fn key(code: u16, value: i32) -> InputEvent {
        InputEvent { tv_sec: 0, tv_usec: 0, kind: EV_KEY, code, value }
    }

    #[test]
    fn pure_tap_fires_and_combo_does_not() {
        let mut st = TapState::default();
        assert!(!st.feed(key(KEY_LEFTMETA, DOWN), 10.0));
        assert!(st.feed(key(KEY_LEFTMETA, UP), 10.12));

        // Super + A combo must NOT fire
        assert!(!st.feed(key(KEY_LEFTMETA, DOWN), 20.0));
        assert!(!st.feed(key(KEY_A, DOWN), 20.05));
        assert!(!st.feed(key(KEY_A, UP), 20.08));
        assert!(!st.feed(key(KEY_LEFTMETA, UP), 20.12));

        // Long hold (>0.35s) must NOT fire
        assert!(!st.feed(key(KEY_LEFTMETA, DOWN), 30.0));
        assert!(!st.feed(key(KEY_LEFTMETA, UP), 30.50));
    }
}
