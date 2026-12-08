pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property string name: "amethyst"
    property color bg: "#120f1c"
    property real bgAlpha: 0.88
    property color surface: "#1d182d"
    property color surfaceHover: "#28213d"
    property color border: "#3b3058"
    property color accent: "#b48eff"
    property color accent2: "#f472b6"
    property color text: "#f3efff"
    property color textMuted: "#9c91b8"
    property color danger: "#f87171"
    property color success: "#4ade80"
    property string wallpaper: ""
    property bool syncRgb: true

    property string fontFamily: "JetBrainsMono Nerd Font"
    property color bgTranslucent: Qt.rgba(bg.r, bg.g, bg.b, bgAlpha)
    property color surfaceTranslucent: Qt.rgba(surface.r, surface.g, surface.b, Math.min(1.0, bgAlpha + 0.06))
    property color borderTranslucent: Qt.rgba(border.r, border.g, border.b, 0.7)

    // Snappy GPU-smooth motion tokens (144fps, zero sluggishness)
    readonly property var curveStandard: [0.2, 0, 0, 1, 1, 1]
    readonly property var curveEmphasized: [0.05, 0, 2 / 15, 0.06, 1 / 6, 0.4, 5 / 24, 0.82, 0.25, 1, 1, 1]
    readonly property var curveSpatial: [0.22, 1.0, 0.36, 1.0, 1, 1]
    readonly property var curveSpatialFast: [0.22, 1.0, 0.36, 1.0, 1, 1]
    readonly property var curveEffects: [0.25, 0.9, 0.35, 1, 1, 1]

    readonly property int durationEffectsFast: 110
    readonly property int durationEffects: 140
    readonly property int durationEffectsSlow: 180
    readonly property int durationSpatialFast: 150
    readonly property int durationSpatial: 200

    readonly property string themeCtl: Quickshell.env("HOME") + "/.config/quickshell/theme-ctl.sh"

    FileView {
        id: themeFile
        path: Quickshell.env("HOME") + "/.config/quickshell/theme.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.parseTheme(text())
    }

    function parseTheme(raw) {
        if (!raw || raw.trim() === "") return;
        try {
            const d = JSON.parse(raw);
            if (d.name) root.name = d.name;
            if (d.bg) root.bg = d.bg;
            if (d.bgAlpha !== undefined) root.bgAlpha = d.bgAlpha;
            if (d.surface) root.surface = d.surface;
            if (d.surfaceHover) root.surfaceHover = d.surfaceHover;
            if (d.border) root.border = d.border;
            if (d.accent) root.accent = d.accent;
            if (d.accent2) root.accent2 = d.accent2;
            if (d.text) root.text = d.text;
            if (d.textMuted) root.textMuted = d.textMuted;
            if (d.danger) root.danger = d.danger;
            if (d.success) root.success = d.success;
            if (d.wallpaper !== undefined) root.wallpaper = d.wallpaper;
            if (d.syncRgb !== undefined) root.syncRgb = d.syncRgb;
        } catch (e) {
            console.warn("Theme parse error:", e);
        }
    }

    function setPreset(presetName) {
        Quickshell.execDetached([themeCtl, "preset", presetName]);
    }

    function setWallpaper(path) {
        Quickshell.execDetached([themeCtl, "wallpaper", path]);
    }

    function setSyncRgb(enabled) {
        Quickshell.execDetached([themeCtl, "sync-rgb", enabled ? "true" : "false"]);
    }
}
