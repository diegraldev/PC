import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets

DropPanel {
    id: monWin

    panelWidth: 500
    panelHeight: 445
    rightOffset: 10

    onSwipeNext: page = Math.min(1, page + 1)
    onSwipePrev: page = Math.max(0, page - 1)

    property int page: 0 // 0: System Gauges & Dual Graph, 1: Task Manager
    property string sortBy: "cpu"

    // Metrics
    property string cpuModel: "i7-11800H"
    property int cpuPct: 0
    property int cpuTempNum: 0
    property string loadAvg: "0.00"
    property string ramText: "-- / -- GB"
    property int ramPct: 0

    property string gpuModel: "Intel UHD"
    property int gpuPct: 0
    property int gpuTempNum: 0
    property string gpuWatt: "-- W"
    property string vramText: "-- / -- GB"
    property int vramPct: 0

    property string diskUsedTotal: "-- / -- GB"
    property int diskPct: 0
    property int diskTempNum: 0
    property string uptimeStr: "--"

    property var cpuHistory: [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
    property var gpuHistory: [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
    property var processes: []

    // "Liberar RAM" button state (-1 = no result shown)
    property bool ramFreeBusy: false
    property int ramFreedMiB: -1

    Timer {
        interval: 2000
        running: monWin.open
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            sysProc.running = true;
            if (monWin.page === 1) psProc.running = true;
        }
    }

    onPageChanged: if (open && page === 1) psProc.running = true

    Process {
        id: sysProc
        command: ["bash", "-c",
            "read _ u1 n1 s1 i1 w1 q1 sq1 _ < /proc/stat; t1=$((u1+n1+s1+i1+w1+q1+sq1)); a1=$((u1+n1+s1+q1+sq1)); " +
            "sleep 0.2; " +
            "read _ u2 n2 s2 i2 w2 q2 sq2 _ < /proc/stat; t2=$((u2+n2+s2+i2+w2+q2+sq2)); a2=$((u2+n2+s2+q2+sq2)); " +
            "dt=$((t2-t1)); [ $dt -gt 0 ] && cpup=$(( (a2-a1)*100/dt )) || cpup=0; " +
            "ct=0; for h in /sys/class/hwmon/hwmon*; do [ \"$(cat $h/name 2>/dev/null)\" = 'coretemp' ] && ct=$(cat $h/temp1_input 2>/dev/null) && break; done; ct=$((ct/1000)); " +
            "ld=$(awk '{print $1}' /proc/loadavg); " +
            "read memT memA <<< $(awk '/MemTotal/{t=$2} /MemAvailable/{a=$2} END{print t, a}' /proc/meminfo); " +
            "memU=$((memT - memA)); ramp=$((memU*100/memT)); " +
            "ramg=$(awk -v u=$memU -v t=$memT 'BEGIN{printf \"%.1f / %.0f GB\", u/1048576, t/1048576}'); " +
            "if command -v nvidia-smi >/dev/null 2>&1; then " +
            "  IFS=',' read gp gt gw vu vt <<< $(nvidia-smi --query-gpu=utilization.gpu,temperature.gpu,power.draw,memory.used,memory.total --format=csv,noheader,nounits 2>/dev/null | head -1); " +
            "  gname='RTX 3070'; gp=${gp// /}; gt=${gt// /}; gw=$(awk -v w=${gw// /} 'BEGIN{printf \"%.0f W\", w+0}'); " +
            "  vp=$(awk -v u=${vu// /} -v t=${vt// /} 'BEGIN{printf \"%d\", (t>0 ? u*100/t : 0)}'); " +
            "  vtxt=$(awk -v u=${vu// /} -v t=${vt// /} 'BEGIN{printf \"%.1f / %.0f GB\", u/1024, t/1024}'); " +
            "else " +
            "  gname='Intel UHD'; gp=$((cpup / 2)); gt=$ct; gw='iGPU'; vp=$ramp; vtxt='Shared'; " +
            "fi; " +
            "read du dt_g dp <<< $(df -BG / | awk 'NR==2{gsub(/G/,\"\",$3); gsub(/G/,\"\",$2); gsub(/%/,\"\",$5); print $3, $2, $5}'); " +
            "nt=0; for h in /sys/class/hwmon/hwmon*; do [ \"$(cat $h/name 2>/dev/null)\" = 'nvme' ] && nt=$(cat $h/temp1_input 2>/dev/null) && break; done; nt=$((nt/1000)); " +
            "up=$(uptime -p); " +
            "printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s / %s GB|%s|%s|%s\\n' \"$cpup\" \"$ct\" \"$ld\" \"$ramg\" \"$ramp\" \"$gname\" \"$gp\" \"$gt\" \"$gw\" \"$vtxt\" \"$vp\" \"$du\" \"$dt_g\" \"$dp\" \"$nt\" \"$up\""
        ]
        stdout: SplitParser {
            onRead: line => {
                const p = line.trim().split("|");
                if (p.length >= 15) {
                    const c = parseInt(p[0]) || 0;
                    const g = parseInt(p[6]) || 0;
                    monWin.cpuPct = c;
                    monWin.cpuTempNum = parseInt(p[1]) || 0;
                    monWin.loadAvg = p[2];
                    monWin.ramText = p[3];
                    monWin.ramPct = parseInt(p[4]) || 0;
                    monWin.gpuModel = p[5];
                    monWin.gpuPct = g;
                    monWin.gpuTempNum = parseInt(p[7]) || 0;
                    monWin.gpuWatt = p[8];
                    monWin.vramText = p[9];
                    monWin.vramPct = parseInt(p[10]) || 0;
                    monWin.diskUsedTotal = p[11];
                    monWin.diskPct = parseInt(p[12]) || 0;
                    monWin.diskTempNum = parseInt(p[13]) || 0;
                    monWin.uptimeStr = p[14];

                    const ch = monWin.cpuHistory.slice(1); ch.push(c); monWin.cpuHistory = ch;
                    const gh = monWin.gpuHistory.slice(1); gh.push(g); monWin.gpuHistory = gh;

                    cpuGauge.requestPaint();
                    gpuGauge.requestPaint();
                    dualChart.requestPaint();
                }
            }
        }
    }

    // Grouped by root ancestor (children collapse under their parent app),
    // aggregated CPU/RAM. See procgroups.py next to this file.
    Process {
        id: psProc
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/procgroups.py", monWin.sortBy]
        property var _buf: []
        onRunningChanged: if (running) _buf = []
        stdout: SplitParser {
            onRead: line => {
                const p = line.trim().split("|");
                if (p.length >= 4) psProc._buf.push({ pid: p[0], name: p[1], cpu: p[2], ram: p[3], count: p.length >= 5 ? (parseInt(p[4]) || 1) : 1 });
            }
        }
        onExited: monWin.processes = psProc._buf.slice()
    }

    // "Liberar RAM": ram-free.sh reclaims cache + swaps cold anon pages of
    // the user slice to zram via cgroup memory.reclaim (no root needed).
    // Prints MiB gained in MemAvailable.
    Process {
        id: ramFreeProc
        command: ["bash", Quickshell.env("HOME") + "/.config/quickshell/ram-free.sh"]
        stdout: SplitParser {
            onRead: line => { monWin.ramFreedMiB = parseInt(line.trim()) || 0; }
        }
        onExited: {
            monWin.ramFreeBusy = false;
            ramFreeMsgTimer.restart();
            sysProc.running = true;
            psProc.running = true;
        }
    }

    Timer {
        id: ramFreeMsgTimer
        interval: 2600
        onTriggered: monWin.ramFreedMiB = -1
    }

    function procIcon(name) {
        if (!name) return "";
        const n = String(name).toLowerCase();
        const known = {
            "chrome": ["google-chrome", "chromium", "ardia"], "chromium": ["chromium", "ardia"],
            "firefox": ["firefox"], "code": ["code"], "cursor": ["cursor"],
            "ghostty": ["com.mitchellh.ghostty", "ghostty"], "niri": ["niri"],
            "quickshell": ["quickshell"], "t3code": ["t3code"],
            "spotifast": ["spotify"], "zapfast": ["zapfast"], "discord-phoenix": ["discord"],
            "obsidian": ["obsidian"], "cargo": ["rust"], "rustc": ["rust"],
            "python3": ["python3"], "node": ["nodejs"], "java": ["java"], "ffmpeg": ["ffmpeg"]
        };
        const key = known[n] || "";
        if (key) {
            const keys = Array.isArray(key) ? key : [key];
            for (let i = 0; i < keys.length; i++) {
                const kp = Quickshell.iconPath(keys[i], true);
                if (kp) return kp;
            }
        }
        const entry = DesktopEntries.heuristicLookup(name);
        if (entry && entry.icon) {
            if (entry.icon.startsWith("/")) return "file://" + entry.icon;
            return Quickshell.iconPath(entry.icon, true);
        }
        return "";
    }

    function paintArc(canvas, pct, accentCol) {
        var ctx = canvas.getContext("2d");
        var w = canvas.width, h = canvas.height;
        ctx.reset();
        if (w <= 0 || h <= 0) return;
        var cx = w / 2, cy = h / 2, r = Math.min(w, h) / 2 - 7;
        var start = -Math.PI / 2;

        // Track ring
        ctx.beginPath();
        ctx.arc(cx, cy, r, 0, Math.PI * 2);
        ctx.strokeStyle = Qt.rgba(Theme.border.r, Theme.border.g, Theme.border.b, 0.45);
        ctx.lineWidth = 7;
        ctx.stroke();

        // Active arc
        var end = start + (Math.min(100, Math.max(0, pct)) / 100) * Math.PI * 2;
        ctx.beginPath();
        ctx.arc(cx, cy, r, start, end);
        ctx.strokeStyle = accentCol;
        ctx.lineWidth = 7;
        ctx.lineCap = "round";
        ctx.stroke();
    }

    function paintSmoothSeries(ctx, data, w, h, col) {
        if (!data || data.length < 2) return;
        var step = w / (data.length - 1);
        var pts = [];
        for (var i = 0; i < data.length; i++) {
            pts.push({
                x: i * step,
                y: h - (Math.min(100, Math.max(0, data[i])) / 100) * (h - 10) - 5
            });
        }

        ctx.beginPath();
        ctx.moveTo(pts[0].x, pts[0].y);
        for (var j = 0; j < pts.length - 1; j++) {
            var xc = (pts[j].x + pts[j + 1].x) / 2;
            var yc = (pts[j].y + pts[j + 1].y) / 2;
            ctx.quadraticCurveTo(pts[j].x, pts[j].y, xc, yc);
        }
        ctx.lineTo(pts[pts.length - 1].x, pts[pts.length - 1].y);
        ctx.strokeStyle = col;
        ctx.lineWidth = 2;
        ctx.stroke();

        ctx.lineTo(w, h);
        ctx.lineTo(0, h);
        ctx.closePath();
        var grad = ctx.createLinearGradient(0, 0, 0, h);
        grad.addColorStop(0, Qt.rgba(col.r, col.g, col.b, 0.28));
        grad.addColorStop(1, Qt.rgba(col.r, col.g, col.b, 0.0));
        ctx.fillStyle = grad;
        ctx.fill();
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
                    id: monPages
                    height: parent.height
                    x: -monWin.page * parent.width
                    Behavior on x { NumberAnimation { duration: Theme.durationSpatial; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveSpatial } }

                    // === PAGE 0: MODERN SYSTEM GAUGES + DISK + DUAL GRAPH ===
                    ColumnLayout {
                        width: monPages.parent.width
                        height: monPages.parent.height
                        spacing: 10

                        // Header: SYSTEM + uptime
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "󰍛  SYSTEM"; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.accent }
                            Item { Layout.fillWidth: true }
                            Text { text: monWin.uptimeStr; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted }
                        }

                        // Top 2 Cards: CPU & GPU
                        RowLayout {
                            Layout.fillWidth: true
                            implicitHeight: 175
                            spacing: 10

                            // CPU Card
                            Rectangle {
                                Layout.fillWidth: true; Layout.fillHeight: true
                                radius: 14; color: Theme.surfaceTranslucent

                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 12; spacing: 8

                                    RowLayout {
                                        spacing: 6
                                        Rectangle { width: 7; height: 7; radius: 4; color: Theme.accent }
                                        Text { text: "CPU"; font.family: Theme.fontFamily; font.pixelSize: 12; font.bold: true; color: Theme.text }
                                        Text { text: monWin.cpuModel; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted; elide: Text.ElideRight; Layout.fillWidth: true }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true; Layout.fillHeight: true; spacing: 12

                                        Item {
                                            implicitWidth: 74; implicitHeight: 74
                                            Canvas {
                                                id: cpuGauge; anchors.fill: parent; antialiasing: true
                                                onPaint: monWin.paintArc(cpuGauge, monWin.cpuPct, Theme.accent)
                                            }
                                            Text {
                                                anchors.centerIn: parent
                                                text: monWin.cpuPct + "%"
                                                font.family: Theme.fontFamily; font.pixelSize: 15; font.bold: true; color: Theme.text
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 2
                                            Text { text: "󰔏 TEMP"; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted }
                                            Text { text: monWin.cpuTempNum + "°C"; font.family: Theme.fontFamily; font.pixelSize: 22; font.bold: true; color: Theme.text }
                                            Text { text: "load " + monWin.loadAvg; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted }
                                        }
                                    }

                                    // RAM bar inside CPU card
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 4
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "RAM"; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted }
                                            Item { Layout.fillWidth: true }
                                            Text { text: monWin.ramText; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.text }
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true; height: 6; radius: 3; color: Theme.bgTranslucent
                                            Rectangle {
                                                width: parent.width * Math.min(1, monWin.ramPct / 100); height: parent.height; radius: 3; color: Theme.accent2
                                                Behavior on width { NumberAnimation { duration: 300 } }
                                            }
                                        }
                                    }
                                }
                            }

                            // GPU Card
                            Rectangle {
                                Layout.fillWidth: true; Layout.fillHeight: true
                                radius: 14; color: Theme.surfaceTranslucent

                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 12; spacing: 8

                                    RowLayout {
                                        spacing: 6
                                        Rectangle { width: 7; height: 7; radius: 4; color: Theme.success }
                                        Text { text: "GPU"; font.family: Theme.fontFamily; font.pixelSize: 12; font.bold: true; color: Theme.text }
                                        Text { text: monWin.gpuModel; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted; elide: Text.ElideRight; Layout.fillWidth: true }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true; Layout.fillHeight: true; spacing: 12

                                        Item {
                                            implicitWidth: 74; implicitHeight: 74
                                            Canvas {
                                                id: gpuGauge; anchors.fill: parent; antialiasing: true
                                                onPaint: monWin.paintArc(gpuGauge, monWin.gpuPct, Theme.success)
                                            }
                                            Text {
                                                anchors.centerIn: parent
                                                text: monWin.gpuPct + "%"
                                                font.family: Theme.fontFamily; font.pixelSize: 15; font.bold: true; color: Theme.text
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 2
                                            Text { text: "󰔏 TEMP"; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted }
                                            Text { text: monWin.gpuTempNum + "°C"; font.family: Theme.fontFamily; font.pixelSize: 22; font.bold: true; color: Theme.text }
                                            Text { text: monWin.gpuWatt; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted }
                                        }
                                    }

                                    // VRAM bar inside GPU card
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 4
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "VRAM"; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted }
                                            Item { Layout.fillWidth: true }
                                            Text { text: monWin.vramText; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.text }
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true; height: 6; radius: 3; color: Theme.bgTranslucent
                                            Rectangle {
                                                width: parent.width * Math.min(1, monWin.vramPct / 100); height: parent.height; radius: 3; color: Theme.accent2
                                                Behavior on width { NumberAnimation { duration: 300 } }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Middle Full-Width Disk Pill
                        Rectangle {
                            Layout.fillWidth: true; implicitHeight: 42
                            radius: 13; color: Theme.surfaceTranslucent

                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                Text { text: "󰋊 Disk"; font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.textMuted }
                                Rectangle {
                                    Layout.fillWidth: true; height: 7; radius: 4; color: Theme.bgTranslucent
                                    Rectangle {
                                        width: parent.width * Math.min(1, monWin.diskPct / 100); height: parent.height; radius: 4
                                        gradient: Gradient {
                                            orientation: Gradient.Horizontal
                                            GradientStop { position: 0.0; color: Theme.accent }
                                            GradientStop { position: 1.0; color: "#facc15" }
                                        }
                                        Behavior on width { NumberAnimation { duration: 300 } }
                                    }
                                }
                                Text { text: monWin.diskUsedTotal; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.text }
                                Text { text: "󰔏 " + monWin.diskTempNum + "°"; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted }
                            }
                        }

                        // Bottom Full-Width Dual Smooth Curve Graph
                        Rectangle {
                            Layout.fillWidth: true; Layout.fillHeight: true
                            radius: 14; color: Theme.surfaceTranslucent

                            ColumnLayout {
                                anchors.fill: parent; anchors.margins: 12; spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "Live History"; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.text }
                                    Item { Layout.fillWidth: true }
                                    RowLayout {
                                        spacing: 10
                                        RowLayout {
                                            spacing: 4
                                            Rectangle { width: 10; height: 3; radius: 2; color: Theme.accent }
                                            Text { text: "CPU"; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted }
                                        }
                                        RowLayout {
                                            spacing: 4
                                            Rectangle { width: 10; height: 3; radius: 2; color: Theme.success }
                                            Text { text: "GPU"; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted }
                                        }
                                    }
                                }

                                Canvas {
                                    id: dualChart
                                    Layout.fillWidth: true; Layout.fillHeight: true
                                    antialiasing: true
                                    onPaint: {
                                        var ctx = getContext("2d");
                                        ctx.reset();
                                        if (width <= 0 || height <= 0) return;
                                        monWin.paintSmoothSeries(ctx, monWin.cpuHistory, width, height, Theme.accent);
                                        monWin.paintSmoothSeries(ctx, monWin.gpuHistory, width, height, Theme.success);
                                    }
                                }
                            }
                        }
                    }

                    // === PAGE 1: TASK MANAGER ===
                    ColumnLayout {
                        width: monPages.parent.width
                        height: monPages.parent.height
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "󰒓 Task Manager"; font.family: Theme.fontFamily; font.pixelSize: 12; font.bold: true; color: Theme.text }
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                implicitWidth: 118; implicitHeight: 22; radius: 7
                                color: ramFreeM.containsMouse && !monWin.ramFreeBusy ? Theme.accent2 : Theme.surfaceTranslucent
                                Text {
                                    anchors.centerIn: parent
                                    text: monWin.ramFreeBusy ? "Liberando…" : (monWin.ramFreedMiB >= 0 ? "✓ " + monWin.ramFreedMiB + " MiB" : "󰍛 Liberar RAM")
                                    font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true
                                    color: monWin.ramFreeBusy ? Theme.textMuted : (ramFreeM.containsMouse ? Theme.bg : Theme.accent2)
                                }
                                MouseArea {
                                    id: ramFreeM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    enabled: !monWin.ramFreeBusy
                                    onClicked: { monWin.ramFreeBusy = true; monWin.ramFreedMiB = -1; ramFreeProc.running = true; }
                                }
                            }
                            Repeater {
                                model: [ { id: "cpu", l: "CPU" }, { id: "mem", l: "RAM" } ]
                                delegate: Rectangle {
                                    required property var modelData
                                    implicitWidth: 44; implicitHeight: 22; radius: 7
                                    color: monWin.sortBy === modelData.id ? Theme.accent : Theme.surfaceTranslucent
                                    Text {
                                        anchors.centerIn: parent; text: modelData.l
                                        font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true
                                        color: monWin.sortBy === modelData.id ? Theme.bg : Theme.textMuted
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: { monWin.sortBy = modelData.id; psProc.running = true; }
                                    }
                                }
                            }
                        }

                        ListView {
                            Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 4
                            model: monWin.processes
                            delegate: Rectangle {
                                id: procRow
                                required property var modelData
                                readonly property string iconSrc: monWin.procIcon(modelData.name)
                                width: ListView.view.width; implicitHeight: 32; radius: 8
                                color: pRowM.containsMouse ? Theme.surfaceHover : Theme.surfaceTranslucent
                                MouseArea { id: pRowM; anchors.fill: parent; hoverEnabled: true }

                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8; spacing: 8
                                    Item {
                                        implicitWidth: 20; implicitHeight: 20
                                        IconImage {
                                            anchors.centerIn: parent
                                            implicitSize: 17
                                            source: procRow.iconSrc
                                            visible: procRow.iconSrc !== ""
                                        }
                                        Rectangle {
                                            visible: procRow.iconSrc === ""
                                            anchors.centerIn: parent
                                            width: 18; height: 18; radius: 5
                                            color: Theme.surfaceHover
                                            Text {
                                                anchors.centerIn: parent
                                                text: (modelData.name || "?").charAt(0).toUpperCase()
                                                font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.accent
                                            }
                                        }
                                    }
                                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.name; font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.text }
                                    Rectangle {
                                        visible: (modelData.count || 1) > 1
                                        implicitWidth: countTxt.implicitWidth + 10; implicitHeight: 18; radius: 9
                                        color: Theme.surfaceHover
                                        Text {
                                            id: countTxt
                                            anchors.centerIn: parent
                                            text: "×" + (modelData.count || 1)
                                            font.family: Theme.fontFamily; font.pixelSize: 9; font.bold: true; color: Theme.accent2
                                        }
                                    }
                                    Text { text: modelData.cpu + "%"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.accent; Layout.preferredWidth: 42; horizontalAlignment: Text.AlignRight }
                                    Text { text: modelData.ram + "M"; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.accent2; Layout.preferredWidth: 46; horizontalAlignment: Text.AlignRight }
                                    Rectangle {
                                        implicitWidth: 22; implicitHeight: 22; radius: 6
                                        color: killM.containsMouse ? Theme.danger : "transparent"
                                        Text { anchors.centerIn: parent; text: "✕"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: killM.containsMouse ? Theme.bg : Theme.textMuted }
                                        MouseArea {
                                            id: killM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: { Quickshell.execDetached(["kill", "-TERM", modelData.pid]); psProc.running = true; }
                                        }
                                    }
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
                        readonly property bool active: monWin.page === index
                        implicitWidth: active ? 22 : 7; implicitHeight: 7; radius: 4
                        color: active ? Theme.accent : Qt.rgba(Theme.textMuted.r, Theme.textMuted.g, Theme.textMuted.b, 0.45)
                        Behavior on implicitWidth { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        Behavior on color { ColorAnimation { duration: 180 } }
                        MouseArea {
                            anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor
                            onClicked: monWin.page = index
                        }
                    }
                }
            }
        }
    }
}
