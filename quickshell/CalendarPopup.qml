import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

DropPanel {
    id: calWin

    panelWidth: 400
    panelHeight: 300
    alignCenter: true

    property int viewYear: new Date().getFullYear()
    property int viewMonth: new Date().getMonth()
    property int navDir: 0

    // Two-finger horizontal trackpad swipe moves the month (like chevrons).
    onSwipeNext: goMonth(1)
    onSwipePrev: goMonth(-1)
    onOpenChanged: if (open) {
        const today = new Date();
        viewYear = today.getFullYear();
        viewMonth = today.getMonth();
        fetchWeather();
    }

    function goMonth(dir) {
        navDir = dir;
        if (dir > 0) {
            if (viewMonth === 11) { viewMonth = 0; viewYear++; } else viewMonth++;
        } else {
            if (viewMonth === 0) { viewMonth = 11; viewYear--; } else viewMonth--;
        }
        calAnim.restart();
    }

    ParallelAnimation {
        id: calAnim
        NumberAnimation { target: calBody; property: "x"; from: calWin.navDir * 22; to: 0; duration: Theme.durationSpatialFast; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveSpatial }
        NumberAnimation { target: calBody; property: "opacity"; from: 0.3; to: 1.0; duration: Theme.durationEffects; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveEffects }
    }

    readonly property var monthNames: ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    readonly property var dayNames: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]

    function buildDays(year, month) {
        const first = new Date(year, month, 1);
        const startDay = (first.getDay() + 6) % 7;
        const daysInMonth = new Date(year, month + 1, 0).getDate();
        const today = new Date();
        const isCurrentMonth = (today.getFullYear() === year && today.getMonth() === month);
        const cells = [];
        for (let i = 0; i < startDay; i++) cells.push({ day: "", isToday: false });
        for (let d = 1; d <= daysInMonth; d++) {
            cells.push({ day: String(d), isToday: isCurrentMonth && today.getDate() === d });
        }
        return cells;
    }

    // ---- Weather (Open-Meteo, no API key; Guayaquil) ----
    property string wxState: "idle" // idle | loading | ready | error
    property real wxTemp: 0
    property int wxCode: -1
    property int wxHum: 0
    property real wxWind: 0
    property int wxMax: 0
    property int wxMin: 0

    function wxLabel(code) {
        if (code === 0) return "Clear";
        if (code === 1) return "Mostly clear";
        if (code === 2) return "Partly cloudy";
        if (code === 3) return "Cloudy";
        if (code === 45 || code === 48) return "Fog";
        if (code >= 51 && code <= 55) return "Drizzle";
        if (code >= 80 && code <= 82) return "Rain showers";
        if (code >= 61 && code <= 67) return "Rain";
        if (code >= 71 && code <= 77) return "Snow";
        if (code >= 85 && code <= 86) return "Snow showers";
        if (code >= 95) return "Thunderstorm";
        return "—";
    }

    // Animated weather backdrop (full-card scene, painted by condition)
    property int wxAnim: 0

    Timer {
        interval: 33
        running: calWin.open
        repeat: true
        onTriggered: calWin.wxAnim += 33
    }

    function wxCategory(code) {
        if (code === 0 || code === 1) return "clear";
        if (code === 2) return "partly";
        if (code >= 95) return "storm";
        if ((code >= 71 && code <= 77) || (code >= 85 && code <= 86)) return "snow";
        if ((code >= 51 && code <= 67) || (code >= 80 && code <= 82)) return "rain";
        if (code === 45 || code === 48) return "fog";
        return "cloudy";
    }

    function paintWxAnim(canvas) {
        var ctx = canvas.getContext("2d");
        var w = canvas.width, h = canvas.height;
        ctx.reset();
        if (w <= 0 || h <= 0 || calWin.wxState !== "ready") return;
        const cat = wxCategory(calWin.wxCode);
        const tt = calWin.wxAnim / 1000.0;

        ctx.fillStyle = (cat === "clear" || cat === "partly") ? "rgba(250,180,80,0.10)"
            : (cat === "rain" || cat === "storm") ? "rgba(80,130,220,0.12)"
            : cat === "snow" ? "rgba(220,230,255,0.10)" : "rgba(170,180,200,0.10)";
        ctx.fillRect(0, 0, w, h);

        function cloud(cx, cy, sc, alpha, dark) {
            ctx.fillStyle = dark ? "rgba(150,160,185," + alpha + ")" : "rgba(215,225,242," + alpha + ")";
            ctx.beginPath(); ctx.arc(cx, cy, 16 * sc, 0, Math.PI * 2); ctx.fill();
            ctx.beginPath(); ctx.arc(cx + 16 * sc, cy + 3 * sc, 12 * sc, 0, Math.PI * 2); ctx.fill();
            ctx.beginPath(); ctx.arc(cx - 15 * sc, cy + 4 * sc, 11 * sc, 0, Math.PI * 2); ctx.fill();
        }

        if (cat === "clear" || cat === "partly") {
            const cx = w * 0.70 + Math.sin(tt * 0.25) * 8;
            const cy = h * 0.16 + Math.cos(tt * 0.18) * 5;
            const pulse = 1 + Math.sin(tt * 0.9) * 0.08;
            const grad = ctx.createRadialGradient(cx, cy, 2, cx, cy, w * 0.6 * pulse);
            grad.addColorStop(0, "rgba(255,190,90,0.40)");
            grad.addColorStop(1, "rgba(255,190,90,0)");
            ctx.fillStyle = grad;
            ctx.fillRect(0, 0, w, h);
            ctx.beginPath();
            ctx.arc(cx, cy, 12 * pulse, 0, Math.PI * 2);
            ctx.fillStyle = "rgba(255,205,110,0.55)";
            ctx.fill();
        }

        if (cat === "fog") {
            for (let i = 0; i < 5; i++) {
                const speed = 6 + i * 2;
                const span = w + 160;
                const x = ((i * 71 + tt * speed) % span) - 80;
                const y = h * (0.18 + i * 0.17);
                ctx.fillStyle = "rgba(200,210,225,0.13)";
                ctx.beginPath(); ctx.arc(x, y, 34, 0, Math.PI * 2); ctx.fill();
                ctx.beginPath(); ctx.arc(x + 28, y + 5, 24, 0, Math.PI * 2); ctx.fill();
            }
        } else if (cat !== "clear") {
            const dark = cat === "storm";
            for (let i = 0; i < 5; i++) {
                const speed = 9 + i * 3.5;
                const span = w + 150;
                const x = ((i * 83 + tt * speed) % span) - 75;
                const y = h * (0.14 + i * 0.17);
                cloud(x, y, 0.9 + (i % 3) * 0.25, dark ? 0.26 : 0.18, dark);
            }
        }

        if (cat === "rain" || cat === "storm") {
            ctx.strokeStyle = "rgba(160,200,255,0.32)";
            ctx.lineWidth = 1.4;
            for (let i = 0; i < 34; i++) {
                const x = (i * 37) % Math.max(1, w - 16) + 4;
                const y = ((i * 53 + tt * 200) % (h + 24)) - 12;
                ctx.beginPath();
                ctx.moveTo(x, y);
                ctx.lineTo(x - 3, y + 13);
                ctx.stroke();
            }
        }

        if (cat === "snow") {
            ctx.fillStyle = "rgba(255,255,255,0.5)";
            for (let i = 0; i < 30; i++) {
                const x = ((i * 41) % Math.max(1, w - 6)) + 3 + Math.sin(tt * 0.8 + i) * 3;
                const y = ((i * 67 + tt * 30) % (h + 8)) - 4;
                ctx.beginPath();
                ctx.arc(x, y, 1.6, 0, Math.PI * 2);
                ctx.fill();
            }
        }

        if (cat === "storm") {
            const phase = tt % 7;
            if (phase < 0.14) {
                ctx.fillStyle = "rgba(255,255,255,0.10)";
                ctx.fillRect(0, 0, w, h);
                const lx = w * (0.45 + 0.12 * Math.sin(tt * 0.7));
                ctx.strokeStyle = "rgba(255,240,170,0.7)";
                ctx.lineWidth = 1.8;
                ctx.beginPath();
                ctx.moveTo(lx, h * 0.10);
                ctx.lineTo(lx - w * 0.08, h * 0.24);
                ctx.lineTo(lx + w * 0.03, h * 0.24);
                ctx.lineTo(lx - w * 0.06, h * 0.40);
                ctx.stroke();
            }
        }
    }

    function fetchWeather() {
        if (weatherProc.running) return;
        wxState = "loading";
        weatherProc.running = true;
    }

    Process {
        id: weatherProc
        command: ["curl", "-s", "-m", "10",
            "https://api.open-meteo.com/v1/forecast?latitude=-2.17&longitude=-79.90&current=temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m&daily=temperature_2m_max,temperature_2m_min&timezone=America%2FGuayaquil&forecast_days=1"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    const c = d.current || {};
                    calWin.wxTemp = Number(c.temperature_2m) || 0;
                    calWin.wxCode = Number(c.weather_code);
                    calWin.wxHum = Math.round(Number(c.relative_humidity_2m) || 0);
                    calWin.wxWind = Math.round(Number(c.wind_speed_10m) || 0);
                    const dd = d.daily || {};
                    calWin.wxMax = Math.round(Number((dd.temperature_2m_max || [0])[0]) || 0);
                    calWin.wxMin = Math.round(Number((dd.temperature_2m_min || [0])[0]) || 0);
                    calWin.wxState = c.temperature_2m !== undefined ? "ready" : "error";
                } catch (e) {
                    calWin.wxState = "error";
                }
            }
        }
        onExited: code => {
            if (code !== 0 && calWin.wxState === "loading") calWin.wxState = "error";
        }
    }

    Timer {
        interval: 3600000
        running: calWin.open
        repeat: true
        onTriggered: calWin.fetchWeather()
    }

    RowLayout {
        anchors.fill: parent
        spacing: 12

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            RowLayout {
                Layout.fillWidth: true

                Rectangle {
                    implicitWidth: 26; implicitHeight: 26; radius: 8
                    color: prevM.containsMouse ? Theme.surfaceHover : Theme.surfaceTranslucent
                    Text { anchors.centerIn: parent; text: "‹"; color: Theme.text; font.pixelSize: 16; font.family: Theme.fontFamily }
                    MouseArea {
                        id: prevM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: calWin.goMonth(-1)
                    }
                }

                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: calWin.monthNames[calWin.viewMonth] + " " + calWin.viewYear
                    font.family: Theme.fontFamily; font.pixelSize: 13; font.bold: true; color: Theme.text
                }

                Rectangle {
                    implicitWidth: 26; implicitHeight: 26; radius: 8
                    color: nextM.containsMouse ? Theme.surfaceHover : Theme.surfaceTranslucent
                    Text { anchors.centerIn: parent; text: "›"; color: Theme.text; font.pixelSize: 16; font.family: Theme.fontFamily }
                    MouseArea {
                        id: nextM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: calWin.goMonth(1)
                    }
                }
            }

            Item {
                id: calBody
                Layout.fillWidth: true; Layout.fillHeight: true

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 10

                    GridLayout {
                        Layout.fillWidth: true; columns: 7; columnSpacing: 4
                        Repeater {
                            model: calWin.dayNames
                            delegate: Text {
                                required property string modelData
                                Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter
                                text: modelData; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.textMuted
                            }
                        }
                    }

                    GridLayout {
                        Layout.fillWidth: true; Layout.fillHeight: true; columns: 7; rowSpacing: 4; columnSpacing: 4
                        Repeater {
                            model: calWin.buildDays(calWin.viewYear, calWin.viewMonth)
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true; implicitHeight: 28; radius: 8
                                color: modelData.isToday ? Theme.accent : "transparent"
                                Text {
                                    anchors.centerIn: parent; text: modelData.day
                                    font.family: Theme.fontFamily; font.pixelSize: 12; font.bold: modelData.isToday
                                    color: modelData.isToday ? Theme.bg : Theme.text
                                }
                            }
                        }
                    }
                }
            }
        }

        // Vertical weather card (right), condition backdrop painted behind text.
        Rectangle {
            Layout.preferredWidth: 118
            Layout.fillHeight: true
            radius: 14
            color: Theme.surfaceTranslucent
            clip: true

            Canvas {
                id: wxBg
                anchors.fill: parent
                antialiasing: true
                onPaint: calWin.paintWxAnim(wxBg)
                Connections {
                    target: calWin
                    function onWxAnimChanged() { wxBg.requestPaint(); }
                    function onWxCodeChanged() { wxBg.requestPaint(); }
                    function onWxStateChanged() { wxBg.requestPaint(); }
                }
            }

            ColumnLayout {
                anchors.fill: parent; anchors.margins: 10; spacing: 3

                Text { text: "WEATHER"; font.family: Theme.fontFamily; font.pixelSize: 9; font.bold: true; color: Theme.textMuted; Layout.alignment: Qt.AlignHCenter }
                Text { text: "GUAYAQUIL"; font.family: Theme.fontFamily; font.pixelSize: 9; font.bold: true; color: Theme.textMuted; Layout.alignment: Qt.AlignHCenter }


                Text {
                    text: calWin.wxState === "ready" ? (Math.round(calWin.wxTemp) + "°") : "—"
                    font.family: "Geist Mono"; font.pixelSize: 28; font.bold: true; color: Theme.text
                    Layout.alignment: Qt.AlignHCenter
                }

                Text {
                    text: calWin.wxState === "loading" ? "Loading…" : (calWin.wxState === "ready" ? calWin.wxLabel(calWin.wxCode) : "No connection")
                    font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.text
                    Layout.alignment: Qt.AlignHCenter
                    horizontalAlignment: Text.AlignHCenter
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                }

                Text {
                    visible: calWin.wxState === "ready"
                    text: calWin.wxMin + "° / " + calWin.wxMax + "°"
                    font.family: "Geist Mono"; font.pixelSize: 11; color: Theme.textMuted
                    Layout.alignment: Qt.AlignHCenter
                }

                Item { Layout.fillHeight: true }

                Text {
                    visible: calWin.wxState === "ready"
                    text: "Humidity " + calWin.wxHum + "%"
                    font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted
                    Layout.alignment: Qt.AlignHCenter
                }
                Text {
                    visible: calWin.wxState === "ready"
                    text: "Wind " + calWin.wxWind + " km/h"
                    font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted
                    Layout.alignment: Qt.AlignHCenter
                    Layout.bottomMargin: 4
                }
            }
        }
    }
}
