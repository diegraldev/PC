pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property string name: "amethyst"
    property color bg: "#2e2a3b"
    property real bgAlpha: 1.0
    property color surface: "#3a3749"
    property color surfaceHover: "#49445a"
    property color border: "#58526b"
    property color accent: "#b48eff"
    property color accent2: "#f472b6"
    property color text: "#f3efff"
    property color textMuted: "#9c91b8"
    property color danger: "#f87171"
    property color success: "#4ade80"
    property string wallpaper: ""
    property bool syncRgb: true

    property string fontFamily: "JetBrainsMono Nerd Font"
    // Panels are SOLID by design (no transparency / frosted-glass effect).
    // The *Translucent names are kept for existing call sites, but every
    // one now resolves to its fully opaque color.
    property color bgTranslucent: bg
    property color surfaceTranslucent: surface
    property color borderTranslucent: border

    // Motion tokens ported from GodGMN/arch-rice-dotfiles (Hyperion shell):
    // two families — "effects" for fades/tints, "spatial" for anything that
    // moves or resizes. Spatial curves overshoot slightly (control points
    // above 1), which reads as momentum rather than a snap.
    readonly property var curveStandard: [0.2, 0, 0, 1, 1, 1]
    readonly property var curveEmphasized: [0.05, 0, 2 / 15, 0.06, 1 / 6, 0.4, 5 / 24, 0.82, 0.25, 1, 1, 1]
    readonly property var curveSpatial: [0.38, 1.21, 0.22, 1, 1, 1]
    readonly property var curveSpatialFast: [0.42, 1.67, 0.21, 0.9, 1, 1]
    readonly property var curveEffects: [0.34, 0.8, 0.34, 1, 1, 1]

    readonly property int durationEffectsFast: 150
    readonly property int durationEffects: 200
    readonly property int durationEffectsSlow: 300
    readonly property int durationSpatialFast: 320
    readonly property int durationSpatial: 420

    // Kept so existing call sites stay honest about which family they mean.
    readonly property int motionMicro: durationEffects
    readonly property int motionSurface: durationSpatial

    readonly property string themeCtl: Quickshell.env("HOME") + "/.config/quickshell/theme-ctl.sh"

    FileView {
        id: themeFile
        path: Quickshell.env("HOME") + "/.config/quickshell/theme.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.parseTheme(text())
    }

    // Lift a color's channels by a factor (clamped) -- raises the near-black
    // panel palette so solid panels read as dark gray instead of black.
    function liftColor(c, f) {
        return Qt.rgba(Math.min(1.0, c.r * f), Math.min(1.0, c.g * f), Math.min(1.0, c.b * f), 1.0);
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
            // Solid panels must not read as near-black: lift the loaded
            // palette (Quickshell-only; theme.json and the other apps
            // theme-ctl writes keep the raw near-black values).
            root.bg = liftColor(root.bg, 4.2);
            root.surface = liftColor(root.surface, 2.9);
            root.surfaceHover = liftColor(root.surfaceHover, 2.5);
            root.border = liftColor(root.border, 1.95);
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
