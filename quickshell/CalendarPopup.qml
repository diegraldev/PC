import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

DropPanel {
    id: calWin

    panelWidth: 300
    panelHeight: 384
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
        todayTick = new Date();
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

    // ---- Pomodoro (sigue corriendo con el panel cerrado; avisa al terminar) ----
    readonly property int pomoTotal: 1500
    property int pomoLeftSec: pomoTotal
    property bool pomoRunning: false
    property real pomoEndsAt: 0

    function fmtPomo(sec) {
        const m = Math.floor(sec / 60);
        const s = sec % 60;
        return m + ":" + String(s).padStart(2, "0");
    }

    function pomoToggle() {
        if (pomoRunning) {
            pomoRunning = false;
        } else {
            if (pomoLeftSec <= 0) pomoLeftSec = pomoTotal;
            pomoEndsAt = Date.now() + pomoLeftSec * 1000;
            pomoRunning = true;
        }
    }

    Timer {
        interval: 1000
        running: calWin.pomoRunning
        repeat: true
        onTriggered: {
            calWin.pomoLeftSec = Math.max(0, Math.round((calWin.pomoEndsAt - Date.now()) / 1000));
            if (calWin.pomoLeftSec <= 0) {
                calWin.pomoRunning = false;
                Quickshell.execDetached(["bash", "-c",
                    "pw-play /usr/share/sounds/freedesktop/stereo/message.oga >/dev/null 2>&1 & " +
                    "notify-send -a Pomodoro 'Tiempo cumplido' 'Tómate una pausa' >/dev/null 2>&1 || true"]);
            }
        }
    }

    // ---- Hoy: frase del día, cuenta al finde y progreso del mes ----
    property var todayTick: new Date()

    Timer {
        interval: 60000
        running: calWin.open
        repeat: true
        onTriggered: calWin.todayTick = new Date()
    }

    readonly property var quotes: [
        "La mejor manera de predecir el futuro es crearlo.",
        "Hecho es mejor que perfecto.",
        "Un día a la vez, un commit a la vez.",
        "La disciplina es el puente entre las metas y los logros.",
        "La constancia vence al talento cuando el talento no trabaja.",
        "Primero lo difícil, después lo demás.",
        "El código que no existe no tiene bugs.",
        "Pequeños avances todos los días suman.",
        "No cuentes los días, haz que los días cuenten.",
        "La práctica convierte lo imposible en rutina.",
        "Menos interrupciones, más terminado.",
        "Si funciona y se entiende, está bien hecho.",
        "El descanso también es parte del progreso.",
        "Hoy es un buen día para cerrar ese PR."
    ]

    function dayOfYear(d) {
        const start = new Date(d.getFullYear(), 0, 0);
        return Math.floor((d - start) / 86400000);
    }

    function quoteOfDay() {
        return quotes[dayOfYear(todayTick) % quotes.length];
    }

    function weekendIn() {
        const dow = todayTick.getDay(); // 0 dom ... 6 sáb
        if (dow === 0) return "Domingo: recarga total";
        if (dow === 6) return "¡Es sábado!";
        const diff = 6 - dow;
        return "Finde en " + diff + (diff === 1 ? " día" : " días");
    }

    function monthProgress() {
        const total = new Date(todayTick.getFullYear(), todayTick.getMonth() + 1, 0).getDate();
        return { day: todayTick.getDate(), total: total, pct: Math.round(todayTick.getDate() / total * 100) };
    }

    function monthPct() {
        return monthProgress().pct / 100;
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

                // === PAGE 1: CLIMA + POMODORO + HOY ===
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
                                        text: calWin.wxMin + "° / " + calWin.wxMax + "° · Humedad " + calWin.wxHum + "% · Viento " + calWin.wxWind + " km/h"
                                        font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: pomoCol.implicitHeight + 20
                        radius: 14; color: Theme.surfaceTranslucent

                        ColumnLayout {
                            id: pomoCol
                            anchors.fill: parent; anchors.margins: 10; spacing: 4

                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                ColumnLayout {
                                    spacing: 0
                                    Text { text: "POMODORO · 25 MIN"; font.family: Theme.fontFamily; font.pixelSize: 9; font.bold: true; color: Theme.textMuted }
                                    Text { text: calWin.fmtPomo(calWin.pomoLeftSec); font.family: "Geist Mono"; font.pixelSize: 18; font.bold: true; color: calWin.pomoRunning ? Theme.accent : Theme.text }
                                }
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    implicitWidth: 64; implicitHeight: 24; radius: 8
                                    color: pomoBtnM.containsMouse ? Theme.surfaceHover : Theme.surfaceTranslucent
                                    Text {
                                        anchors.centerIn: parent
                                        text: calWin.pomoRunning ? "PAUSA" : "INICIAR"
                                        font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.accent
                                    }
                                    MouseArea {
                                        id: pomoBtnM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: calWin.pomoToggle()
                                    }
                                }
                                Rectangle {
                                    implicitWidth: 24; implicitHeight: 24; radius: 8
                                    color: pomoResetM.containsMouse ? Theme.surfaceHover : Theme.surfaceTranslucent
                                    Text { anchors.centerIn: parent; text: "↺"; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.textMuted }
                                    MouseArea {
                                        id: pomoResetM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: { calWin.pomoRunning = false; calWin.pomoLeftSec = calWin.pomoTotal; }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true; height: 5; radius: 3; color: Theme.bgTranslucent
                                Rectangle {
                                    height: parent.height; radius: 3
                                    width: parent.width * Math.min(1, Math.max(0, 1 - calWin.pomoLeftSec / calWin.pomoTotal))
                                    color: calWin.pomoRunning ? Theme.accent : Theme.accent2
                                    Behavior on width { NumberAnimation { duration: 300 } }
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: hoyCol.implicitHeight + 20
                        radius: 14; color: Theme.surfaceTranslucent

                        ColumnLayout {
                            id: hoyCol
                            anchors.fill: parent; anchors.margins: 10; spacing: 4

                            Text { text: "HOY"; font.family: Theme.fontFamily; font.pixelSize: 9; font.bold: true; color: Theme.textMuted }

                            Text {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                text: { calWin.todayTick; return "“" + calWin.quoteOfDay() + "”"; }
                                font.family: Theme.fontFamily; font.pixelSize: 12; font.italic: true; color: Theme.text
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                Text {
                                    text: { calWin.todayTick; return calWin.weekendIn(); }
                                    font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.accent
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: { calWin.todayTick; const p = calWin.monthProgress(); return "Día " + p.day + " de " + p.total + " · " + p.pct + "%"; }
                                    font.family: "Geist Mono"; font.pixelSize: 10; color: Theme.textMuted
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true; height: 5; radius: 3; color: Theme.bgTranslucent
                                Rectangle {
                                    height: parent.height; radius: 3
                                    width: parent.width * Math.min(1, Math.max(0, calWin.monthPct()))
                                    color: Theme.accent2
                                    Behavior on width { NumberAnimation { duration: 300 } }
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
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
