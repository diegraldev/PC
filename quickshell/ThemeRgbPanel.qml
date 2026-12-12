import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io

DropPanel {
    id: trWin

    panelWidth: 360
    panelHeight: 455
    rightOffset: 10

    onSwipeNext: page = Math.min(1, page + 1)
    onSwipePrev: page = Math.max(0, page - 1)

    property int page: 0 // 0: Themes & Wallpapers, 1: RGB Controls

    // Exact hardware mode mappings from rgb-backlight.c:
    // Keyboard: 0=Off, 1=Static, 2=Breathing (single color), 6=Smooth Cycle
    // Mouse:    0=Off, 1=Static, 5=Breathing Single, 2=Spectrum Cycle
    property int kbdMode: 1
    property int kbdSpeed: 1
    property int kbdBright: 10
    property int mouseEffect: 1
    property int mouseSpeed: 1
    property int mouseBright: 90
    property color pickedColor: Theme.accent
    property var wallpapers: []

    onOpenChanged: {
        if (open) {
            wallProc.running = true;
            rgbReadProc.running = true;
        }
    }

    function toHex6(c) {
        const r = Math.round(c.r * 255).toString(16).padStart(2, "0");
        const g = Math.round(c.g * 255).toString(16).padStart(2, "0");
        const b = Math.round(c.b * 255).toString(16).padStart(2, "0");
        return r + g + b;
    }

    function applyRgbNow(usePickedColor) {
        // Always pass the SAME color for primary & secondary so Breathing is single-color!
        const hex = usePickedColor ? toHex6(pickedColor) : "";
        Quickshell.execDetached([Theme.themeCtl, "rgb-set", "kbd", String(kbdMode), String(kbdSpeed), String(kbdBright), hex, hex]);
        Quickshell.execDetached([Theme.themeCtl, "rgb-set", "mouse", String(mouseEffect), String(mouseSpeed), String(mouseBright), hex, hex]);
    }

    Process {
        id: rgbReadProc
        command: ["bash", "-c",
            "km=$(cat /sys/class/leds/msi::kbd_backlight/mode 2>/dev/null || echo 1); " +
            "ks=$(cat /sys/class/leds/msi::kbd_backlight/speed 2>/dev/null || echo 1); " +
            "kb=$(cat /sys/class/leds/msi::kbd_backlight/brightness 2>/dev/null || echo 10); " +
            "me=$(cat /sys/class/leds/razer::logo_backlight/effect 2>/dev/null || echo 1); " +
            "ms=$(cat /sys/class/leds/razer::logo_backlight/speed 2>/dev/null || echo 1); " +
            "mb=$(cat /sys/class/leds/razer::logo_backlight/brightness 2>/dev/null || echo 90); " +
            "printf '%s|%s|%s|%s|%s|%s\\n' \"$km\" \"$ks\" \"$kb\" \"$me\" \"$ms\" \"$mb\""
        ]
        stdout: SplitParser {
            onRead: line => {
                const p = line.trim().split("|");
                if (p.length >= 6) {
                    trWin.kbdMode = parseInt(p[0]) || 0;
                    trWin.kbdSpeed = parseInt(p[1]) || 0;
                    trWin.kbdBright = parseInt(p[2]) || 0;
                    trWin.mouseEffect = parseInt(p[3]) || 0;
                    trWin.mouseSpeed = parseInt(p[4]) || 0;
                    trWin.mouseBright = parseInt(p[5]) || 0;
                }
            }
        }
    }

    Process {
        id: wallProc
        command: ["bash", "-c", "find -L \"$HOME/Wallpapers\" \"$HOME/Downloads\" -maxdepth 2 -not -path '*/LocalSend/*' -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \\) -printf '%T@ %p\\n' 2>/dev/null | sort -rn | awk '!seen[$2]++ {print $2}' | head -n 25"]
        property var _buf: []
        onRunningChanged: if (running) _buf = []
        stdout: SplitParser {
            onRead: line => { if (line.trim() !== "") wallProc._buf.push(line.trim()); }
        }
        onExited: trWin.wallpapers = wallProc._buf.slice()
    }

    Item {
        anchors.fill: parent

        ColumnLayout {
            anchors.fill: parent
            spacing: 10

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                Row {
                    id: trPages
                    height: parent.height
                    x: -trWin.page * parent.width
                    Behavior on x { NumberAnimation { duration: Theme.durationSpatial; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveSpatial } }

                    // === PAGE 0: THEMES & WALLPAPERS ===
                    ColumnLayout {
                        width: trPages.parent.width
                        height: trPages.parent.height
                        spacing: 10

                        Text { text: "󰏘 Dark Themes"; font.family: Theme.fontFamily; font.pixelSize: 12; font.bold: true; color: Theme.text }

                        GridLayout {
                            Layout.fillWidth: true; columns: 3; columnSpacing: 6; rowSpacing: 6
                            Repeater {
                                model: [
                                    { id: "amethyst", name: "Amethyst", col: "#b48eff" },
                                    { id: "midnight", name: "Midnight", col: "#60a5fa" },
                                    { id: "obsidian", name: "Glass", col: "#a5b4fc" },
                                    { id: "tokyo", name: "Tokyo", col: "#7aa2f7" },
                                    { id: "catppuccin", name: "Mocha", col: "#cba6f7" }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true; implicitHeight: 32; radius: 9
                                    color: Theme.name === modelData.id ? Theme.surfaceHover : Theme.surfaceTranslucent
                                    border.width: Theme.name === modelData.id ? 1.5 : 1
                                    border.color: Theme.name === modelData.id ? modelData.col : Theme.borderTranslucent

                                    RowLayout {
                                        anchors.centerIn: parent; spacing: 6
                                        Rectangle { width: 9; height: 9; radius: 5; color: modelData.col }
                                        Text { text: modelData.name; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.text }
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: Theme.setPreset(modelData.id)
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "󰸉 Wallpapers"; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.textMuted }
                            Item { Layout.fillWidth: true }
                            Text { text: trWin.wallpapers.length + " files"; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted }
                        }

                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 5
                            model: trWin.wallpapers
                            delegate: Rectangle {
                                required property string modelData
                                width: ListView.view.width
                                implicitHeight: 34
                                radius: 9
                                color: wM.containsMouse ? Theme.surfaceHover : Theme.surfaceTranslucent
                                border.width: Theme.wallpaper === modelData ? 1 : 0
                                border.color: Theme.accent

                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                                    Text { text: "󰋩"; font.family: Theme.fontFamily; font.pixelSize: 13; color: Theme.accent }
                                    Text {
                                        Layout.fillWidth: true; elide: Text.ElideMiddle
                                        text: modelData.split("/").pop()
                                        font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.text
                                    }
                                }
                                MouseArea {
                                    id: wM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: Theme.setWallpaper(modelData)
                                }
                            }
                        }
                    }

                    // === PAGE 1: RGB COLOR PICKER & SLIDERS ===
                    ColumnLayout {
                        width: trPages.parent.width
                        height: trPages.parent.height
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "󰌌 RGB Lighting"; font.family: Theme.fontFamily; font.pixelSize: 12; font.bold: true; color: Theme.text }
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                implicitWidth: 96; implicitHeight: 24; radius: 12
                                color: Theme.syncRgb ? Theme.accent : Theme.surfaceTranslucent
                                Text {
                                    anchors.centerIn: parent
                                    text: Theme.syncRgb ? "Sync: ON" : "Sync: OFF"
                                    font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true
                                    color: Theme.syncRgb ? Theme.bg : Theme.textMuted
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: Theme.setSyncRgb(!Theme.syncRgb)
                                }
                            }
                        }

                        // Color Picker (Hue Bar + Swatches)
                        Rectangle {
                            Layout.fillWidth: true; implicitHeight: 96; radius: 12
                            color: Theme.surfaceTranslucent; border.width: 1; border.color: Theme.borderTranslucent

                            ColumnLayout {
                                anchors.fill: parent; anchors.margins: 10; spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "Color"; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted }
                                    Item { Layout.fillWidth: true }
                                    Rectangle { width: 14; height: 14; radius: 7; color: trWin.pickedColor; border.width: 1; border.color: Theme.text }
                                    Text { text: "#" + trWin.toHex6(trWin.pickedColor).toUpperCase(); font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.text }
                                }

                                Rectangle {
                                    id: hueBar
                                    Layout.fillWidth: true; height: 18; radius: 9
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0.00; color: "#ff0000" }
                                        GradientStop { position: 0.17; color: "#ffff00" }
                                        GradientStop { position: 0.33; color: "#00ff00" }
                                        GradientStop { position: 0.50; color: "#00ffff" }
                                        GradientStop { position: 0.67; color: "#0000ff" }
                                        GradientStop { position: 0.83; color: "#ff00ff" }
                                        GradientStop { position: 1.00; color: "#ff0000" }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        function pickAt(mx) {
                                            const h = Math.max(0, Math.min(1, mx / hueBar.width));
                                            trWin.pickedColor = Qt.hsva(h, 0.85, 1.0, 1.0);
                                        }
                                        onPressed: m => pickAt(m.x)
                                        onPositionChanged: m => { if (pressed) pickAt(m.x); }
                                        onReleased: trWin.applyRgbNow(true)
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true; spacing: 6
                                    Repeater {
                                        model: ["#b48eff", "#60a5fa", "#38bdf8", "#f472b6", "#4ade80", "#f87171", "#facc15", "#ffffff"]
                                        delegate: Rectangle {
                                            required property string modelData
                                            Layout.fillWidth: true; height: 18; radius: 6; color: modelData
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    trWin.pickedColor = modelData;
                                                    trWin.applyRgbNow(true);
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Exact Hardware Mode Selector (Off / Static / Breath Single / Cycle)
                        RowLayout {
                            Layout.fillWidth: true; spacing: 5
                            Repeater {
                                model: [
                                    { l: "Off", k: 0, m: 0 },
                                    { l: "Static", k: 1, m: 1 },
                                    { l: "Breath", k: 2, m: 5 },
                                    { l: "Cycle", k: 6, m: 2 }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true; implicitHeight: 26; radius: 8
                                    color: trWin.kbdMode === modelData.k ? Theme.accent : Theme.surfaceTranslucent
                                    Text {
                                        anchors.centerIn: parent; text: modelData.l
                                        font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true
                                        color: trWin.kbdMode === modelData.k ? Theme.bg : Theme.text
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            trWin.kbdMode = modelData.k;
                                            trWin.mouseEffect = modelData.m;
                                            trWin.applyRgbNow(true);
                                        }
                                    }
                                }
                            }
                        }

                        // Smooth Sliders for Keyboard Brightness, Mouse Brightness, Speed
                        Rectangle {
                            Layout.fillWidth: true; Layout.fillHeight: true; radius: 12
                            color: Theme.surfaceTranslucent; border.width: 1; border.color: Theme.borderTranslucent

                            ColumnLayout {
                                anchors.fill: parent; anchors.margins: 12; spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "󰌌 Kbd"; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted; Layout.preferredWidth: 58 }
                                    Slider {
                                        Layout.fillWidth: true
                                        from: 0; to: 10; stepSize: 1
                                        value: trWin.kbdBright
                                        onMoved: {
                                            trWin.kbdBright = Math.round(value);
                                            trWin.applyRgbNow(false);
                                        }
                                    }
                                    Text { text: (trWin.kbdBright * 10) + "%"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.accent; Layout.preferredWidth: 34; horizontalAlignment: Text.AlignRight }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "󰍽 Mouse"; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted; Layout.preferredWidth: 58 }
                                    Slider {
                                        Layout.fillWidth: true
                                        from: 0; to: 100; stepSize: 5
                                        value: trWin.mouseBright
                                        onMoved: {
                                            trWin.mouseBright = Math.round(value);
                                            trWin.applyRgbNow(false);
                                        }
                                    }
                                    Text { text: trWin.mouseBright + "%"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.accent2; Layout.preferredWidth: 34; horizontalAlignment: Text.AlignRight }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "󰓅 Speed"; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted; Layout.preferredWidth: 58 }
                                    Slider {
                                        Layout.fillWidth: true
                                        from: 0; to: 2; stepSize: 1
                                        value: trWin.kbdSpeed
                                        onMoved: {
                                            trWin.kbdSpeed = Math.round(value);
                                            trWin.mouseSpeed = Math.round(value);
                                            trWin.applyRgbNow(false);
                                        }
                                    }
                                    Text { text: String(trWin.kbdSpeed); font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.text; Layout.preferredWidth: 34; horizontalAlignment: Text.AlignRight }
                                }
                            }
                        }
                    }
                }
            }

            // Minimalist Workspace-style Dots
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 8

                Repeater {
                    model: 2
                    delegate: Rectangle {
                        required property int index
                        readonly property bool active: trWin.page === index
                        implicitWidth: active ? 22 : 7
                        implicitHeight: 7
                        radius: 4
                        color: active ? Theme.accent : Qt.rgba(Theme.textMuted.r, Theme.textMuted.g, Theme.textMuted.b, 0.45)

                        Behavior on implicitWidth { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        Behavior on color { ColorAnimation { duration: 180 } }

                        MouseArea {
                            anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor
                            onClicked: trWin.page = index
                        }
                    }
                }
            }
        }
    }
}
