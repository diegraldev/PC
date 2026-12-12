import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io

DropPanel {
    id: homeWin

    signal openThemes()

    panelWidth: 380
    // Responsive exact height hugging content — ZERO wasted empty bottom space!
    panelHeight: Math.min(840, homeCol.implicitHeight + 28)
    rightOffset: 10

    // Super-opened mode (set by shell.qml hub()): sticky panel — pointer
    // leaving does NOT close it; only Super again or a click outside it.
    property bool stickyMode: false
    closeOnLeave: !stickyMode

    property bool audioExpanded: false
    property bool brightExpanded: false
    property bool btExpanded: false
    property bool vpnExpanded: false
    property bool netExpanded: false
    property bool rgbExpanded: false
    property bool budsExpanded: false
    property bool lsExpanded: false
    property bool lsActive: false
    property var lsPeers: []

    // Hardware RGB state (reads live from sysfs when RGB drawer opens)
    property int kbdMode: 1
    property int kbdSpeed: 0
    property int kbdBright: 9
    property int mouseEffect: 1
    property int mouseSpeed: 0
    property int mouseBright: 100
    property color pickedColor: "#7e26ff"
    property bool rgbSavedFlash: false

    function toHex6(c) {
        const r = Math.round(c.r * 255).toString(16).padStart(2, "0");
        const g = Math.round(c.g * 255).toString(16).padStart(2, "0");
        const b = Math.round(c.b * 255).toString(16).padStart(2, "0");
        return r + g + b;
    }

    function applyRgbNow() {
        const h1 = toHex6(pickedColor);
        Quickshell.execDetached([Theme.themeCtl, "rgb-set", "kbd", String(kbdMode), String(kbdSpeed), String(kbdBright), h1, h1]);
        Quickshell.execDetached([Theme.themeCtl, "rgb-set", "mouse", String(mouseEffect), String(mouseSpeed), String(mouseBright), h1, h1]);
    }

    function saveRgbForWallpaper() {
        const h1 = toHex6(pickedColor);
        Quickshell.execDetached([
            Theme.themeCtl, "save-wallpaper-rgb",
            String(kbdMode), String(kbdSpeed), String(kbdBright), h1,
            String(mouseEffect), String(mouseSpeed), String(mouseBright), h1
        ]);
        rgbSavedFlash = true;
        rgbFlashTimer.restart();
    }

    Timer { id: rgbFlashTimer; interval: 1600; onTriggered: homeWin.rgbSavedFlash = false }

    Process {
        id: rgbReadProc
        command: ["bash", "-c",
            "km=$(cat /sys/class/leds/msi::kbd_backlight/mode 2>/dev/null || echo 1); " +
            "ks=$(cat /sys/class/leds/msi::kbd_backlight/speed 2>/dev/null || echo 0); " +
            "kb=$(cat /sys/class/leds/msi::kbd_backlight/brightness 2>/dev/null || echo 9); " +
            "kc=$(cut -d, -f1 /sys/class/leds/msi::kbd_backlight/colors 2>/dev/null || echo 7e26ff); " +
            "me=$(cat /sys/class/leds/razer::logo_backlight/effect 2>/dev/null || echo 1); " +
            "ms=$(cat /sys/class/leds/razer::logo_backlight/speed 2>/dev/null || echo 0); " +
            "mb=$(cat /sys/class/leds/razer::logo_backlight/brightness 2>/dev/null || echo 100); " +
            "printf '%s|%s|%s|%s|%s|%s|%s\\n' \"$km\" \"$ks\" \"$kb\" \"$kc\" \"$me\" \"$ms\" \"$mb\""
        ]
        stdout: SplitParser {
            onRead: line => {
                const p = line.trim().split("|");
                if (p.length >= 7) {
                    homeWin.kbdMode = parseInt(p[0]) || 0;
                    homeWin.kbdSpeed = parseInt(p[1]) || 0;
                    homeWin.kbdBright = parseInt(p[2]) || 0;
                    if (p[3] && p[3].length === 6) homeWin.pickedColor = "#" + p[3];
                    homeWin.mouseEffect = parseInt(p[4]) || 0;
                    homeWin.mouseSpeed = parseInt(p[5]) || 0;
                    homeWin.mouseBright = parseInt(p[6]) || 0;
                }
            }
        }
    }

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
        rgbExpanded = (which === "rgb") ? !rgbExpanded : false;
        budsExpanded = (which === "buds") ? !budsExpanded : false;
        lsExpanded = (which === "ls") ? !lsExpanded : false;

        if (audioExpanded) audioDetailProc.running = true;
        if (btExpanded) btListProc.running = true;
        if (vpnExpanded) vpnStatusProc.running = true;
        if (netExpanded) netListProc.running = true;
        if (rgbExpanded) rgbReadProc.running = true;
        if (budsExpanded) budsReadProc.running = true;
        if (lsExpanded) lsStatusProc.running = true;
    }

    onOpenChanged: {
        if (!open) stickyMode = false;
        if (open) {
            baseProc.running = true;
            vpnStatusProc.running = true;
            lsStatusProc.running = true;
            heroCanvas.loadImage(Theme.wallpaper !== "" ? ("file://" + Theme.wallpaper) : "");
            if (audioExpanded) audioDetailProc.running = true;
            if (btExpanded) btListProc.running = true;
            if (budsExpanded) budsReadProc.running = true;
            if (netExpanded) netListProc.running = true;
        }
    }

    // === TOZO NC20 headphones (vendor GATT via tozo-nc20.py) ===
    readonly property string budsScript: Quickshell.env("HOME") + "/.config/quickshell/tozo-nc20.py"
    property bool budsLoaded: false
    property string budBatText: "···"
    property string budMode: "normal"
    property bool budGaming: false
    property bool budAdaptive: false
    property bool budWear: false
    property bool budLdac: false
    property string budEqKey: "custom"
    property string budEqLabel: "Custom"
    property string budGestL: ""
    property string budGestR: ""
    property bool budEqOpen: false

    readonly property var budEqPresets: [
        { k: "flat", l: "Flat" }, { k: "bass_boost", l: "Bass Boost" }, { k: "bass", l: "Bass" },
        { k: "classical", l: "Classical" }, { k: "dance", l: "Dance" }, { k: "deep", l: "Deep" },
        { k: "jazz", l: "Jazz" }, { k: "vocal", l: "Vocal" }, { k: "treble", l: "Treble" },
        { k: "rock", l: "Rock" }, { k: "pop", l: "Pop" }, { k: "latin", l: "Latin" },
        { k: "custom_dip", l: "Custom 800Hz −5" }
    ]

    function budModeLabel() {
        switch (budMode) {
            case "anc": return "ANC";
            case "transparency": return "Transparency";
            case "wind": return "Wind";
            case "leisure": return "Leisure";
            default: return "Normal";
        }
    }

    function budShortTouch(s) {
        const m = { "PLAY/PAUSE": "Play", "FORWARD": "Next", "BACKWARD": "Prev", "ANC": "ANC", "ANC_OFF": "ANC off",
                    "VOLUME_UP": "Vol+", "VOLUME_DOWN": "Vol−", "WAKE_ASSISTANT": "Assistant", "DISABLE": "Off",
                    "TRANSPARENCY": "Transp.", "GAMING_MODE": "Gaming" };
        return m[s] || s;
    }

    function budGestLine(cfg) {
        if (!cfg) return "";
        return budShortTouch(cfg.single_click) + " · " + budShortTouch(cfg.double_click) + " · " +
               budShortTouch(cfg.triple_click) + " · " + budShortTouch(cfg.long_press);
    }

    function budsApply(args) {
        // --fast: SETs only (~1.8s incl. post-connect settle); the --state
        // re-read below is the verification. UI updates optimistically at
        // click sites so taps feel instant instead of laggy.
        Quickshell.execDetached(["python3", budsScript].concat(args).concat(["--fast"]));
        budsRefreshT.restart();
    }

    Timer { id: budsRefreshT; interval: 2200; onTriggered: budsReadProc.running = true }

    Process {
        id: budsReadProc
        command: ["python3", homeWin.budsScript, "--state"]
        stdout: SplitParser {
            onRead: line => {
                try {
                    const d = JSON.parse(line.trim());
                    const b = d.battery || {};
                    const l = b.left || 0, r = b.right || 0;
                    if (b.single !== undefined) homeWin.budBatText = b.single + "%";
                    else if (l > 0 && r > 0) homeWin.budBatText = "L " + l + "% · R " + r + "%";
                    else if (r > 0) homeWin.budBatText = "R " + r + "%";
                    else if (l > 0) homeWin.budBatText = "L " + l + "%";
                    else homeWin.budBatText = "--%";
                    const st = d.states || {};
                    homeWin.budGaming = !!st.gaming_onoff;
                    homeWin.budAdaptive = !!st.adaptive_onoff;
                    homeWin.budWear = !!st.wear_detection;
                    homeWin.budLdac = !!st.ldac_onoff;
                    if (st.anc_onoff) homeWin.budMode = "anc";
                    else if (st.ht_onoff) homeWin.budMode = "transparency";
                    else if (st.wind_noise_onoff) homeWin.budMode = "wind";
                    else if (st.leisure_onoff) homeWin.budMode = "leisure";
                    else homeWin.budMode = "normal";
                    const bc = d.button_config || {};
                    homeWin.budGestL = budGestLine(bc.left);
                    homeWin.budGestR = budGestLine(bc.right);
                    const pk = (d.senior_eq || {}).preset || "custom";
                    homeWin.budEqKey = pk;
                    let lbl = "Custom";
                    for (let i = 0; i < homeWin.budEqPresets.length; i++)
                        if (homeWin.budEqPresets[i].k === pk) lbl = homeWin.budEqPresets[i].l;
                    homeWin.budEqLabel = lbl;
                    homeWin.budsLoaded = true;
                } catch (e) { }
            }
        }
        onExited: code => { if (code !== 0 && !homeWin.budsLoaded) homeWin.budBatText = "not conn."; }
    }

    Process {
        id: lsStatusProc
        command: ["bash", "-c",
            "systemctl --user is-active --quiet localsend-daemon.service && echo 'ACTIVE|1' || echo 'ACTIVE|0'; " +
            "if [ -f /tmp/localsend-peers.json ]; then " +
            "  jq -r '.[] | \"PEER|\\(.alias)|\\(.ip)|\\(.port)|\\(.protocol)|\\(.deviceType)\"' /tmp/localsend-peers.json 2>/dev/null; " +
            "fi"
        ]
        property var _buf: []
        onRunningChanged: if (running) _buf = []
        stdout: SplitParser {
            onRead: line => {
                const p = line.trim().split("|");
                if (p[0] === "ACTIVE") homeWin.lsActive = (p[1] === "1");
                else if (p[0] === "PEER" && p.length >= 6) {
                    lsStatusProc._buf.push({ alias: p[1], ip: p[2], port: p[3], proto: p[4], dtype: p[5] });
                }
            }
        }
        onExited: homeWin.lsPeers = lsStatusProc._buf.slice()
    }

    Process {
        id: baseProc
        command: ["bash", "-c",
            "vraw=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || echo 'Volume: 0.50'); " +
            "vp=$(echo \"$vraw\" | awk '{printf \"%d\", $2*100}'); " +
            "echo \"$vraw\" | grep -q MUTED && vm=1 || vm=0; " +
            "bp=$(brightnessctl -d intel_backlight -m 2>/dev/null | awk -F, '{gsub(/%/,\"\",$4); print $4}' || echo 70); " +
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
                            color: pBtnM.containsMouse ? (modelData.danger ? Theme.danger : Theme.accent) : Theme.bg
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
                    ThemedSlider {
                        Layout.fillWidth: true; from: 0; to: 100; stepSize: 2
                        trackColor: homeWin.volMuted ? Theme.danger : Theme.accent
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
                                ThemedSlider {
                                    Layout.fillWidth: true; from: 0; to: 150; stepSize: 5; value: modelData.vol
                                    trackColor: Theme.accent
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
                    ThemedSlider {
                        Layout.fillWidth: true; from: 5; to: 100; stepSize: 2
                        trackColor: Theme.accent2
                        value: homeWin.brightPct
                        onMoved: { homeWin.brightPct = Math.round(value); Quickshell.execDetached(["brightnessctl", "-d", "intel_backlight", "set", String(homeWin.brightPct) + "%"]); }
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
                    ThemedSlider {
                        Layout.fillWidth: true; from: 0; to: 100; stepSize: 5; value: homeWin.extBrightPct
                        trackColor: Theme.accent2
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

            // Bluetooth Tile (Uniform card color + green/red status dot)
            Rectangle {
                Layout.fillWidth: true; implicitHeight: 54; radius: 13
                color: btHover.containsMouse ? Theme.surfaceHover : Theme.surfaceTranslucent
                border.width: homeWin.btExpanded ? 1 : 0; border.color: Theme.accent
                Behavior on color { ColorAnimation { duration: 130 } }

                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8; spacing: 6
                    Item {
                        Layout.fillWidth: true; Layout.fillHeight: true
                        RowLayout {
                            anchors.fill: parent; spacing: 10
                            Text { text: "󰂯"; font.family: Theme.fontFamily; font.pixelSize: 18; color: Theme.accent }
                            ColumnLayout {
                                spacing: 1
                                RowLayout {
                                    spacing: 5
                                    Text { text: "Bluetooth"; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.text }
                                    Rectangle { width: 7; height: 7; radius: 4; color: homeWin.btPowered ? Theme.success : Theme.danger }
                                }
                                Text { text: homeWin.btPowered ? "On" : "Off"; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted }
                            }
                        }
                        MouseArea {
                            id: btHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { homeWin.btPowered = !homeWin.btPowered; Quickshell.execDetached(["bluetoothctl", "power", homeWin.btPowered ? "on" : "off"]); refreshTimer.restart(); }
                        }
                    }
                    Rectangle {
                        implicitWidth: 26; implicitHeight: 34; radius: 8; color: btCM.containsMouse ? Theme.bgTranslucent : "transparent"
                        Text { anchors.centerIn: parent; text: homeWin.btExpanded ? "󰅃" : "󰅀"; font.family: Theme.fontFamily; font.pixelSize: 14; color: Theme.textMuted }
                        MouseArea { id: btCM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: homeWin.toggleDrawer("bt") }
                    }
                }
            }

            // VPN (Tailscale) Tile (Uniform card color + green/red status dot)
            Rectangle {
                Layout.fillWidth: true; implicitHeight: 54; radius: 13
                color: vpnHover.containsMouse ? Theme.surfaceHover : Theme.surfaceTranslucent
                border.width: homeWin.vpnExpanded ? 1 : 0; border.color: Theme.accent
                Behavior on color { ColorAnimation { duration: 130 } }

                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8; spacing: 6
                    Item {
                        Layout.fillWidth: true; Layout.fillHeight: true
                        RowLayout {
                            anchors.fill: parent; spacing: 10
                            Text { text: "󰋊"; font.family: Theme.fontFamily; font.pixelSize: 18; color: Theme.accent }
                            ColumnLayout {
                                spacing: 1
                                RowLayout {
                                    spacing: 5
                                    Text { text: "VPN"; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.text }
                                    Rectangle { width: 7; height: 7; radius: 4; color: homeWin.vpnActive ? Theme.success : Theme.danger }
                                }
                                Text { text: homeWin.vpnActive ? "Tailscale" : "Off"; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted }
                            }
                        }
                        MouseArea {
                            id: vpnHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { homeWin.vpnActive = !homeWin.vpnActive; Quickshell.execDetached(["tailscale", homeWin.vpnActive ? "up" : "down"]); refreshTimer.restart(); }
                        }
                    }
                    Rectangle {
                        implicitWidth: 26; implicitHeight: 34; radius: 8; color: vpnCM.containsMouse ? Theme.bgTranslucent : "transparent"
                        Text { anchors.centerIn: parent; text: homeWin.vpnExpanded ? "󰅃" : "󰅀"; font.family: Theme.fontFamily; font.pixelSize: 14; color: Theme.textMuted }
                        MouseArea { id: vpnCM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: homeWin.toggleDrawer("vpn") }
                    }
                }
            }

            // Headphones (TOZO NC20) Tile (Uniform card color + green/muted status dot)
            Rectangle {
                Layout.fillWidth: true; implicitHeight: 54; radius: 13
                color: budsTM.containsMouse ? Theme.surfaceHover : Theme.surfaceTranslucent
                border.width: homeWin.budsExpanded ? 1 : 0; border.color: Theme.accent
                Behavior on color { ColorAnimation { duration: 130 } }

                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 10; spacing: 10
                    Text { text: "󰋋"; font.family: Theme.fontFamily; font.pixelSize: 18; color: Theme.accent }
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 1
                        RowLayout {
                            spacing: 5
                            Text { text: "Headphones"; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.text }
                            Rectangle { width: 7; height: 7; radius: 4; color: homeWin.budsLoaded ? Theme.success : Theme.textMuted }
                        }
                        Text { text: "NC20 · " + homeWin.budModeLabel(); font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted; elide: Text.ElideRight; Layout.fillWidth: true }
                    }
                    Text { text: homeWin.budsExpanded ? "󰅃" : "󰅀"; font.family: Theme.fontFamily; font.pixelSize: 14; color: Theme.textMuted }
                }

                MouseArea {
                    id: budsTM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: homeWin.toggleDrawer("buds")
                }
            }

            // RGB Tile (Uniform card color + green/red status dot)
            Rectangle {
                Layout.fillWidth: true; implicitHeight: 54; radius: 13
                color: rgbHover.containsMouse ? Theme.surfaceHover : Theme.surfaceTranslucent
                border.width: homeWin.rgbExpanded ? 1 : 0; border.color: Theme.accent
                Behavior on color { ColorAnimation { duration: 130 } }

                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 10; spacing: 10
                    Text { text: "󰌌"; font.family: Theme.fontFamily; font.pixelSize: 18; color: Theme.accent }
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 1
                        RowLayout {
                            spacing: 5
                            Text { text: "RGB"; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.text }
                            Rectangle { width: 7; height: 7; radius: 4; color: homeWin.kbdMode > 0 ? Theme.success : Theme.danger }
                        }
                        Text { text: "#" + homeWin.toHex6(homeWin.pickedColor).toUpperCase(); font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted }
                    }
                    Text { text: homeWin.rgbExpanded ? "󰅃" : "󰅀"; font.family: Theme.fontFamily; font.pixelSize: 14; color: Theme.textMuted }
                }

                MouseArea {
                    id: rgbHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: homeWin.toggleDrawer("rgb")
                }
            }

            // Network Tile (Uniform card color + green/red status dot)
            Rectangle {
                Layout.fillWidth: true; implicitHeight: 54; radius: 13
                color: netHover.containsMouse ? Theme.surfaceHover : Theme.surfaceTranslucent
                border.width: homeWin.netExpanded ? 1 : 0; border.color: Theme.accent
                Behavior on color { ColorAnimation { duration: 130 } }

                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8; spacing: 6
                    Item {
                        Layout.fillWidth: true; Layout.fillHeight: true
                        RowLayout {
                            anchors.fill: parent; spacing: 10
                            Text { text: "󰖩"; font.family: Theme.fontFamily; font.pixelSize: 18; color: Theme.accent }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                RowLayout {
                                    spacing: 5
                                    Text { text: "Network"; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.text }
                                    Rectangle { width: 7; height: 7; radius: 4; color: (homeWin.wifiEnabled && homeWin.netSummary !== "Offline") ? Theme.success : Theme.danger }
                                }
                                Text { text: homeWin.netSummary; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted; elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                        }
                        MouseArea {
                            id: netHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { homeWin.wifiEnabled = !homeWin.wifiEnabled; Quickshell.execDetached(["nmcli", "radio", "wifi", homeWin.wifiEnabled ? "on" : "off"]); refreshTimer.restart(); }
                        }
                    }
                    Rectangle {
                        implicitWidth: 26; implicitHeight: 34; radius: 8; color: netCM.containsMouse ? Theme.bgTranslucent : "transparent"
                        Text { anchors.centerIn: parent; text: homeWin.netExpanded ? "󰅃" : "󰅀"; font.family: Theme.fontFamily; font.pixelSize: 14; color: Theme.textMuted }
                        MouseArea { id: netCM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: homeWin.toggleDrawer("net") }
                    }
                }
            }

            // LocalSend Tile (Uniform card color + green/red status dot)
            Rectangle {
                Layout.fillWidth: true; implicitHeight: 54; radius: 13
                color: lsHover.containsMouse ? Theme.surfaceHover : Theme.surfaceTranslucent
                border.width: homeWin.lsExpanded ? 1 : 0; border.color: Theme.accent
                Behavior on color { ColorAnimation { duration: 130 } }

                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8; spacing: 6
                    Item {
                        Layout.fillWidth: true; Layout.fillHeight: true
                        RowLayout {
                            anchors.fill: parent; spacing: 10
                            Text { text: "󰒍"; font.family: Theme.fontFamily; font.pixelSize: 18; color: Theme.accent }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                RowLayout {
                                    spacing: 5
                                    Text { text: "LocalSend"; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.text }
                                    Rectangle { width: 7; height: 7; radius: 4; color: homeWin.lsActive ? Theme.success : Theme.danger }
                                }
                                Text { text: homeWin.lsActive ? (homeWin.lsPeers.length + " nearby") : "Off"; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted; elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                        }
                        MouseArea {
                            id: lsHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                homeWin.lsActive = !homeWin.lsActive;
                                Quickshell.execDetached(["systemctl", "--user", homeWin.lsActive ? "start" : "stop", "localsend-daemon.service"]);
                                lsRefreshT.restart();
                            }
                        }
                    }
                    Rectangle {
                        implicitWidth: 26; implicitHeight: 34; radius: 8; color: lsCM.containsMouse ? Theme.bgTranslucent : "transparent"
                        Text { anchors.centerIn: parent; text: homeWin.lsExpanded ? "󰅃" : "󰅀"; font.family: Theme.fontFamily; font.pixelSize: 14; color: Theme.textMuted }
                        MouseArea { id: lsCM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: homeWin.toggleDrawer("ls") }
                    }
                }
            }
        }

        // === EXPANDED DRAWER: RGB LIGHTING ===
        Rectangle {
            visible: homeWin.rgbExpanded
            Layout.fillWidth: true; implicitHeight: 244; radius: 13; color: Theme.surfaceTranslucent
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 10; spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    Rectangle { width: 13; height: 13; radius: 7; color: homeWin.pickedColor; border.width: 1; border.color: Theme.text }
                    Text { text: "#" + homeWin.toHex6(homeWin.pickedColor).toUpperCase(); font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.text }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        implicitWidth: saveRgbTxt.implicitWidth + 16; implicitHeight: 22; radius: 7
                        color: homeWin.rgbSavedFlash ? Theme.success : Theme.accent
                        Behavior on color { ColorAnimation { duration: 140 } }
                        Text {
                            id: saveRgbTxt; anchors.centerIn: parent
                            text: homeWin.rgbSavedFlash ? "Saved!" : ("Save for " + Theme.name)
                            font.family: Theme.fontFamily; font.pixelSize: 9; font.bold: true; color: Theme.bg
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: homeWin.saveRgbForWallpaper() }
                    }
                }

                // Hue Bar
                Rectangle {
                    id: hueBar
                    Layout.fillWidth: true; height: 16; radius: 8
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
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        function pickAt(mx) {
                            const h = Math.max(0, Math.min(1, mx / hueBar.width));
                            homeWin.pickedColor = Qt.hsva(h, 0.88, 1.0, 1.0);
                        }
                        onPressed: m => pickAt(m.x)
                        onPositionChanged: m => { if (pressed) pickAt(m.x); }
                        onReleased: homeWin.applyRgbNow()
                    }
                }

                // Swatches
                RowLayout {
                    Layout.fillWidth: true; spacing: 5
                    Repeater {
                        model: ["#7e26ff", "#b48eff", "#ff1a3c", "#f472b6", "#10e860", "#38bdf8", "#facc15", "#ffffff"]
                        delegate: Rectangle {
                            required property string modelData
                            Layout.fillWidth: true; height: 16; radius: 5; color: modelData
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: { homeWin.pickedColor = modelData; homeWin.applyRgbNow(); }
                            }
                        }
                    }
                }

                // Modes: Off / Static / Breath / Cycle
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
                            Layout.fillWidth: true; implicitHeight: 24; radius: 7
                            color: homeWin.kbdMode === modelData.k ? Theme.accent : Theme.bgTranslucent
                            Text {
                                anchors.centerIn: parent; text: modelData.l
                                font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true
                                color: homeWin.kbdMode === modelData.k ? Theme.bg : Theme.text
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: { homeWin.kbdMode = modelData.k; homeWin.mouseEffect = modelData.m; homeWin.applyRgbNow(); }
                            }
                        }
                    }
                }

                // Keyboard Brightness
                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    Text { text: "󰌌"; font.family: Theme.fontFamily; font.pixelSize: 13; color: Theme.accent; Layout.preferredWidth: 18 }
                    ThemedSlider {
                        Layout.fillWidth: true; from: 0; to: 10; stepSize: 1; value: homeWin.kbdBright
                        trackColor: Theme.accent
                        onMoved: { homeWin.kbdBright = Math.round(value); homeWin.applyRgbNow(); }
                    }
                    Text { text: String(homeWin.kbdBright); font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted; Layout.preferredWidth: 24; horizontalAlignment: Text.AlignRight }
                }

                // Mouse Brightness
                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    Text { text: "󰍽"; font.family: Theme.fontFamily; font.pixelSize: 13; color: Theme.accent2; Layout.preferredWidth: 18 }
                    ThemedSlider {
                        Layout.fillWidth: true; from: 0; to: 100; stepSize: 5; value: homeWin.mouseBright
                        trackColor: Theme.accent2
                        onMoved: { homeWin.mouseBright = Math.round(value); homeWin.applyRgbNow(); }
                    }
                    Text { text: homeWin.mouseBright + "%"; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted; Layout.preferredWidth: 28; horizontalAlignment: Text.AlignRight }
                }

                // Speed
                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    Text { text: "󰓅"; font.family: Theme.fontFamily; font.pixelSize: 13; color: Theme.textMuted; Layout.preferredWidth: 18 }
                    ThemedSlider {
                        Layout.fillWidth: true; from: 0; to: 3; stepSize: 1; value: homeWin.kbdSpeed
                        trackColor: Theme.textMuted
                        onMoved: { homeWin.kbdSpeed = Math.round(value); homeWin.mouseSpeed = Math.round(value); homeWin.applyRgbNow(); }
                    }
                    Text { text: String(homeWin.kbdSpeed); font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted; Layout.preferredWidth: 24; horizontalAlignment: Text.AlignRight }
                }
            }
        }

        // === EXPANDED DRAWER: HEADPHONES (TOZO NC20) ===
        Rectangle {
            visible: homeWin.budsExpanded
            Layout.fillWidth: true; implicitHeight: 230 + (homeWin.budEqOpen ? 132 : 0); radius: 13; color: Theme.surfaceTranslucent
            Behavior on implicitHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 10; spacing: 8

                // Header: name + exact battery + refresh
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    Text { text: "󰋋"; font.family: Theme.fontFamily; font.pixelSize: 15; color: Theme.accent }
                    Text { text: "TOZO NC20"; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.text }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        implicitWidth: 58; implicitHeight: 20; radius: 6; color: Theme.bgTranslucent
                        Text { anchors.centerIn: parent; text: "Refresh"; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.success }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: budsReadProc.running = true }
                    }
                }

                // Listening mode: segmented pills (mutually exclusive on the buds)
                Rectangle {
                    Layout.fillWidth: true; implicitHeight: 30; radius: 9; color: Theme.bgTranslucent
                    RowLayout {
                        anchors.fill: parent; anchors.margins: 3; spacing: 3
                        Repeater {
                            model: [
                                { k: "normal", l: "Off" }, { k: "anc", l: "ANC" },
                                { k: "transparency", l: "Transp." }, { k: "wind", l: "Wind" },
                                { k: "leisure", l: "Leisure" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true; Layout.fillHeight: true; radius: 7
                                readonly property bool active: homeWin.budMode === modelData.k
                                color: active ? Theme.accent : "transparent"
                                Behavior on color { ColorAnimation { duration: 140 } }
                                Text {
                                    anchors.centerIn: parent; text: modelData.l
                                    font.family: Theme.fontFamily; font.pixelSize: 9; font.bold: active
                                    color: parent.active ? Theme.bg : Theme.textMuted
                                }
                                MouseArea {
                                    id: modeM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { if (!parent.active) { homeWin.budMode = modelData.k; homeWin.budsApply(["--set", "mode", modelData.k]); } }
                                }
                            }
                        }
                    }
                }

                // Toggles: Gaming (low latency; applies with both buds in,
                // ~2s delayed) + Wear detect.
                // (Adaptive ON/OFF is erratic; LDAC drops the LE link each
                //  flip -- both stay out. See tozo-nc20.py --set.)
                GridLayout {
                    Layout.fillWidth: true; columns: 2; columnSpacing: 8; rowSpacing: 8
                    BudToggle { Layout.fillWidth: true; label: "Gaming (low latency)"; on: homeWin.budGaming; setKey: "gaming"; onToggledOnOff: (key, nowOn) => { homeWin.budGaming = nowOn; homeWin.budsApply(["--set", key, nowOn ? "on" : "off"]); } }
                    BudToggle { Layout.fillWidth: true; label: "Wear detect"; on: homeWin.budWear; setKey: "wear"; onToggledOnOff: (key, nowOn) => { homeWin.budWear = nowOn; homeWin.budsApply(["--set", key, nowOn ? "on" : "off"]); } }
                }

                // EQ preset dropdown
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    Text { text: "EQ"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.textMuted; Layout.preferredWidth: 44 }
                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 28; radius: 8
                        color: eqBtnM.containsMouse ? Theme.surfaceHover : Theme.bgTranslucent
                        Behavior on color { ColorAnimation { duration: 130 } }
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8
                            Text { text: homeWin.budEqLabel; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.text; Layout.fillWidth: true; elide: Text.ElideRight }
                            Text { text: homeWin.budEqOpen ? "󰅃" : "󰅀"; font.family: Theme.fontFamily; font.pixelSize: 13; color: Theme.textMuted }
                        }
                        MouseArea { id: eqBtnM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: homeWin.budEqOpen = !homeWin.budEqOpen }
                    }
                }
                Flickable {
                    visible: homeWin.budEqOpen
                    Layout.fillWidth: true; implicitHeight: 124
                    contentHeight: eqList.implicitHeight; clip: true
                    ColumnLayout {
                        id: eqList
                        width: parent.width; spacing: 4
                        Repeater {
                            model: homeWin.budEqPresets
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true; implicitHeight: 24; radius: 7
                                color: homeWin.budEqKey === modelData.k ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22) : Theme.bgTranslucent
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.margins: 10
                                    text: (homeWin.budEqKey === modelData.k ? "● " : "○ ") + modelData.l
                                    font.family: Theme.fontFamily; font.pixelSize: 10
                                    color: homeWin.budEqKey === modelData.k ? Theme.accent : Theme.text
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: { homeWin.budEqOpen = false; homeWin.budEqKey = modelData.k; homeWin.budEqLabel = modelData.l; homeWin.budsApply(["--set", "eq_preset", modelData.k]); }
                                }
                            }
                        }
                    }
                }

                // Touch gestures (read-only, from the buds)
                ColumnLayout {
                    visible: homeWin.budGestL !== ""
                    Layout.fillWidth: true; spacing: 2
                    Text { text: "Gestures — tap · double · triple · long"; font.family: Theme.fontFamily; font.pixelSize: 9; font.bold: true; color: Theme.textMuted }
                    Text { text: "L: " + homeWin.budGestL; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted; elide: Text.ElideRight; Layout.fillWidth: true }
                    Text { text: "R: " + homeWin.budGestR; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted; elide: Text.ElideRight; Layout.fillWidth: true }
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

        // === EXPANDED DRAWER: LOCALSEND ===
        Rectangle {
            visible: homeWin.lsExpanded
            Layout.fillWidth: true; implicitHeight: 148; radius: 13; color: Theme.surfaceTranslucent
            Timer { id: lsRefreshT; interval: 900; onTriggered: lsStatusProc.running = true }

            ColumnLayout {
                anchors.fill: parent; anchors.margins: 10; spacing: 6
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "LocalSend · Click device to send file"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.textMuted; Layout.fillWidth: true; elide: Text.ElideRight }
                    Rectangle {
                        implicitWidth: 54; implicitHeight: 20; radius: 6; color: Theme.bgTranslucent
                        Text { anchors.centerIn: parent; text: "Refresh"; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.success }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: lsStatusProc.running = true }
                    }
                }
                Text {
                    visible: !homeWin.lsActive || homeWin.lsPeers.length === 0
                    Layout.fillWidth: true; Layout.fillHeight: true; verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                    text: !homeWin.lsActive ? "LocalSend is Off. Click the tile to turn it On." : "Listening on LAN... Open LocalSend on your phone or PC."
                    font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted
                }
                ListView {
                    visible: homeWin.lsActive && homeWin.lsPeers.length > 0
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 4
                    model: homeWin.lsPeers
                    delegate: Rectangle {
                        required property var modelData
                        width: ListView.view.width; implicitHeight: 30; radius: 8
                        color: lsDM.containsMouse ? Theme.surfaceHover : Theme.bgTranslucent
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 8
                            Text {
                                text: modelData.dtype === "mobile" ? "󰄜" : (modelData.dtype === "tablet" ? "󰓶" : "󰌢")
                                font.family: Theme.fontFamily; font.pixelSize: 13; color: Theme.success
                            }
                            Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.alias; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.text }
                            Text { text: "Send 󰒍"; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.accent }
                        }
                        MouseArea {
                            id: lsDM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                homeWin.open = false;
                                Quickshell.execDetached(["python3", Quickshell.env("HOME") + "/.local/bin/localsend-daemon.py", "send", modelData.ip, String(modelData.port), modelData.proto]);
                            }
                        }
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


