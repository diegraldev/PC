import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

DropPanel {
    id: calWin

    panelWidth: 300
    panelHeight: 360
    alignCenter: true

    property int viewYear: new Date().getFullYear()
    property int viewMonth: new Date().getMonth()
    property int navDir: 0
    property int page: 0 // 0: Calendario, 1: Clima + Hoy

    // Two-finger horizontal trackpad swipe switches pages (like MonitorPanel);
    // month navigation stays on the chevrons.
    onSwipeNext: page = Math.min(1, page + 1)
    onSwipePrev: page = Math.max(0, page - 1)
    onOpenChanged: if (open) {
        const today = new Date();
        viewYear = today.getFullYear();
        viewMonth = today.getMonth();
        page = 0;
        fetchWeather();
        ramProc.running = true;
        volProc.running = true;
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
    readonly property var dayShort: ["Dom", "Lun", "Mar", "Mié", "Jue", "Vie", "Sáb"]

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
    property var wxDaily: []

    function wxLabel(code) {
        if (code === 0) return "Despejado";
        if (code === 1) return "Mayormente despejado";
        if (code === 2) return "Parcialmente nublado";
        if (code === 3) return "Nublado";
        if (code === 45 || code === 48) return "Niebla";
        if (code >= 51 && code <= 55) return "Llovizna";
        if (code >= 80 && code <= 82) return "Chubascos";
        if (code >= 61 && code <= 67) return "Lluvia";
        if (code >= 71 && code <= 77) return "Nieve";
        if (code >= 85 && code <= 86) return "Nieve";
        if (code >= 95) return "Tormenta";
        return "—";
    }

    function wxGlyph(code) {
        if (code === 0) return "☀";
        if (code === 1 || code === 2) return "⛅";
        if (code === 3) return "☁";
        if (code === 45 || code === 48) return "🌫";
        if (code >= 71 && code <= 77) return "❄";
        if (code >= 85 && code <= 86) return "❄";
        if (code >= 95) return "⛈";
        if (code >= 51) return "🌧";
        return "☁";
    }

    function dayShortOf(dateStr) {
        const p = String(dateStr || "").split("-");
        if (p.length !== 3) return "";
        return dayShort[new Date(parseInt(p[0]), parseInt(p[1]) - 1, parseInt(p[2])).getDay()];
    }

    function fetchWeather() {
        if (weatherProc.running) return;
        wxState = "loading";
        weatherProc.running = true;
    }

    Process {
        id: weatherProc
        command: ["curl", "-s", "-m", "10",
            "https://api.open-meteo.com/v1/forecast?latitude=-2.17&longitude=-79.90&current=temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=America%2FGuayaquil&forecast_days=5"]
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
                    const out = [];
                    const days = dd.time || [];
                    for (let i = 0; i < days.length; i++) {
                        out.push({
                            day: calWin.dayShortOf(days[i]),
                            code: Number((dd.weather_code || [])[i]),
                            max: Math.round(Number((dd.temperature_2m_max || [])[i])),
                            min: Math.round(Number((dd.temperature_2m_min || [])[i]))
                        });
                    }
                    calWin.wxDaily = out;
                    calWin.wxState = out.length ? "ready" : "error";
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

    Timer {
        interval: 30000
        running: calWin.open && calWin.page === 1
        repeat: true
        onTriggered: { ramProc.running = true; volProc.running = true; }
    }

    // ---- Hoy stats ----
    readonly property var bat: UPower.displayDevice
    readonly property int batPct: bat && bat.ready ? Math.round(bat.percentage * 100) : 100
    readonly property bool batCharging: bat && bat.ready && (bat.state === UPowerDeviceState.Charging || bat.state === UPowerDeviceState.FullyCharged)

    property int ramPct: 0
    property int volPct: 0
    property bool volMuted: false

    Process {
        id: ramProc
        command: ["bash", "-c", "awk '/MemTotal/{t=$2} /MemAvailable/{a=$2} END{if(t>0) printf \"%d\", (t-a)*100/t; else print 0}' /proc/meminfo"]
        stdout: SplitParser {
            onRead: line => {
                const v = parseInt(line.trim());
                if (!isNaN(v)) calWin.ramPct = v;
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
                    calWin.volPct = Math.round(parseFloat(m[1]) * 100);
                    calWin.volMuted = line.indexOf("MUTED") !== -1;
                }
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            Row {
                id: calPages
                height: parent.height
                x: -calWin.page * parent.width
                Behavior on x { NumberAnimation { duration: Theme.durationSpatial; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveSpatial } }

                // === PAGE 0: CALENDAR ===
                ColumnLayout {
                    width: calPages.parent.width
                    height: calPages.parent.height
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

                // === PAGE 1: CLIMA + HOY ===
                ColumnLayout {
                    width: calPages.parent.width
                    height: calPages.parent.height
                    spacing: 10

                    Text { text: "CLIMA · GUAYAQUIL"; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.accent }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: wxCol.implicitHeight + 20
                        radius: 14; color: Theme.surfaceTranslucent

                        ColumnLayout {
                            id: wxCol
                            anchors.fill: parent; anchors.margins: 10; spacing: 2

                            RowLayout {
                                Layout.fillWidth: true; spacing: 10
                                Text {
                                    text: calWin.wxState === "ready" ? (Math.round(calWin.wxTemp) + "°") : "—"
                                    font.family: Theme.fontFamily; font.pixelSize: 32; font.bold: true; color: Theme.text
                                }
                                Text {
                                    visible: calWin.wxState === "ready"
                                    text: calWin.wxGlyph(calWin.wxCode)
                                    font.pixelSize: 24; color: Theme.accent2
                                }
                                ColumnLayout {
                                    spacing: 0
                                    Text {
                                        text: calWin.wxState === "loading" ? "Cargando…" : (calWin.wxState === "ready" ? calWin.wxLabel(calWin.wxCode) : "Sin conexión")
                                        font.family: Theme.fontFamily; font.pixelSize: 13; font.bold: true; color: Theme.text
                                    }
                                    Text {
                                        visible: calWin.wxState === "ready"
                                        text: "Humedad " + calWin.wxHum + "% · Viento " + calWin.wxWind + " km/h"
                                        font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted
                                    }
                                }
                            }
                        }
                    }

                    Repeater {
                        model: calWin.wxDaily
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true; spacing: 8
                            Text { text: modelData.day; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.text; Layout.preferredWidth: 38 }
                            Text { text: calWin.wxGlyph(modelData.code); font.pixelSize: 13; color: Theme.accent2; Layout.preferredWidth: 20; horizontalAlignment: Text.AlignHCenter }
                            Text { Layout.fillWidth: true; elide: Text.ElideRight; text: calWin.wxLabel(modelData.code); font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.textMuted }
                            Text { text: modelData.min + "°"; font.family: "Geist Mono"; font.pixelSize: 11; color: Theme.textMuted }
                            Text { text: modelData.max + "°"; font.family: "Geist Mono"; font.pixelSize: 11; font.bold: true; color: Theme.accent; Layout.preferredWidth: 34; horizontalAlignment: Text.AlignRight }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 52
                        radius: 14; color: Theme.surfaceTranslucent

                        RowLayout {
                            anchors.fill: parent; anchors.margins: 10; spacing: 10
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text { text: "BATERÍA"; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted }
                                Text { text: calWin.batPct + "%" + (calWin.batCharging ? " ⚡" : ""); font.family: "Geist Mono"; font.pixelSize: 15; font.bold: true; color: Theme.text }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text { text: "RAM"; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted }
                                Text { text: calWin.ramPct + "%"; font.family: "Geist Mono"; font.pixelSize: 15; font.bold: true; color: Theme.text }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text { text: "VOLUMEN"; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted }
                                Text { text: calWin.volMuted ? "MUTE" : (calWin.volPct + "%"); font.family: "Geist Mono"; font.pixelSize: 15; font.bold: true; color: calWin.volMuted ? Theme.danger : Theme.text }
                            }
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 8

            Repeater {
                model: 2
                delegate: Rectangle {
                    required property int index
                    readonly property bool active: calWin.page === index
                    implicitWidth: active ? 22 : 7; implicitHeight: 7; radius: 4
                    color: active ? Theme.accent : Qt.rgba(Theme.textMuted.r, Theme.textMuted.g, Theme.textMuted.b, 0.45)
                    Behavior on implicitWidth { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 180 } }
                    MouseArea {
                        anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor
                        onClicked: calWin.page = index
                    }
                }
            }
        }
    }
}
