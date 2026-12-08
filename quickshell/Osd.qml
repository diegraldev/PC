import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

PanelWindow {
    id: osdWin

    property bool showing: false
    property string mode: "bar" // "bar" (volume/brightness) or "text" (bluetooth)
    property string icon: "󰕾"
    property int value: 0
    property bool muted: false
    property string labelText: ""

    readonly property int openHeight: 44
    readonly property int openWidth: mode === "text" ? Math.max(240, textRow.implicitWidth + 36) : 236

    property real animHeight: showing ? openHeight : 0
    Behavior on animHeight {
        NumberAnimation {
            duration: osdWin.showing ? Theme.durationSpatial : Theme.durationSpatialFast
            easing.type: osdWin.showing ? Easing.Bezier : Easing.InCubic
            easing.bezierCurve: Theme.curveSpatial
        }
    }

    visible: osdWin.showing || osdWin.animHeight > 1.5
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-osd"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
        bottom: true
    }

    margins {
        bottom: 36
    }

    implicitWidth: openWidth
    implicitHeight: Math.max(1, Math.round(animHeight))
    color: "transparent"

    Timer {
        id: hideTimer
        interval: 1800
        onTriggered: osdWin.showing = false
    }

    function showVolume() {
        volProc.running = true;
    }

    function showBrightness() {
        brightProc.running = true;
    }

    function showBluetooth(name, connected) {
        osdWin.mode = "text";
        osdWin.icon = connected ? "󰂱" : "󰂲";
        osdWin.muted = !connected;
        osdWin.labelText = (connected ? "Connected: " : "Disconnected: ") + name;
        osdWin.showing = true;
        hideTimer.restart();
    }

    // Live D-Bus monitor for Bluetooth device connect/disconnect events
    Process {
        id: btMonitor
        command: ["bash", "-c",
            "dbus-monitor --system \"type='signal',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged',arg0='org.bluez.Device1'\" 2>/dev/null | " +
            "awk '/path=\\/org\\/bluez\\//{match($0,/path=([^; ]+)/,a); dev=a[1]} /string \"Connected\"/{want=1; next} want && /boolean /{val=$2; want=0; if(dev!=\"\"){print dev \"|\" val; fflush()}}'"
        ]
        running: true
        stdout: SplitParser {
            onRead: line => {
                const p = line.trim().split("|");
                if (p.length >= 2) {
                    const path = p[0];
                    const conn = (p[1] === "true");
                    const mac = path.replace(/^.*dev_/, "").replace(/_/g, ":");
                    btNameProc.btConn = conn;
                    btNameProc.command = ["bash", "-c", "bluetoothctl info '" + mac + "' 2>/dev/null | awk -F': ' '/Name:/{print $2; exit}'"];
                    btNameProc.running = true;
                }
            }
        }
    }

    Process {
        id: btNameProc
        property bool btConn: true
        stdout: SplitParser {
            onRead: line => {
                const n = line.trim();
                if (n !== "") osdWin.showBluetooth(n, btNameProc.btConn);
            }
        }
    }

    Process {
        id: volProc
        command: ["bash", "-c", "wpctl get-volume @DEFAULT_AUDIO_SINK@"]
        stdout: SplitParser {
            onRead: line => {
                const m = line.match(/Volume:\s*([0-9.]+)/);
                if (m) {
                    const pct = Math.round(parseFloat(m[1]) * 100);
                    const isMuted = line.indexOf("MUTED") !== -1;
                    osdWin.mode = "bar";
                    osdWin.value = pct;
                    osdWin.muted = isMuted;
                    osdWin.icon = isMuted ? "󰖁" : (pct > 50 ? "󰕾" : "󰖀");
                    osdWin.showing = true;
                    hideTimer.restart();
                }
            }
        }
    }

    Process {
        id: brightProc
        command: ["bash", "-c", "brightnessctl -m | awk -F, '{gsub(/%/,\"\",$4); print $4}'"]
        stdout: SplitParser {
            onRead: line => {
                const pct = parseInt(line.trim());
                if (!isNaN(pct)) {
                    osdWin.mode = "bar";
                    osdWin.value = pct;
                    osdWin.muted = false;
                    osdWin.icon = "󰃠";
                    osdWin.showing = true;
                    hideTimer.restart();
                }
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: Math.min(22, height / 2)
        clip: true
        color: Theme.bgTranslucent
        border.width: 1
        border.color: Theme.borderTranslucent

        opacity: osdWin.showing ? 1.0 : 0.0
        Behavior on opacity {
            NumberAnimation {
                duration: Theme.durationEffectsFast
                easing.type: Easing.Bezier
                easing.bezierCurve: Theme.curveEffects
            }
        }

        // Volume / Brightness bar layout
        RowLayout {
            visible: osdWin.mode === "bar"
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            spacing: 10

            Text {
                text: osdWin.icon
                font.family: Theme.fontFamily
                font.pixelSize: 18
                color: osdWin.muted ? Theme.danger : Theme.accent
            }

            Rectangle {
                Layout.fillWidth: true
                height: 6
                radius: 3
                color: Theme.surfaceTranslucent

                Rectangle {
                    width: parent.width * Math.min(1, osdWin.value / 100)
                    height: parent.height
                    radius: 3
                    color: osdWin.muted ? Theme.danger : Theme.accent
                    Behavior on width { NumberAnimation { duration: 100 } }
                }
            }

            Text {
                text: osdWin.muted ? "OFF" : (osdWin.value + "%")
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.bold: true
                color: Theme.text
                Layout.preferredWidth: 34
                horizontalAlignment: Text.AlignRight
            }
        }

        // Bluetooth text layout
        RowLayout {
            id: textRow
            visible: osdWin.mode === "text"
            anchors.centerIn: parent
            spacing: 8

            Text {
                text: osdWin.icon
                font.family: Theme.fontFamily
                font.pixelSize: 17
                color: osdWin.muted ? Theme.textMuted : Theme.accent
            }

            Text {
                text: osdWin.labelText
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.bold: true
                color: Theme.text
            }
        }
    }
}
