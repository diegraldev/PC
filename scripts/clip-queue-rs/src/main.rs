//! clip-queue: purely event-driven, low-RAM paste queue for Wayland.
//!
//! Single Rust daemon using `wlr-data-control`:
//! - 0% CPU when idle (`poll(..., -1)` with no timers/threads/forks).
//! - Constant ~2-3 MB RSS even with 20 multi-MB screenshots queued: payloads
//!   live on disk in `$CLIP_QUEUE_DIR/items/` and are only loaded while being
//!   served, then immediately dropped.
//! - Exact self-selection detection via a private per-process marker MIME
//!   (`application/x-clip-queue-owner-<pid>`): never drops rapid copies and
//!   never reads back its own selection.
//! - Fully non-blocking pipe I/O in the main `poll()` loop for both reading
//!   external offers (until true EOF, never truncating large PNGs) and writing
//!   outgoing pastes (handles multi-MB images without blocking Wayland events).
//! - Clean paste-burst coalescing + clipboard-manager guard so background
//!   watchers (`wl-paste --watch cliphist store`, etc.) never consume or
//!   reorder queued items, even across mixed text/image transitions.
//!
//! Subcommands: (none | watch | daemon) | status | clear

use std::fs;
use std::io::Write;
use std::os::fd::{AsFd, AsRawFd, FromRawFd, IntoRawFd, OwnedFd};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use wayland_client::globals::{registry_queue_init, GlobalListContents};
use wayland_client::protocol::{wl_registry, wl_seat};
use wayland_client::{Connection, Dispatch, Proxy, QueueHandle};
use wayland_protocols_wlr::data_control::v1::client::zwlr_data_control_device_v1::{
    Event as DeviceEvent, ZwlrDataControlDeviceV1,
};
use wayland_protocols_wlr::data_control::v1::client::zwlr_data_control_manager_v1::ZwlrDataControlManagerV1;
use wayland_protocols_wlr::data_control::v1::client::zwlr_data_control_offer_v1::{
    Event as OfferEvent, ZwlrDataControlOfferV1,
};
use wayland_protocols_wlr::data_control::v1::client::zwlr_data_control_source_v1::{
    Event as SourceEvent, ZwlrDataControlSourceV1,
};

const MAX_ITEMS: usize = 20;
const DEFAULT_GAP_SEC: f64 = 15.0;

// Coalesce multiple `Send` requests belonging to a single app paste operation
// (e.g. Electron/GTK/Qt requesting a MIME twice). Begins counting only AFTER
// all pipe writes for the current burst have reached completion.
const BURST_SETTLE_MS: u64 = 110;

// Ignore `Send` requests arriving immediately after we call `set_selection`:
// background clipboard managers (`wl-paste --watch cliphist store`, etc.)
// react to `Selection` within ~1-40ms. We still serve them the data so they
// never hang, without advancing the queue.
const MANAGER_GUARD_MS: u64 = 120;

// Deduplicate identical consecutive `Selection` events emitted by apps that
// set the clipboard twice on a single Ctrl+C.
const DUP_COPY_WINDOW_SEC: f64 = 1.5;

// Hard I/O timeout for a single pipe read or write (guards against hung apps).
const IO_TIMEOUT: Duration = Duration::from_secs(5);

// Cap single item size at 64 MiB to protect against pathological offers.
const MAX_ITEM_BYTES: usize = 64 * 1024 * 1024;

const SELF_MIME_PREFIX: &str = "application/x-clip-queue-owner-";

const TEXT_MIMES: &[&str] = &[
    "text/plain;charset=utf-8",
    "text/plain",
    "UTF8_STRING",
    "STRING",
];

fn qdir() -> PathBuf {
    if let Ok(d) = std::env::var("CLIP_QUEUE_DIR") {
        return PathBuf::from(d);
    }
    let home = std::env::var("HOME").unwrap_or_else(|_| "/tmp".into());
    PathBuf::from(home).join(".local/share/clip-queue")
}

fn fnv1a(data: &[u8]) -> u64 {
    let mut h: u64 = 0xcbf29ce484222325;
    for &b in data {
        h ^= b as u64;
        h = h.wrapping_mul(0x100000001b3);
    }
    h
}

fn wall_now() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0)
}

fn set_nonblock(fd: i32) {
    unsafe {
        let flags = libc::fcntl(fd, libc::F_GETFL);
        if flags >= 0 {
            let _ = libc::fcntl(fd, libc::F_SETFL, flags | libc::O_NONBLOCK);
        }
    }
}

fn mime_from_ext(name: &str) -> (&'static str, bool) {
    if name.ends_with(".png") {
        ("image/png", true)
    } else if name.ends_with(".webp") {
        ("image/webp", true)
    } else if name.ends_with(".jpg") || name.ends_with(".jpeg") {
        ("image/jpeg", true)
    } else {
        ("text/plain;charset=utf-8", false)
    }
}

fn ext_from_mime(mime: &str) -> &'static str {
    match mime {
        "image/png" => ".png",
        "image/webp" => ".webp",
        "image/jpeg" => ".jpg",
        _ => ".txt",
    }
}

fn is_text_mime(mime: &str) -> bool {
    mime.starts_with("text/plain") || mime == "UTF8_STRING" || mime == "STRING"
}

fn pick_mime(mimes: &[String]) -> Option<(String, bool)> {
    let has = |m: &str| mimes.iter().any(|x| x == m);
    let has_text = mimes.iter().any(|x| is_text_mime(x));

    // Screenshots and "Copy Image" offer image/* without text/plain.
    if !has_text {
        for img in ["image/png", "image/webp", "image/jpeg"] {
            if has(img) {
                return Some((img.to_string(), true));
            }
        }
    }
    for cand in TEXT_MIMES {
        if has(cand) {
            return Some(((*cand).to_string(), false));
        }
    }
    for img in ["image/png", "image/webp", "image/jpeg"] {
        if has(img) {
            return Some((img.to_string(), true));
        }
    }
    None
}

#[derive(Clone)]
struct ItemMeta {
    file_name: String,
    mime: String,
    is_image: bool,
    hash: u64,
}

struct OfferData {
    mimes: Arc<Mutex<Vec<String>>>,
}

struct PendingOffer {
    offer: ZwlrDataControlOfferV1,
    mimes: Vec<String>,
}

struct PendingRead {
    offer: ZwlrDataControlOfferV1,
    fd: OwnedFd,
    mime: String,
    is_image: bool,
    buf: Vec<u8>,
    started_at: Instant,
    truncated: bool,
}

struct PendingWrite {
    fd: OwnedFd,
    data: Arc<[u8]>,
    offset: usize,
    started_at: Instant,
    is_burst_write: bool,
}

struct App {
    dir: PathBuf,
    self_mime: String,
    manager: Option<ZwlrDataControlManagerV1>,
    devices: Vec<ZwlrDataControlDeviceV1>,

    queue: Vec<ItemMeta>,
    idx: usize,
    fallback: Option<ItemMeta>,

    // Only populated while a paste burst is actively serving an item;
    // dropped on burst finalization so idle heap usage is ~0 bytes.
    burst_cache: Option<(String, Arc<[u8]>)>,

    source: Option<ZwlrDataControlSourceV1>,
    source_mime: String,
    owning: bool,

    // Set when a real user paste is in progress; finalized after all burst
    // writes complete + BURST_SETTLE_MS of quiet.
    burst_idx: Option<usize>,
    last_burst_activity: Instant,

    // Timestamps for distinguishing manager reads right after set_selection.
    last_set: Instant,
    own_confirmed_at: Option<Instant>,

    // Wall-clock timestamp of the most recent queued copy (for 15s burst gap).
    last_queue_wall: f64,
    gap_sec: f64,

    pending_offers: Vec<PendingOffer>,
    pending_reads: Vec<PendingRead>,
    pending_writes: Vec<PendingWrite>,
    saw_initial_selection: bool,
    debug: bool,
}

impl App {
    fn items_dir(&self) -> PathBuf {
        self.dir.join("items")
    }
    fn manifest_path(&self) -> PathBuf {
        self.dir.join("queue.list")
    }
    fn pointer_path(&self) -> PathBuf {
        self.dir.join("pointer")
    }
    fn lastqueue_path(&self) -> PathBuf {
        self.dir.join("lastqueue")
    }

    fn write_pointer(&self) {
        let _ = fs::write(self.pointer_path(), format!("{}\n", self.idx));
    }

    fn write_manifest(&self) {
        let content: String = self
            .queue
            .iter()
            .map(|i| format!("{}\n", i.file_name))
            .collect();
        let tmp = self.dir.join("queue.list.tmp");
        let _ = fs::write(&tmp, content);
        let _ = fs::rename(&tmp, self.manifest_path());
    }

    fn effective(&self) -> Option<&ItemMeta> {
        if !self.queue.is_empty() {
            let i = self.idx.min(self.queue.len() - 1);
            Some(&self.queue[i])
        } else {
            self.fallback.as_ref()
        }
    }

    fn load_item_bytes(&mut self, item: &ItemMeta) -> Option<Arc<[u8]>> {
        if let Some((ref cached_name, ref data)) = self.burst_cache {
            if cached_name == &item.file_name {
                return Some(Arc::clone(data));
            }
        }
        let bytes = fs::read(self.items_dir().join(&item.file_name)).ok()?;
        let arc: Arc<[u8]> = Arc::from(bytes);
        self.burst_cache = Some((item.file_name.clone(), Arc::clone(&arc)));
        Some(arc)
    }

    fn load_state(&mut self) {
        let mut items = Vec::new();
        if let Ok(manifest) = fs::read_to_string(self.manifest_path()) {
            for name in manifest.lines() {
                let name = name.trim();
                if name.is_empty() {
                    continue;
                }
                let path = self.items_dir().join(name);
                if let Ok(bytes) = fs::read(&path) {
                    let (mime, is_image) = mime_from_ext(name);
                    items.push(ItemMeta {
                        file_name: name.to_string(),
                        mime: mime.to_string(),
                        is_image,
                        hash: fnv1a(&bytes),
                    });
                }
            }
        }
        self.queue = items;
        let ptr: usize = fs::read_to_string(self.pointer_path())
            .ok()
            .and_then(|s| s.trim().parse().ok())
            .unwrap_or(0);
        self.idx = ptr.min(self.queue.len());
        self.last_queue_wall = fs::read_to_string(self.lastqueue_path())
            .ok()
            .and_then(|s| s.trim().parse().ok())
            .unwrap_or(0.0);
    }

    fn cleanup_unreferenced_files(&self) {
        let Ok(entries) = fs::read_dir(self.items_dir()) else {
            return;
        };
        for entry in entries.flatten() {
            let name = entry.file_name();
            let Some(name_str) = name.to_str() else {
                continue;
            };
            let keep = self.queue.iter().any(|i| i.file_name == name_str)
                || self
                    .fallback
                    .as_ref()
                    .map(|f| f.file_name == name_str)
                    .unwrap_or(false);
            if !keep {
                let _ = fs::remove_file(entry.path());
            }
        }
    }

    fn refresh_selection(&mut self, qh: &QueueHandle<App>) {
        // A wlr-data-control source can be set as selection only ONCE.
        // Recreate only when we don't currently own the selection or when
        // the effective item's MIME type changed (e.g. text <-> image).
        let eff_mime = match self.effective() {
            Some(it) => it.mime.clone(),
            None => return,
        };
        if self.owning && self.source.is_some() && self.source_mime == eff_mime {
            return;
        }
        let manager = match &self.manager {
            Some(m) => m.clone(),
            None => return,
        };
        let src: ZwlrDataControlSourceV1 = manager.create_data_source(qh, ());
        if is_text_mime(&eff_mime) {
            for m in TEXT_MIMES {
                src.offer((*m).to_string());
            }
        } else {
            src.offer(eff_mime.clone());
        }
        // Private marker so our own Selection event is recognized with 100% accuracy.
        src.offer(self.self_mime.clone());

        for dev in &self.devices {
            dev.set_selection(Some(&src));
        }
        if let Some(old) = self.source.replace(src) {
            old.destroy();
        }
        self.source_mime = eff_mime;
        self.owning = true;
        self.last_set = Instant::now();
        self.own_confirmed_at = None;
        if self.debug {
            eprintln!("clip-queue[dbg]: set_selection mime={}", self.source_mime);
        }
    }

    fn has_active_burst_writes(&self) -> bool {
        self.pending_writes.iter().any(|w| w.is_burst_write)
    }

    fn finalize_burst(&mut self, qh: &QueueHandle<App>) {
        let Some(bi) = self.burst_idx.take() else {
            return;
        };
        self.burst_cache = None;
        if !self.queue.is_empty() {
            self.idx = (bi + 1).min(self.queue.len());
            self.write_pointer();
            if self.debug {
                eprintln!(
                    "clip-queue[dbg]: finalize_burst -> idx={}/{}",
                    self.idx,
                    self.queue.len()
                );
            }
        }
        self.refresh_selection(qh);
    }

    fn release_selection(&mut self) {
        self.owning = false;
        self.source_mime.clear();
        if let Some(src) = self.source.take() {
            for dev in &self.devices {
                dev.set_selection(None);
            }
            src.destroy();
        }
    }

    fn append_external(
        &mut self,
        qh: &QueueHandle<App>,
        item_bytes: Vec<u8>,
        mime: String,
        is_image: bool,
    ) {
        if item_bytes.is_empty() {
            return;
        }
        // If a paste burst was in flight right before this copy, settle it first.
        if self.burst_idx.is_some() {
            let bi = self.burst_idx.take().unwrap();
            self.burst_cache = None;
            if !self.queue.is_empty() {
                self.idx = (bi + 1).min(self.queue.len());
            }
        }

        let new_hash = fnv1a(&item_bytes);
        let now = wall_now();

        // Deduplicate apps that emit two identical Selection events for one copy.
        if !self.queue.is_empty()
            && self.idx == 0
            && self.queue.last().map(|t| t.hash) == Some(new_hash)
            && now - self.last_queue_wall <= DUP_COPY_WINDOW_SEC
        {
            // External event displaced our ownership; re-take it.
            self.refresh_selection(qh);
            return;
        }

        let mut reset = false;
        if !self.queue.is_empty() {
            if self.idx > 0 {
                // Previous burst was already being pasted (partially or fully):
                // a new copy starts a fresh burst so Ctrl+V pastes the new copy.
                reset = true;
            } else if self.last_queue_wall > 0.0 && now - self.last_queue_wall > self.gap_sec {
                // Idle gap > 15s: start a fresh burst.
                reset = true;
            } else if self.queue.len() >= MAX_ITEMS {
                reset = true;
            }
        }

        if reset {
            let olds: Vec<String> = self.queue.drain(..).map(|i| i.file_name).collect();
            for name in olds {
                let _ = fs::remove_file(self.items_dir().join(name));
            }
            self.idx = 0;
            self.burst_cache = None;
        }

        if let Some(old_fb) = self.fallback.take() {
            let _ = fs::remove_file(self.items_dir().join(old_fb.file_name));
        }

        let ext = ext_from_mime(&mime);
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let name = format!("{}-{:08x}{}", nanos, (new_hash & 0xffffffff) as u32, ext);
        if let Err(e) = fs::write(self.items_dir().join(&name), &item_bytes) {
            eprintln!("clip-queue: write item failed: {}", e);
            return;
        }
        let len = item_bytes.len();
        self.queue.push(ItemMeta {
            file_name: name,
            mime,
            is_image,
            hash: new_hash,
        });
        self.last_queue_wall = now;
        let _ = fs::write(self.lastqueue_path(), format!("{}\n", self.last_queue_wall));
        self.write_manifest();
        self.write_pointer();
        self.refresh_selection(qh);
        eprintln!(
            "clip-queue: queued {} ({} B, {} items)",
            if is_image { "image" } else { "text" },
            len,
            self.queue.len()
        );
    }

    fn handle_clear_reload(&mut self, qh: &QueueHandle<App>) {
        self.burst_idx = None;
        self.burst_cache = None;
        let tail = self.queue.last().cloned();
        self.load_state();
        if self.queue.is_empty() {
            if let Some(t) = tail {
                self.fallback = Some(t);
            }
            self.idx = 0;
        }
        self.cleanup_unreferenced_files();
        if self.effective().is_none() {
            self.release_selection();
            return;
        }
        self.refresh_selection(qh);
    }

    fn start_read_offer(&mut self, pend: PendingOffer) {
        let Some((mime, is_image)) = pick_mime(&pend.mimes) else {
            pend.offer.destroy();
            return;
        };
        let mut fds = [0i32; 2];
        if unsafe { libc::pipe2(fds.as_mut_ptr(), libc::O_CLOEXEC | libc::O_NONBLOCK) } != 0 {
            pend.offer.destroy();
            return;
        }
        let read_fd = unsafe { OwnedFd::from_raw_fd(fds[0]) };
        let write_fd = unsafe { OwnedFd::from_raw_fd(fds[1]) };
        pend.offer.receive(mime.clone(), write_fd.as_fd());
        // Drop our write end so EOF is delivered as soon as the source closes its dup.
        drop(write_fd);
        self.pending_reads.push(PendingRead {
            offer: pend.offer,
            fd: read_fd,
            mime,
            is_image,
            buf: Vec::new(),
            started_at: Instant::now(),
            truncated: false,
        });
    }

    fn is_within_manager_guard(&self) -> bool {
        let anchor = self.own_confirmed_at.unwrap_or(self.last_set);
        anchor.elapsed() < Duration::from_millis(MANAGER_GUARD_MS)
    }

    fn begin_nonblock_write(&mut self, fd: OwnedFd, data: Arc<[u8]>, is_burst_write: bool) {
        let raw = fd.as_raw_fd();
        set_nonblock(raw);
        let mut offset = 0usize;
        while offset < data.len() {
            let n = unsafe {
                libc::write(
                    raw,
                    data[offset..].as_ptr() as *const libc::c_void,
                    data.len() - offset,
                )
            };
            if n > 0 {
                offset += n as usize;
            } else if n < 0 {
                let err = std::io::Error::last_os_error();
                if err.raw_os_error() == Some(libc::EINTR) {
                    continue;
                }
                if err.raw_os_error() == Some(libc::EAGAIN)
                    || err.raw_os_error() == Some(libc::EWOULDBLOCK)
                {
                    // Hand off the remainder to the main poll() loop.
                    self.pending_writes.push(PendingWrite {
                        fd,
                        data,
                        offset,
                        started_at: Instant::now(),
                        is_burst_write,
                    });
                    return;
                }
                // EPIPE or fatal error: close fd.
                return;
            } else {
                return;
            }
        }
        // Completed synchronously in one or more non-blocking writes; fd drops and closes cleanly.
        if is_burst_write {
            self.last_burst_activity = Instant::now();
        }
    }
}

impl Dispatch<wl_registry::WlRegistry, GlobalListContents> for App {
    fn event(
        _state: &mut Self,
        _proxy: &wl_registry::WlRegistry,
        _event: wl_registry::Event,
        _data: &GlobalListContents,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<wl_seat::WlSeat, ()> for App {
    fn event(
        _state: &mut Self,
        _proxy: &wl_seat::WlSeat,
        _event: <wl_seat::WlSeat as Proxy>::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<ZwlrDataControlManagerV1, ()> for App {
    fn event(
        _state: &mut Self,
        _proxy: &ZwlrDataControlManagerV1,
        _event: <ZwlrDataControlManagerV1 as Proxy>::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<ZwlrDataControlOfferV1, OfferData> for App {
    fn event(
        _state: &mut Self,
        _proxy: &ZwlrDataControlOfferV1,
        event: <ZwlrDataControlOfferV1 as Proxy>::Event,
        data: &OfferData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        if let OfferEvent::Offer { mime_type } = event {
            if let Ok(mut guard) = data.mimes.lock() {
                guard.push(mime_type);
            }
        }
    }
}

impl Dispatch<ZwlrDataControlDeviceV1, ()> for App {
    fn event(
        state: &mut Self,
        _proxy: &ZwlrDataControlDeviceV1,
        event: <ZwlrDataControlDeviceV1 as Proxy>::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            DeviceEvent::DataOffer { .. } => {}
            DeviceEvent::Selection { id } => {
                // Compositor reports the pre-existing clipboard on startup: ignore it.
                if !state.saw_initial_selection {
                    state.saw_initial_selection = true;
                    if state.source.is_none() {
                        if let Some(offer) = id {
                            offer.destroy();
                        }
                        return;
                    }
                }
                let Some(offer) = id else {
                    state.owning = false;
                    return;
                };
                let mimes = offer
                    .data::<OfferData>()
                    .and_then(|d| d.mimes.lock().ok().map(|g| g.clone()))
                    .unwrap_or_default();

                // Exact self-selection recognition via our private marker MIME.
                if mimes.iter().any(|m| m == &state.self_mime) {
                    offer.destroy();
                    state.own_confirmed_at = Some(Instant::now());
                    if state.debug {
                        eprintln!(
                            "clip-queue[dbg]: own selection confirmed ({} ms)",
                            state.last_set.elapsed().as_millis()
                        );
                    }
                    return;
                }
                // Ignore any stale marker from a previous clip-queue PID during restart.
                if mimes.iter().any(|m| m.starts_with(SELF_MIME_PREFIX)) {
                    offer.destroy();
                    return;
                }

                state.owning = false;
                state.pending_offers.push(PendingOffer { offer, mimes });
            }
            DeviceEvent::PrimarySelection { id } => {
                if let Some(offer) = id {
                    offer.destroy();
                }
            }
            _ => {}
        }
    }

    wayland_client::event_created_child!(App, ZwlrDataControlDeviceV1, [
        wayland_protocols_wlr::data_control::v1::client::zwlr_data_control_device_v1::EVT_DATA_OFFER_OPCODE => (
            ZwlrDataControlOfferV1,
            OfferData {
                mimes: Arc::new(Mutex::new(Vec::new()))
            }
        )
    ]);
}

impl Dispatch<ZwlrDataControlSourceV1, ()> for App {
    fn event(
        state: &mut Self,
        proxy: &ZwlrDataControlSourceV1,
        event: <ZwlrDataControlSourceV1 as Proxy>::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            SourceEvent::Cancelled => {
                if state.source.as_ref().map(|s| s.id()) == Some(proxy.id()) {
                    state.source = None;
                    state.owning = false;
                    state.source_mime.clear();
                }
                proxy.destroy();
            }
            SourceEvent::Send { mime_type, fd } => {
                let owned_fd = unsafe { OwnedFd::from_raw_fd(fd.into_raw_fd()) };

                // Ignore late Send events for an already-replaced source.
                if state.source.as_ref().map(|s| s.id()) != Some(proxy.id()) {
                    return;
                }
                // Never serve our internal ownership marker MIME.
                if mime_type == state.self_mime {
                    return;
                }

                // During an active paste burst, serve the frozen burst item.
                let item = match state.burst_idx {
                    Some(bi) if !state.queue.is_empty() => {
                        state.queue.get(bi.min(state.queue.len() - 1)).cloned()
                    }
                    _ => state.effective().cloned(),
                };
                let Some(item) = item else {
                    return;
                };

                let matched = if item.is_image {
                    mime_type == item.mime
                } else {
                    is_text_mime(&mime_type)
                };
                if !matched {
                    return;
                }

                let Some(data) = state.load_item_bytes(&item) else {
                    return;
                };

                // Decide if this Send is a real user paste or a background
                // clipboard manager reacting to our recent `set_selection`.
                let mut is_burst_write = false;
                if state.burst_idx.is_some() {
                    is_burst_write = true;
                    state.last_burst_activity = Instant::now();
                } else if !state.queue.is_empty() && state.idx < state.queue.len() {
                    if !state.is_within_manager_guard() {
                        state.burst_idx = Some(state.idx);
                        state.last_burst_activity = Instant::now();
                        is_burst_write = true;
                        if state.debug {
                            eprintln!(
                                "clip-queue[dbg]: paste burst start idx={} mime={} ({} B)",
                                state.idx,
                                mime_type,
                                data.len()
                            );
                        }
                    } else if state.debug {
                        let elapsed = state
                            .own_confirmed_at
                            .unwrap_or(state.last_set)
                            .elapsed()
                            .as_millis();
                        eprintln!(
                            "clip-queue[dbg]: manager read ignored mime={} ({} ms after set)",
                            mime_type, elapsed
                        );
                    }
                }

                state.begin_nonblock_write(owned_fd, data, is_burst_write);
                // If no burst is active and no write is pending, drop cache immediately.
                if state.burst_idx.is_none() && state.pending_writes.is_empty() {
                    state.burst_cache = None;
                }
            }
            _ => {}
        }
    }
}

static RELOAD_REQUESTED: AtomicBool = AtomicBool::new(false);
static mut WAKE_W: i32 = -1;

extern "C" fn on_usr1(_sig: libc::c_int) {
    RELOAD_REQUESTED.store(true, Ordering::SeqCst);
    unsafe {
        if WAKE_W >= 0 {
            let b = b"x";
            let _ = libc::write(WAKE_W, b.as_ptr() as *const libc::c_void, 1);
        }
    }
}

fn status(dir: &Path) {
    let manifest = fs::read_to_string(dir.join("queue.list")).unwrap_or_default();
    let total = manifest.lines().filter(|l| !l.trim().is_empty()).count();
    let ptr: usize = fs::read_to_string(dir.join("pointer"))
        .ok()
        .and_then(|s| s.trim().parse().ok())
        .unwrap_or(0);
    println!("{} {} {}", total.saturating_sub(ptr), total, ptr);
}

fn daemon_pid(dir: &Path) -> Option<i32> {
    let s = fs::read_to_string(dir.join("server.pid")).ok()?;
    let pid: i32 = s.trim().parse().ok()?;
    if pid > 0 && unsafe { libc::kill(pid, 0) } == 0 {
        Some(pid)
    } else {
        None
    }
}

fn clear_cmd(dir: &Path) {
    let _ = fs::create_dir_all(dir.join("items"));
    let manifest = fs::read_to_string(dir.join("queue.list")).unwrap_or_default();
    let names: Vec<&str> = manifest.lines().filter(|l| !l.trim().is_empty()).collect();
    let tail_name = names.last().copied();
    if let Some(pid) = daemon_pid(dir) {
        let _ = fs::write(dir.join("queue.list"), "");
        let _ = fs::write(dir.join("pointer"), "0\n");
        unsafe { libc::kill(pid, libc::SIGUSR1) };
        eprintln!("clip-queue: cleared (daemon notified)");
        return;
    }
    if let Some(name) = tail_name {
        let path = dir.join("items").join(name);
        if let Ok(bytes) = fs::read(&path) {
            let (mime, is_image) = mime_from_ext(name);
            let mut cmd = std::process::Command::new("wl-copy");
            if is_image {
                cmd.args(["--type", mime]);
            }
            if let Ok(mut child) = cmd.stdin(std::process::Stdio::piped()).spawn() {
                if let Some(mut inp) = child.stdin.take() {
                    let _ = inp.write_all(&bytes);
                }
                let _ = child.wait();
            }
        }
    }
    for n in &names {
        let _ = fs::remove_file(dir.join("items").join(n));
    }
    let _ = fs::write(dir.join("queue.list"), "");
    let _ = fs::write(dir.join("pointer"), "0\n");
    eprintln!("clip-queue: cleared");
}

fn run_daemon(dir: PathBuf) {
    let _ = fs::create_dir_all(dir.join("items"));
    let conn = Connection::connect_to_env().expect("connect to wayland");
    let (globals, mut queue) = registry_queue_init::<App>(&conn).expect("registry init");
    let qh = queue.handle();

    let gap_sec: f64 = std::env::var("CLIP_QUEUE_GAP_SEC")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(DEFAULT_GAP_SEC);
    let debug = std::env::var("CLIP_QUEUE_DEBUG")
        .map(|v| v == "1" || v.eq_ignore_ascii_case("true"))
        .unwrap_or(false);

    let past = Instant::now() - Duration::from_secs(3600);
    let mut state = App {
        dir: dir.clone(),
        self_mime: format!("{}{}", SELF_MIME_PREFIX, std::process::id()),
        manager: None,
        devices: Vec::new(),
        queue: Vec::new(),
        idx: 0,
        fallback: None,
        burst_cache: None,
        source: None,
        source_mime: String::new(),
        owning: false,
        burst_idx: None,
        last_burst_activity: past,
        last_set: past,
        own_confirmed_at: None,
        last_queue_wall: 0.0,
        gap_sec,
        pending_offers: Vec::new(),
        pending_reads: Vec::new(),
        pending_writes: Vec::new(),
        saw_initial_selection: false,
        debug,
    };
    state.load_state();
    state.cleanup_unreferenced_files();

    match globals.bind::<ZwlrDataControlManagerV1, _, _>(&qh, 1..=2, ()) {
        Ok(m) => state.manager = Some(m),
        Err(e) => {
            eprintln!("clip-queue: no data-control manager: {:?}", e);
            return;
        }
    }
    match globals.bind::<wl_seat::WlSeat, _, _>(&qh, 1..=9, ()) {
        Ok(seat) => {
            let dev = state
                .manager
                .as_ref()
                .unwrap()
                .get_data_device(&seat, &qh, ());
            state.devices.push(dev);
        }
        Err(e) => {
            eprintln!("clip-queue: no seat: {:?}", e);
            return;
        }
    }
    if queue.roundtrip(&mut state).is_err() {
        eprintln!("clip-queue: initial roundtrip failed");
        return;
    }

    // Signal pipe for SIGUSR1 (`clip-queue clear`).
    let mut pipefds = [0i32; 2];
    if unsafe { libc::pipe2(pipefds.as_mut_ptr(), libc::O_CLOEXEC | libc::O_NONBLOCK) } != 0 {
        eprintln!("clip-queue: pipe failed");
        return;
    }
    unsafe {
        WAKE_W = pipefds[1];
        let mut sa: libc::sigaction = std::mem::zeroed();
        let handler: extern "C" fn(libc::c_int) = on_usr1;
        sa.sa_sigaction = handler as usize;
        libc::sigemptyset(&mut sa.sa_mask);
        sa.sa_flags = libc::SA_RESTART;
        libc::sigaction(libc::SIGUSR1, &sa, std::ptr::null_mut());
    }

    let _ = fs::write(dir.join("server.pid"), format!("{}\n", std::process::id()));

    if !state.queue.is_empty() {
        state.refresh_selection(&qh);
    }
    eprintln!("clip-queue: daemon ready ({} queued)", state.queue.len());

    let mut read_buf = [0u8; 65536];
    let mut pollfds: Vec<libc::pollfd> = Vec::with_capacity(8);

    loop {
        if queue.dispatch_pending(&mut state).is_err() {
            break;
        }

        // Convert any newly received external offers into non-blocking pipe reads.
        if !state.pending_offers.is_empty() {
            let offers = std::mem::take(&mut state.pending_offers);
            for pend in offers {
                state.start_read_offer(pend);
            }
        }

        if RELOAD_REQUESTED.swap(false, Ordering::SeqCst) {
            state.handle_clear_reload(&qh);
        }

        // Finalize an idle paste burst once all its writes have completed and
        // the quiet settle window has elapsed.
        if state.burst_idx.is_some()
            && !state.has_active_burst_writes()
            && state.last_burst_activity.elapsed() >= Duration::from_millis(BURST_SETTLE_MS)
        {
            state.finalize_burst(&qh);
        }

        // Expire any hung pipe reads/writes (> IO_TIMEOUT).
        let now_inst = Instant::now();
        let mut idx_r = 0;
        while idx_r < state.pending_reads.len() {
            if now_inst.duration_since(state.pending_reads[idx_r].started_at) > IO_TIMEOUT {
                let pr = state.pending_reads.remove(idx_r);
                pr.offer.destroy();
            } else {
                idx_r += 1;
            }
        }
        let mut idx_w = 0;
        while idx_w < state.pending_writes.len() {
            if now_inst.duration_since(state.pending_writes[idx_w].started_at) > IO_TIMEOUT {
                let pw = state.pending_writes.remove(idx_w);
                if pw.is_burst_write {
                    state.last_burst_activity = now_inst;
                }
            } else {
                idx_w += 1;
            }
        }
        if state.burst_idx.is_none() && state.pending_writes.is_empty() {
            state.burst_cache = None;
        }

        // Flush Wayland requests before sleeping in poll().
        if conn.flush().is_err() {
            break;
        }

        let guard = queue.prepare_read();
        let cfd = match &guard {
            Some(g) => g.connection_fd().as_raw_fd(),
            None => {
                // Pending events already in queue; loop and dispatch immediately.
                continue;
            }
        };

        // Compute exact wake timeout: -1 (infinite sleep, 0% CPU) when idle!
        let mut timeout_ms: i32 = -1;
        if state.burst_idx.is_some() && !state.has_active_burst_writes() {
            let elapsed = state.last_burst_activity.elapsed();
            let settle = Duration::from_millis(BURST_SETTLE_MS);
            let rem = settle.saturating_sub(elapsed).as_millis() as i32;
            timeout_ms = rem.max(1);
        }
        if !state.pending_reads.is_empty() || !state.pending_writes.is_empty() {
            let io_t = 500;
            timeout_ms = if timeout_ms < 0 {
                io_t
            } else {
                timeout_ms.min(io_t)
            };
        }

        pollfds.clear();
        pollfds.push(libc::pollfd {
            fd: cfd,
            events: libc::POLLIN,
            revents: 0,
        });
        pollfds.push(libc::pollfd {
            fd: pipefds[0],
            events: libc::POLLIN,
            revents: 0,
        });
        let read_start = pollfds.len();
        for pr in &state.pending_reads {
            pollfds.push(libc::pollfd {
                fd: pr.fd.as_raw_fd(),
                events: libc::POLLIN,
                revents: 0,
            });
        }
        let write_start = pollfds.len();
        for pw in &state.pending_writes {
            pollfds.push(libc::pollfd {
                fd: pw.fd.as_raw_fd(),
                events: libc::POLLOUT,
                revents: 0,
            });
        }

        let pr = unsafe {
            libc::poll(
                pollfds.as_mut_ptr(),
                pollfds.len() as libc::nfds_t,
                timeout_ms,
            )
        };
        if pr < 0 {
            drop(guard);
            continue;
        }

        let wl_revents = pollfds[0].revents;
        let sig_revents = pollfds[1].revents;

        // Read Wayland socket if ready; otherwise drop the read guard cleanly.
        if let Some(g) = guard {
            if wl_revents & (libc::POLLERR | libc::POLLNVAL) != 0 {
                drop(g);
                break;
            }
            if wl_revents & (libc::POLLIN | libc::POLLHUP) != 0 {
                if g.read().is_err() {
                    break;
                }
            } else {
                drop(g);
            }
        }

        // Drain SIGUSR1 wakeup pipe.
        if sig_revents & libc::POLLIN != 0 {
            let mut drain = [0u8; 64];
            loop {
                let n = unsafe {
                    libc::read(
                        pipefds[0],
                        drain.as_mut_ptr() as *mut libc::c_void,
                        drain.len(),
                    )
                };
                if n <= 0 {
                    break;
                }
            }
        }

        // Process readable external offer pipes.
        let mut completed_reads: Vec<PendingRead> = Vec::new();
        let mut i = state.pending_reads.len();
        while i > 0 {
            i -= 1;
            let rev = pollfds[read_start + i].revents;
            if rev & (libc::POLLIN | libc::POLLHUP | libc::POLLERR) == 0 {
                continue;
            }
            let fd = state.pending_reads[i].fd.as_raw_fd();
            let mut done = false;
            loop {
                let n = unsafe {
                    libc::read(
                        fd,
                        read_buf.as_mut_ptr() as *mut libc::c_void,
                        read_buf.len(),
                    )
                };
                if n > 0 {
                    let pr_item = &mut state.pending_reads[i];
                    let take = (n as usize).min(MAX_ITEM_BYTES.saturating_sub(pr_item.buf.len()));
                    if take < n as usize {
                        pr_item.truncated = true;
                    }
                    pr_item.buf.extend_from_slice(&read_buf[..take]);
                } else if n == 0 {
                    done = true;
                    break;
                } else {
                    let err = std::io::Error::last_os_error();
                    if err.raw_os_error() == Some(libc::EINTR) {
                        continue;
                    }
                    if err.raw_os_error() == Some(libc::EAGAIN)
                        || err.raw_os_error() == Some(libc::EWOULDBLOCK)
                    {
                        break;
                    }
                    done = true;
                    break;
                }
            }
            if done {
                completed_reads.push(state.pending_reads.remove(i));
            }
        }
        // Preserve arrival order if multiple reads finished in the same poll().
        completed_reads.reverse();
        for pr_item in completed_reads {
            pr_item.offer.destroy();
            if !pr_item.truncated && !pr_item.buf.is_empty() {
                state.append_external(&qh, pr_item.buf, pr_item.mime, pr_item.is_image);
            }
        }

        // Process writable outgoing paste pipes.
        let mut j = state.pending_writes.len();
        while j > 0 {
            j -= 1;
            let rev = pollfds[write_start + j].revents;
            if rev & (libc::POLLOUT | libc::POLLHUP | libc::POLLERR) == 0 {
                continue;
            }
            let fd = state.pending_writes[j].fd.as_raw_fd();
            let mut finished = false;
            loop {
                let pw = &mut state.pending_writes[j];
                if pw.offset >= pw.data.len() {
                    finished = true;
                    break;
                }
                let n = unsafe {
                    libc::write(
                        fd,
                        pw.data[pw.offset..].as_ptr() as *const libc::c_void,
                        pw.data.len() - pw.offset,
                    )
                };
                if n > 0 {
                    pw.offset += n as usize;
                    if pw.offset >= pw.data.len() {
                        finished = true;
                        break;
                    }
                } else if n < 0 {
                    let err = std::io::Error::last_os_error();
                    if err.raw_os_error() == Some(libc::EINTR) {
                        continue;
                    }
                    if err.raw_os_error() == Some(libc::EAGAIN)
                        || err.raw_os_error() == Some(libc::EWOULDBLOCK)
                    {
                        break;
                    }
                    finished = true;
                    break;
                } else {
                    finished = true;
                    break;
                }
            }
            if finished {
                let pw = state.pending_writes.remove(j);
                if pw.is_burst_write {
                    state.last_burst_activity = Instant::now();
                }
            }
        }
    }
}

fn main() {
    let dir = qdir();
    let args: Vec<String> = std::env::args().collect();
    match args.get(1).map(|s| s.as_str()) {
        Some("status") => status(&dir),
        Some("clear") => clear_cmd(&dir),
        _ => run_daemon(dir),
    }
}
