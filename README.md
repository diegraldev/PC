# PC — CachyOS + Niri + Custom Quickshell Setup

Personal Linux workstation configuration running **CachyOS (`x86-64-v4`)** on an **MSI Pulse GL66** (Intel Core i7-11800H + NVIDIA GeForce RTX 3070 Mobile) with **UEFI Secure Boot enabled** (via Microsoft-signed `shim` + enrolled personal MOK and automated `pacman` kernel-signing hook).

---

## Stack Overview

| Layer | Software |
|---|---|
| **OS & Kernel** | CachyOS (`x86-64-v4` repos), `linux-cachyos` + `linux-cachyos-lts` backup |
| **GPU Drivers** | `linux-cachyos-nvidia-open` + `nvidia-utils` + `libva-nvidia-driver` (RTX 3070 Mobile) |
| **Compositor** | [Niri](https://github.com/YaLTeR/niri) (scrollable-tiling Wayland compositor with native GPU blur) |
| **Desktop Shell** | Custom modular [Quickshell](https://quickshell.outfoxxed.me/) (`quickshell/`) |
| **Login & Lock** | `greetd` + `greetd-regreet` (on `cage` with `pam_kwallet5`) & `hyprlock` (wallpaper-only) |
| **Wallpapers & Theme** | `awww` (animated transitions) + `matugen` (dynamic dark palettes) + unified theme engine (`theme-ctl.sh`) |
| **RGB Hardware** | Custom `rgb-backlight` DKMS kernel module (MSI MysticLight keyboard + Razer Viper Mini) |
| **Terminal & Prompt** | `ghostty` + `starship` + `fastfetch` (CachyOS ASCII) + `btop` — all dynamically theme-synced |
| **Voice Dictation** | `hex` (`hex-bin`) + `hex-ptt.py` (Shift+Space push-to-talk with reactive RGB blackout) |
| **Browser & Apps** | Ardia Browser (stable), Spotifast, ZapFast, Discord Phoenix, Draw, T3 Code |

---

## Custom Quickshell Architecture (`quickshell/`)

- **`Bar.qml`** — Floating frosted-glass top bar with Niri workspace dots, active app icon, collapsible System Tray (with native right-click menus), 2-line stacked clock, music-only ghost Media Viewer with live `cava` audio visualizer behind the thumbnail/title, compact RAM-chip monitor icon, Theme/RGB button, compact horizontal battery icon, and Home gear button.
- **`DropPanel.qml`** — Seamless curved dropdown wrapper connected flush to the bar with native Niri GPU glass blur, scale-from-origin animations, horizontal two-finger trackpad section swiping, and 550ms mouse-leave auto-close.
- **`HomePanel.qml`** — Toggled with a pure **`Super`** tap (`super-tap.py`): rounded wallpaper hero card with user/shell + power icons, Volume slider with expandable Output/Input/Per-App mixer, Brightness slider with conditional multi-monitor support, and expandable toggles for **Bluetooth**, **Tailscale VPN**, and **Network**.
- **`MonitorPanel.qml`** — Circular CPU & GPU arc gauges with live temperatures, RAM/VRAM bars, NVMe disk bar + temp, smooth dual CPU/GPU history chart, and a 2nd-page **Task Manager** with process kill (`✕`).
- **`ThemeRgbPanel.qml`** — Dark-only curated presets (*Amethyst*, *Midnight*, *Glass*, *Tokyo*, *Mocha*), animated wallpaper picker, RGB sync toggle, interactive hue picker, exact hardware RGB modes (*Off*, *Static*, *Breath*, *Cycle*), and smooth sliders.
- **`MediaPanel.qml`** — Music-only MPRIS dropdown (Spotifast / ZapFast / Spotify — ignores browser videos) with album art, progress bar, and playback controls.
- **`ColorPicker.qml`** — Full-screen darkened overlay with a crisp circular `11×11` pixel-grid magnifying loupe, live `#HEX` preview, clipboard copy, and audio chime.
- **`Launcher.qml`** — Centered app launcher with fuzzy search and inline calculator (`=2+2`).
- **`Clipboard.qml`** — Cursor-anchored `cliphist` history with real image thumbnail previews.
- **`Notifications.qml` & `Osd.qml`** — Connected top-right notification stack and floating bottom-center OSD (Volume, Brightness, and live D-Bus Bluetooth connect/disconnect).
- **`theme-ctl.sh`** — Single source of truth that updates Quickshell, `hyprlock`, `ghostty` (live `SIGUSR2` reload), `btop`, `fastfetch`, `starship`, and keyboard/mouse RGB simultaneously.

---

## Keybindings

| Shortcut | Action |
|---|---|
| `Super` (tap) | Toggle Home / Control Hub (`HomePanel`) |
| `Alt + Space` | App Launcher (+ inline calculator `=...`) |
| `Super + T` | Open Ghostty terminal |
| `Super + V` | Clipboard History at cursor (text + images) |
| `Super + Shift + S` | Instant drag-and-release region screenshot + shutter sound |
| `Print` | Fullscreen screenshot + shutter sound |
| `Super + Shift + A` | Pixel-grid Color Picker + copy `#HEX` + chime |
| `Super + Shift + T` | Screen OCR (`tesseract` eng+spa) + copy text + chime |
| `Super + L` | Lock screen (`hyprlock` with current wallpaper) |
| `Ctrl + Alt + Delete` | Power / Session Menu |
| `Shift + Space` (hold) | Hex voice dictation (turns RGB off while speaking) |

---

## Repository Layout

```text
PC/
├── quickshell/     # Modular QML shell, theme-ctl.sh, cava-bar.conf
├── niri/           # Niri compositor config (blur, keybinds, rules)
├── hypr/           # hyprlock configuration
├── ghostty/        # Ghostty terminal configs
├── btop/           # btop configuration
├── fastfetch/      # Fastfetch CachyOS ASCII config
├── starship.toml   # Theme-synced Starship prompt
├── scripts/        # Screenshot, Color Picker, OCR, Super-tap, Hex PTT, Ardia updater
└── systemd-user/   # User services (quickshell, awww, cliphist, super-tap, hex-ptt, rgb)
```
