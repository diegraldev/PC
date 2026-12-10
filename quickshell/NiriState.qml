pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var workspaces: []
    property string activeAppId: ""
    property bool hexActive: false

    Process {
        id: niriStream
        command: ["niri", "msg", "--json", "event-stream"]
        running: true
        stdout: SplitParser {
            onRead: line => root.handleEvent(line)
        }
        onExited: restartTimer.start()
    }

    Timer {
        id: restartTimer
        interval: 2000
        onTriggered: niriStream.running = true
    }

    // Watch Hex PTT journal for live dictation indicator + Hex-reactive RGB blackout & restore!
    // (hex-ptt Rust logs to journald only; the old ptt.log tail feed died with the Python version.)
    Process {
        id: hexWatcher
        command: ["journalctl", "--user", "-u", "hex-ptt.service", "-f", "-n", "0", "-o", "cat", "--no-pager"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                if (line.indexOf("hex dictation start") !== -1) {
                    if (!root.hexActive) {
                        root.hexActive = true;
                        // Turn keyboard & mouse RGB OFF while holding push-to-talk
                        Quickshell.execDetached(["bash", "-c",
                            "busctl --system call org.freedesktop.UPower /org/freedesktop/UPower/KbdBacklight org.freedesktop.UPower.KbdBacklight SetBrightness i 0 >/dev/null 2>&1; " +
                            "printf '0' > /sys/class/leds/razer::logo_backlight/brightness 2>/dev/null || true"
                        ]);
                    }
                } else if (line.indexOf("hex dictation stop") !== -1) {
                    if (root.hexActive) {
                        root.hexActive = false;
                        // Restore saved RGB profile immediately on release
                        Quickshell.execDetached([Quickshell.env("HOME") + "/.local/share/rgb-backlight/rgb-profile.sh", "restore", "all"]);
                    }
                }
            }
        }
    }

    property var _windowsMap: ({})

    function handleEvent(line) {
        if (!line || line.trim() === "") return;
        try {
            const ev = JSON.parse(line);
            if (ev.WorkspacesChanged) {
                const ws = ev.WorkspacesChanged.workspaces.slice();
                ws.sort((a, b) => a.idx - b.idx);
                root.workspaces = ws;
            } else if (ev.WorkspaceActivated) {
                const actId = ev.WorkspaceActivated.id;
                const ws = root.workspaces.map(w => Object.assign({}, w, {
                    is_active: w.id === actId ? true : (ev.WorkspaceActivated.focused ? false : w.is_active),
                    is_focused: ev.WorkspaceActivated.focused ? (w.id === actId) : w.is_focused
                }));
                root.workspaces = ws;
            } else if (ev.WindowsChanged) {
                const map = {};
                let focusedApp = "";
                for (const win of ev.WindowsChanged.windows) {
                    map[win.id] = win.app_id || "";
                    if (win.is_focused) focusedApp = win.app_id || "";
                }
                root._windowsMap = map;
                root.activeAppId = focusedApp;
            } else if (ev.WindowOpenedOrChanged) {
                const w = ev.WindowOpenedOrChanged.window;
                root._windowsMap[w.id] = w.app_id || "";
                if (w.is_focused) root.activeAppId = w.app_id || "";
            } else if (ev.WindowClosed) {
                delete root._windowsMap[ev.WindowClosed.id];
            } else if (ev.WindowFocusChanged) {
                const wid = ev.WindowFocusChanged.id;
                root.activeAppId = (wid && root._windowsMap[wid]) ? root._windowsMap[wid] : "";
            }
        } catch (e) {}
    }

    function focusWorkspace(idx) {
        Quickshell.execDetached(["niri", "msg", "action", "focus-workspace", String(idx)]);
    }
}
