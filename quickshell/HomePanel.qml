import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io

DropPanel {
    id: homeWin

    panelWidth: 380
    // Responsive exact height hugging content — ZERO wasted empty bottom space!
    panelHeight: Math.min(640, homeCol.implicitHeight + 28)
    rightOffset: 10

    Behavior on panelHeight { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    property bool audioExpanded: false
    property bool brightExpanded: false
    property bool btExpanded: false
    property bool vpnExpanded: false
    property bool netExpanded: false

    readonly property string userName: Quickshell.env("USER") || "diegral"
    readonly property string userShell: (Quickshell.env("SHELL") || "/bin/bash").split("/").pop()

    property int volPct: 50
    property bool volMuted: false
    property var audioSinks: []
    property var audioSources: []
    property var audioApps: []

    property int brightPct: 70
    property int extBrightPct: 70
    property bool multiMonitor: false

    property bool btPowered: false
    property bool btScanning: false
    property var btDevices: []

    property bool vpnActive: false
    property var vpnPeers: []

    property bool wifiEnabled: true
    property string netSummary: "Connected"
    property var netList: []

    function toggleDrawer(which) {
        audioExpanded = (which === "audio") ? !audioExpanded : false;
        brightExpanded = (which === "bright") ? !brightExpanded : false;
        btExpanded = (which === "bt") ? !btExpanded : false;
        vpnExpanded = (which === "vpn") ? !vpnExpanded : false;
        netExpanded = (which === "net") ? !netExpanded : false;

        if (audioExpanded) audioDetailProc.running = true;
        if (btExpanded) btListProc.running = true;
        if (vpnExpanded) vpnStatusProc.running = true;
        if (netExpanded) netListProc.running = true;
    }

    onOpenChanged: {
        if (open) {
            baseProc.running = true;
            vpnStatusProc.running = true;
            heroCanvas.loadImage(Theme.wallpaper !== "" ? ("file://" + Theme.wallpaper) : "");
            if (audioExpanded) audioDetailProc.running = true;
            if (btExpanded) btListProc.running = true;
            if (netExpanded) netListProc.running = true;
        }
    }

    Process {
        id: baseProc
        command: ["bash", "-c",
            "vraw=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || echo 'Volume: 0.50'); " +
            "vp=$(echo \"$vraw\" | awk '{printf \"%d\", $2*100}'); " +
            "echo \"$vraw\" | grep -q MUTED && vm=1 || vm=0; " +
            "bp=$(brightnessctl -m 2>/dev/null | awk -F, '{gsub(/%/,\"\",$4); print $4}' || echo 70); " +
            "mc=$(niri msg --json outputs 2>/dev/null | jq 'length' 2>/dev/null || echo 1); " +
            "btp=$(bluetoothctl show 2>/dev/null | awk '/Powered:/{print $2; exit}'); [ \"$btp\" = 'yes' ] && bt=1 || bt=0; " +
            "wf=$(nmcli radio wifi 2>/dev/null || echo enabled); [ \"$wf\" = 'enabled' ] && wfe=1 || wfe=0; " +
            "ns=$(nmcli -t -f TYPE,STATE,CONNECTION dev 2>/dev/null | awk -F: '$2==\"connected\" && $1!=\"loopback\" && $1!=\"tun\" {print $3; exit}'); " +
            "printf '%s|%s|%s|%s|%s|%s|%s\\n' \"$vp\" \"$vm\" \"$bp\" \"$mc\" \"$bt\" \"$wfe\" \"${ns:-Offline}\""
        ]
        stdout: SplitParser {
            onRead: line => {
                const p = line.trim().split("|");
                if (p.length >= 7) {
                    homeWin.volPct = parseInt(p[0]) || 0;
                    homeWin.volMuted = (p[1] === "1");
                    homeWin.brightPct = parseInt(p[2]) || 50;
                    homeWin.multiMonitor = (parseInt(p[3]) || 1) > 1;
                    homeWin.btPowered = (p[4] === "1");
                    homeWin.wifiEnabled = (p[5] === "1");
                    homeWin.netSummary = p[6];
                }
            }
        }
    }

    Process {
        id: audioDetailProc
        command: ["bash", "-c",
            "defSink=$(pactl get-default-sink 2>/dev/null || true); " +
            "defSrc=$(pactl get-default-source 2>/dev/null || true); " +
            "pactl -f json list sinks 2>/dev/null | jq -r --arg d \"$defSink\" '.[] | \"SINK|\\(.name)|\\(.description)|\\(.name == $d)\"' 2>/dev/null; " +
            "pactl -f json list sources 2>/dev/null | jq -r --arg d \"$defSrc\" '.[] | select(.monitor_of == null) | \"SRC|\\(.name)|\\(.description)|\\(.name == $d)\"' 2>/dev/null; " +
            "pactl -f json list sink-inputs 2>/dev/null | jq -r '.[] | \"APP|\\(.index)|\\(.properties.\"application.name\" // .properties.\"media.name\" // \"App\")|\\((.volume | to_entries[0].value.value_percent // \"100%\") | sub(\"%\";\"\"))\"' 2>/dev/null"
        ]
        property var _sinks: []
        property var _srcs: []
        property var _apps: []
        onRunningChanged: if (running) { _sinks = []; _srcs = []; _apps = []; }
        stdout: SplitParser {
            onRead: line => {
                const p = line.trim().split("|");
                if (p[0] === "SINK" && p.length >= 4) audioDetailProc._sinks.push({ name: p[1], desc: p[2], active: p[3] === "true" });
                else if (p[0] === "SRC" && p.length >= 4) audioDetailProc._srcs.push({ name: p[1], desc: p[2], active: p[3] === "true" });
                else if (p[0] === "APP" && p.length >= 4) audioDetailProc._apps.push({ id: p[1], name: p[2], vol: parseInt(p[3]) || 100 });
            }
        }
        onExited: {
            homeWin.audioSinks = audioDetailProc._sinks.slice();
            homeWin.audioSources = audioDetailProc._srcs.slice();
            homeWin.audioApps = audioDetailProc._apps.slice();
        }
    }

    Process {
        id: btListProc
        command: ["bash", "-c",
            "bluetoothctl devices 2>/dev/null | while read -r _ mac name; do " +
            "  [ -n \"$mac\" ] || continue; " +
            "  conn=$(bluetoothctl info \"$mac\" 2>/dev/null | awk '/Connected:/{print $2; exit}'); " +
            "  printf '%s|%s|%s\\n' \"$mac\" \"$name\" \"${conn:-no}\"; " +
            "done"
        ]
        property var _buf: []
        onRunningChanged: if (running) _buf = []
        stdout: SplitParser {
            onRead: line => {
                const p = line.trim().split("|");
                if (p.length >= 3) btListProc._buf.push({ mac: p[0], name: p[1], connected: p[2] === "yes" });
            }
        }
        onExited: {
            btListProc._buf.sort((a, b) => (b.connected ? 1 : 0) - (a.connected ? 1 : 0));
            homeWin.btDevices = btListProc._buf.slice();
        }
    }

    Timer {
        id: btScanPoll
        interval: 2000
        repeat: true
        running: homeWin.btScanning
        onTriggered: btListProc.running = true
    }

    Timer {
        id: btScanStop
        interval: 10500
        onTriggered: { homeWin.btScanning = false; btListProc.running = true; }
    }

    Process {
        id: vpnStatusProc
        command: ["bash", "-c",
            "j=$(tailscale status --json 2>/dev/null || echo '{}'); " +
            "st=$(echo \"$j\" | jq -r '.BackendState // \"Stopped\"'); " +
            "echo \"STATE|$st\"; " +
            "echo \"$j\" | jq -r '(.Peer // {}) | to_entries[] | \"PEER|\\(.value.HostName)|\\(.value.TailscaleIPs[0] // \"\")|\\(.value.Online)\"' 2>/dev/null"
        ]
        property var _peers: []
        onRunningChanged: if (running) _peers = []
        stdout: SplitParser {
            onRead: line => {
                const p = line.trim().split("|");
                if (p[0] === "STATE") homeWin.vpnActive = (p[1] === "Running");
                else if (p[0] === "PEER" && p.length >= 4) vpnStatusProc._peers.push({ name: p[1], ip: p[2], online: p[3] === "true" });
            }
        }
        onExited: {
            vpnStatusProc._peers.sort((a, b) => (b.online ? 1 : 0) - (a.online ? 1 : 0));
            homeWin.vpnPeers = vpnStatusProc._peers.slice();
        }
    }

    Process {
        id: netListProc
        command: ["bash", "-c",
            "nmcli -t -f TYPE,STATE,CONNECTION dev 2>/dev/null | awk -F: '$1==\"ethernet\" {printf \"ETH|%s|%s\\n\", ($3!=\"\"?$3:\"Ethernet\"), ($2==\"connected\"?\"yes\":\"no\")}' ; " +
            "nmcli -t -f ACTIVE,SSID,SIGNAL dev wifi list 2>/dev/null | awk -F: '$2!=\"\" && !seen[$2]++ {printf \"WIFI|%s|%s|%s\\n\", $2, $1, $3}' | head -n 10"
        ]
        property var _buf: []
        onRunningChanged: if (running) _buf = []
        stdout: SplitParser {
            onRead: line => {
                const p = line.trim().split("|");
                if (p[0] === "ETH" && p.length >= 3) netListProc._buf.push({ kind: "eth", name: p[1], active: p[2] === "yes", sig: "" });
                else if (p[0] === "WIFI" && p.length >= 4) netListProc._buf.push({ kind: "wifi", name: p[1], active: p[2] === "yes", sig: p[3] + "%" });
            }
        }
        onExited: homeWin.netList = netListProc._buf.slice()
    }

    Timer { id: refreshTimer; interval: 1800; onTriggered: { baseProc.running = true; if (btExpanded) btListProc.running = true; if (vpnExpanded) vpnStatusProc.running = true; if (netExpanded) netListProc.running = true; } }

    ColumnLayout {
        id: homeCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: 10

        // === 1. TRULY ROUNDED USER HERO CARD WITH WALLPAPER GRADIENT ===
        Item {
            Layout.fillWidth: true
            implicitHeight: 80

            Canvas {
                id: heroCanvas
                anchors.fill: parent
                antialiasing: true
                property string wallSrc: Theme.wallpaper !== "" ? ("file://" + Theme.wallpaper) : ""
                onWallSrcChanged: if (wallSrc !== "") loadImage(wallSrc)
                onImageLoaded: requestPaint()
                onPaint: {
                    var ctx = getContext("2d");
                    var w = width, h = height, r = 16;
                    ctx.reset();
                    if (w <= 0 || h <= 0) return;

                    ctx.save();
                    ctx.beginPath();
                    ctx.moveTo(r, 0);
                    ctx.lineTo(w - r, 0);
                    ctx.quadraticCurveTo(w, 0, w, r);
                    ctx.lineTo(w, h - r);
                    ctx.quadraticCurveTo(w, h, w - r, h);
                    ctx.lineTo(r, h);
                    ctx.quadraticCurveTo(0, h, 0, h - r);
                    ctx.lineTo(0, r);
                    ctx.quadraticCurveTo(0, 0, r, 0);
                    ctx.closePath();
                    ctx.clip();

                    ctx.fillStyle = Theme.surfaceTranslucent;
                    ctx.fillRect(0, 0, w, h);

                    if (wallSrc !== "" && isImageLoaded(wallSrc)) {
                        ctx.globalAlpha = 0.50;
                        ctx.drawImage(wallSrc, 0, 0, w, h);
                        ctx.globalAlpha = 1.0;
                    }

                    var grad = ctx.createLinearGradient(0, 0, w, 0);
                    grad.addColorStop(0.0, Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 0.88));
                    grad.addColorStop(0.6, Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 0.52));
                    grad.addColorStop(1.0, Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 0.78));
                    ctx.fillStyle = grad;
                    ctx.fillRect(0, 0, w, h);
                    ctx.restore();
                }
                Connections {
                    target: Theme
                    function onBgChanged() { heroCanvas.requestPaint(); }
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 12
                spacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text { text: homeWin.userName; font.family: Theme.fontFamily; font.pixelSize: 15; font.bold: true; color: Theme.text }
                    Text { text: "󰆍 " + homeWin.userShell + " · cachyos"; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.accent }
                }

                RowLayout {
                    spacing: 6
                    Repeater {
                        model: [
                            { icon: "󰜉", cmd: ["systemctl", "reboot"], danger: false },
                            { icon: "󰤄", cmd: ["systemctl", "suspend"], danger: false },
                            { icon: "󰐥", cmd: ["systemctl", "poweroff"], danger: true }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            implicitWidth: 32; implicitHeight: 32; radius: 10
                            color: pBtnM.containsMouse ? (modelData.danger ? Theme.danger : Theme.accent) : Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 0.65)
                            Behavior on color { ColorAnimation { duration: 140 } }

                            Text {
                                anchors.centerIn: parent; text: modelData.icon
                                font.family: Theme.fontFamily; font.pixelSize: 15
                                color: pBtnM.containsMouse ? Theme.bg : (modelData.danger ? Theme.danger : Theme.text)
                            }
                            MouseArea {
                                id: pBtnM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: Quickshell.execDetached(modelData.cmd)
                            }
                        }
                    }
                }
            }
        }

        // === 2. VOLUME SLIDER + EXPANDABLE AUDIO MIXER ===
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: audioCol.implicitHeight + 16
            radius: 13
            color: Theme.surfaceTranslucent
            clip: true
            Behavior on implicitHeight { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

            ColumnLayout {
                id: audioCol
                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                anchors.margins: 8; spacing: 8

                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    Text {
                        text: homeWin.volMuted ? "󰖁" : "󰕾"
                        font.family: Theme.fontFamily; font.pixelSize: 16
                        color: homeWin.volMuted ? Theme.danger : Theme.accent
                        MouseArea {
                            anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                            onClicked: { homeWin.volMuted = !homeWin.volMuted; Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]); }
                        }
                    }
                    Slider {
                        Layout.fillWidth: true; from: 0; to: 100; stepSize: 2
                        value: homeWin.volPct
                        onMoved: { homeWin.volPct = Math.round(value); Quickshell.execDetached(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", String(homeWin.volPct) + "%"]); }
                    }
                    Text { text: homeWin.volMuted ? "OFF" : (homeWin.volPct + "%"); font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.text; Layout.preferredWidth: 30; horizontalAlignment: Text.AlignRight }
                    Rectangle {
                        implicitWidth: 24; implicitHeight: 24; radius: 7
                        color: aChevM.containsMouse ? Theme.surfaceHover : "transparent"
                        Text { anchors.centerIn: parent; text: homeWin.audioExpanded ? "󰅃" : "󰅀"; font.family: Theme.fontFamily; font.pixelSize: 14; color: homeWin.audioExpanded ? Theme.accent : Theme.textMuted }
                        MouseArea { id: aChevM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: homeWin.toggleDrawer("audio") }
                    }
                }

                Flickable {
                    visible: homeWin.audioExpanded
                    Layout.fillWidth: true
                    implicitHeight: Math.min(180, mixerInner.implicitHeight)
                    contentHeight: mixerInner.implicitHeight
                    clip: true

                    ColumnLayout {
                        id: mixerInner
                        width: parent.width; spacing: 6

                        Text { text: "Output"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.textMuted }
                        Repeater {
                            model: homeWin.audioSinks
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true; implicitHeight: 26; radius: 7
                                color: modelData.active ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22) : Theme.bgTranslucent
                                Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.right: parent.right; anchors.margins: 8; elide: Text.ElideRight; text: (modelData.active ? "● " : "○ ") + modelData.desc; font.family: Theme.fontFamily; font.pixelSize: 10; color: modelData.active ? Theme.accent : Theme.text }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { Quickshell.execDetached(["pactl", "set-default-sink", modelData.name]); audioDetailProc.running = true; } }
                            }
                        }

                        Text { text: "Input"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.textMuted }
                        Repeater {
                            model: homeWin.audioSources
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true; implicitHeight: 26; radius: 7
                                color: modelData.active ? Qt.rgba(Theme.accent2.r, Theme.accent2.g, Theme.accent2.b, 0.22) : Theme.bgTranslucent
                                Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.right: parent.right; anchors.margins: 8; elide: Text.ElideRight; text: (modelData.active ? "● " : "○ ") + modelData.desc; font.family: Theme.fontFamily; font.pixelSize: 10; color: modelData.active ? Theme.accent2 : Theme.text }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { Quickshell.execDetached(["pactl", "set-default-source", modelData.name]); audioDetailProc.running = true; } }
                            }
                        }

                        Text { visible: homeWin.audioApps.length > 0; text: "Apps"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.textMuted }
                        Repeater {
                            model: homeWin.audioApps
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true; spacing: 6
                                Text { text: modelData.name; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.text; Layout.preferredWidth: 90; elide: Text.ElideRight }
                                Slider {
                                    Layout.fillWidth: true; from: 0; to: 150; stepSize: 5; value: modelData.vol
                                    onMoved: Quickshell.execDetached(["pactl", "set-sink-input-volume", modelData.id, String(Math.round(value)) + "%"])
                                }
                            }
                        }
                    }
                }
            }
        }

        // === 3. BRIGHTNESS SLIDER (+ CONDITIONAL MULTI-MONITOR CHEVRON) ===
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: brightCol.implicitHeight + 16
            radius: 13
            color: Theme.surfaceTranslucent
            clip: true
            Behavior on implicitHeight { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

            ColumnLayout {
                id: brightCol
                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                anchors.margins: 8; spacing: 6

                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    Text { text: "󰃠"; font.family: Theme.fontFamily; font.pixelSize: 16; color: Theme.accent2 }
                    Slider {
                        Layout.fillWidth: true; from: 5; to: 100; stepSize: 2
                        value: homeWin.brightPct
                        onMoved: { homeWin.brightPct = Math.round(value); Quickshell.execDetached(["brightnessctl", "set", String(homeWin.brightPct) + "%"]); }
                    }
                    Text { text: homeWin.brightPct + "%"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.text; Layout.preferredWidth: 30; horizontalAlignment: Text.AlignRight }
                    Rectangle {
                        visible: homeWin.multiMonitor
                        implicitWidth: 24; implicitHeight: 24; radius: 7
                        color: bChevM.containsMouse ? Theme.surfaceHover : "transparent"
                        Text { anchors.centerIn: parent; text: homeWin.brightExpanded ? "󰅃" : "󰅀"; font.family: Theme.fontFamily; font.pixelSize: 14; color: homeWin.brightExpanded ? Theme.accent2 : Theme.textMuted }
                        MouseArea { id: bChevM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: homeWin.toggleDrawer("bright") }
                    }
                }

                RowLayout {
                    visible: homeWin.multiMonitor && homeWin.brightExpanded
                    Layout.fillWidth: true; spacing: 8
                    Text { text: "󰍹"; font.family: Theme.fontFamily; font.pixelSize: 14; color: Theme.textMuted }
                    Slider {
                        Layout.fillWidth: true; from: 0; to: 100; stepSize: 5; value: homeWin.extBrightPct
                        onMoved: { homeWin.extBrightPct = Math.round(value); Quickshell.execDetached(["ddcutil", "setvcp", "10", String(homeWin.extBrightPct)]); }
                    }
                    Text { text: homeWin.extBrightPct + "%"; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted; Layout.preferredWidth: 30; horizontalAlignment: Text.AlignRight }
                }
            }
        }

        // === 4. TALL 2-PER-ROW QUICK TOGGLE TILES ===
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: 8
            rowSpacing: 8

            // Bluetooth Tile
            Rectangle {
                Layout.fillWidth: true; implicitHeight: 54; radius: 13
                color: homeWin.btPowered ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22) : Theme.surfaceTranslucent
                border.width: homeWin.btExpanded ? 1 : 0; border.color: Theme.accent
                Behavior on color { ColorAnimation { duration: 150 } }

                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8; spacing: 6
                    Item {
                        Layout.fillWidth: true; Layout.fillHeight: true
                        RowLayout {
                            anchors.fill: parent; spacing: 10
                            Text { text: "󰂯"; font.family: Theme.fontFamily; font.pixelSize: 18; color: homeWin.btPowered ? Theme.accent : Theme.textMuted }
                            ColumnLayout {
                                spacing: 1
                                Text { text: "Bluetooth"; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.text }
                                Text { text: homeWin.btPowered ? "On" : "Off"; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: { homeWin.btPowered = !homeWin.btPowered; Quickshell.execDetached(["bluetoothctl", "power", homeWin.btPowered ? "on" : "off"]); refreshTimer.restart(); }
                        }
                    }
                    Rectangle {
                        implicitWidth: 26; implicitHeight: 34; radius: 8; color: btCM.containsMouse ? Theme.surfaceHover : "transparent"
                        Text { anchors.centerIn: parent; text: homeWin.btExpanded ? "󰅃" : "󰅀"; font.family: Theme.fontFamily; font.pixelSize: 14; color: Theme.textMuted }
                        MouseArea { id: btCM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: homeWin.toggleDrawer("bt") }
                    }
                }
            }

            // VPN (Tailscale) Tile — Disk icon
            Rectangle {
                Layout.fillWidth: true; implicitHeight: 54; radius: 13
                color: homeWin.vpnActive ? Qt.rgba(Theme.success.r, Theme.success.g, Theme.success.b, 0.22) : Theme.surfaceTranslucent
                border.width: homeWin.vpnExpanded ? 1 : 0; border.color: Theme.success
                Behavior on color { ColorAnimation { duration: 150 } }

                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8; spacing: 6
                    Item {
                        Layout.fillWidth: true; Layout.fillHeight: true
                        RowLayout {
                            anchors.fill: parent; spacing: 10
                            Text { text: "󰋊"; font.family: Theme.fontFamily; font.pixelSize: 18; color: homeWin.vpnActive ? Theme.success : Theme.textMuted }
                            ColumnLayout {
                                spacing: 1
                                Text { text: "VPN"; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.text }
                                Text { text: homeWin.vpnActive ? "Tailscale" : "Off"; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: { homeWin.vpnActive = !homeWin.vpnActive; Quickshell.execDetached(["tailscale", homeWin.vpnActive ? "up" : "down"]); refreshTimer.restart(); }
                        }
                    }
                    Rectangle {
                        implicitWidth: 26; implicitHeight: 34; radius: 8; color: vpnCM.containsMouse ? Theme.surfaceHover : "transparent"
                        Text { anchors.centerIn: parent; text: homeWin.vpnExpanded ? "󰅃" : "󰅀"; font.family: Theme.fontFamily; font.pixelSize: 14; color: Theme.textMuted }
                        MouseArea { id: vpnCM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: homeWin.toggleDrawer("vpn") }
                    }
                }
            }

            // Network Tile (Row 2)
            Rectangle {
                Layout.columnSpan: 2
                Layout.fillWidth: true; implicitHeight: 54; radius: 13
                color: homeWin.wifiEnabled ? Qt.rgba(Theme.accent2.r, Theme.accent2.g, Theme.accent2.b, 0.20) : Theme.surfaceTranslucent
                border.width: homeWin.netExpanded ? 1 : 0; border.color: Theme.accent2
                Behavior on color { ColorAnimation { duration: 150 } }

                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8; spacing: 6
                    Item {
                        Layout.fillWidth: true; Layout.fillHeight: true
                        RowLayout {
                            anchors.fill: parent; spacing: 10
                            Text { text: "󰖩"; font.family: Theme.fontFamily; font.pixelSize: 18; color: homeWin.wifiEnabled ? Theme.accent2 : Theme.textMuted }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text { text: "Network"; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.text }
                                Text { text: homeWin.netSummary; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted; elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: { homeWin.wifiEnabled = !homeWin.wifiEnabled; Quickshell.execDetached(["nmcli", "radio", "wifi", homeWin.wifiEnabled ? "on" : "off"]); refreshTimer.restart(); }
                        }
                    }
                    Rectangle {
                        implicitWidth: 26; implicitHeight: 34; radius: 8; color: netCM.containsMouse ? Theme.surfaceHover : "transparent"
                        Text { anchors.centerIn: parent; text: homeWin.netExpanded ? "󰅃" : "󰅀"; font.family: Theme.fontFamily; font.pixelSize: 14; color: Theme.textMuted }
                        MouseArea { id: netCM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: homeWin.toggleDrawer("net") }
                    }
                }
            }
        }

        // === EXPANDED DRAWER: BLUETOOTH ===
        Rectangle {
            visible: homeWin.btExpanded
            Layout.fillWidth: true; implicitHeight: 140; radius: 13; color: Theme.surfaceTranslucent
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 10; spacing: 6
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "Bluetooth Devices"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.textMuted }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        implicitWidth: 64; implicitHeight: 22; radius: 7; color: Theme.bgTranslucent
                        Text { anchors.centerIn: parent; text: homeWin.btScanning ? "Scanning" : "Scan"; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.accent }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                homeWin.btScanning = true;
                                Quickshell.execDetached(["bash", "-c", "bluetoothctl power on; bluetoothctl pairable on; bluetoothctl --agent NoInputNoOutput --timeout 10 scan on >/dev/null 2>&1"]);
                                btListProc.running = true;
                                btScanStop.restart();
                            }
                        }
                    }
                }
                Text {
                    visible: homeWin.btDevices.length === 0
                    Layout.fillWidth: true; Layout.fillHeight: true; verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignHCenter
                    text: homeWin.btScanning ? "Searching for nearby devices..." : "Put device in pairing mode & click Scan"
                    font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted
                }
                ListView {
                    visible: homeWin.btDevices.length > 0
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 4
                    model: homeWin.btDevices
                    delegate: Rectangle {
                        required property var modelData
                        width: ListView.view.width; implicitHeight: 28; radius: 7
                        color: btDM.containsMouse ? Theme.surfaceHover : Theme.bgTranslucent
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 6
                            Rectangle { width: 6; height: 6; radius: 3; color: modelData.connected ? Theme.success : Theme.textMuted }
                            Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.name; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.text }
                            Text { text: modelData.connected ? "Connected" : "Connect"; font.family: Theme.fontFamily; font.pixelSize: 9; color: modelData.connected ? Theme.accent : Theme.textMuted }
                        }
                        MouseArea {
                            id: btDM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (modelData.connected) {
                                    Quickshell.execDetached(["bluetoothctl", "disconnect", modelData.mac]);
                                } else {
                                    Quickshell.execDetached(["bash", "-c", "bluetoothctl pairable on; bluetoothctl --agent NoInputNoOutput trust \"$1\" >/dev/null 2>&1; bluetoothctl --agent NoInputNoOutput pair \"$1\" >/dev/null 2>&1; bluetoothctl connect \"$1\" >/dev/null 2>&1", "_", modelData.mac]);
                                }
                                refreshTimer.restart();
                            }
                        }
                    }
                }
            }
        }

        // === EXPANDED DRAWER: TAILSCALE VPN ===
        Rectangle {
            visible: homeWin.vpnExpanded
            Layout.fillWidth: true; implicitHeight: 120; radius: 13; color: Theme.surfaceTranslucent
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 10; spacing: 6
                Text { text: "Tailscale Devices (" + (homeWin.vpnActive ? "Connected" : "Disconnected") + ")"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.textMuted }
                Text {
                    visible: homeWin.vpnPeers.length === 0
                    Layout.fillWidth: true; Layout.fillHeight: true; verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignHCenter
                    text: homeWin.vpnActive ? "No peer devices found" : "Run 'sudo tailscale up' once to sign in"
                    font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted
                }
                ListView {
                    visible: homeWin.vpnPeers.length > 0
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 4
                    model: homeWin.vpnPeers
                    delegate: Rectangle {
                        required property var modelData
                        width: ListView.view.width; implicitHeight: 26; radius: 7; color: Theme.bgTranslucent
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 6
                            Rectangle { width: 6; height: 6; radius: 3; color: modelData.online ? Theme.success : Theme.textMuted }
                            Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.name; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.text }
                            Text { text: modelData.ip; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted }
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Quickshell.execDetached(["wl-copy", modelData.ip]) }
                    }
                }
            }
        }

        // === EXPANDED DRAWER: NETWORK ===
        Rectangle {
            visible: homeWin.netExpanded
            Layout.fillWidth: true; implicitHeight: 140; radius: 13; color: Theme.surfaceTranslucent
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 10; spacing: 6
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "Networks (" + homeWin.netSummary + ")"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.textMuted; Layout.fillWidth: true; elide: Text.ElideRight }
                    Rectangle {
                        implicitWidth: 52; implicitHeight: 20; radius: 6; color: Theme.bgTranslucent
                        Text { anchors.centerIn: parent; text: "Rescan"; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.accent2 }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { Quickshell.execDetached(["nmcli", "dev", "wifi", "rescan"]); refreshTimer.restart(); } }
                    }
                }
                ListView {
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 4
                    model: homeWin.netList
                    delegate: Rectangle {
                        required property var modelData
                        width: ListView.view.width; implicitHeight: 28; radius: 7
                        color: netDM.containsMouse ? Theme.surfaceHover : Theme.bgTranslucent
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 6
                            Text { text: modelData.kind === "eth" ? "󰈀" : "󰖩"; font.family: Theme.fontFamily; font.pixelSize: 12; color: modelData.active ? Theme.success : Theme.textMuted }
                            Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.name; font.family: Theme.fontFamily; font.pixelSize: 10; color: modelData.active ? Theme.accent : Theme.text }
                            Text { text: modelData.active ? "Active" : modelData.sig; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted }
                        }
                        MouseArea {
                            id: netDM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (modelData.kind === "wifi" && !modelData.active) {
                                    Quickshell.execDetached(["nmcli", "dev", "wifi", "connect", modelData.name]);
                                    refreshTimer.restart();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
