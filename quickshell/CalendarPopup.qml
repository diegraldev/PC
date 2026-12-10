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

    readonly property var wxSpeeds: [16, 16, 16, 12, 15, 15]
    readonly property var wxPhases: [0.0, 0.333, 0.666, 0.5, 0.1, 0.62]
    readonly property var wxScales: [0.95, 0.72, 0.85, 0.78, 0.66, 0.80]
    readonly property var wxYFracs: [0.12, 0.38, 0.62, 0.50, 0.0, 0.0]

    function wxSlug() {
        const c = wxCategory(wxCode);
        if (c === "clear") return wxCode === 1 ? "mostly-clear-day" : "clear-day";
        if (c === "partly") return "partly-cloudy-day";
        if (c === "fog") return "fog-day";
        if (c === "rain") return "rain";
        if (c === "snow") return "snow";
        if (c === "storm") return "thunderstorms-day-rain";
        return "cloudy";
    }

    Timer {
        interval: 33
        running: calWin.open
        repeat: true
        onTriggered: calWin.wxAnim += 33
    }

    // Per-instance trajectories: i0 L->R with bob, i1 R->L diagonal,
    // i2 drops from the top with sway, i3 faster L->R. Phases/speeds are
    // deliberately unrelated so the copies never move in formation.
    function wxTrajX(i, pw) {
        const span = pw + 130;
        const tt = wxAnim / 1000;
        if (i === 3) return pw - (((wxPhases[i] * span + tt * 12) % span) - 90);
        if (i === 4) return pw * 0.30 + Math.sin(tt * 0.9 + 3.4) * 20;
        if (i === 5) return pw * 0.68 + Math.sin(tt * 0.7 + 1.0) * 20;
        return ((wxPhases[i] * span + tt * 16) % span) - 90;
    }

    function wxTrajY(i, ph, hh) {
        const tt = wxAnim / 1000;
        if (i === 4) {
            const span = ph + 130;
            return ((wxPhases[i] * span + tt * 15) % span) - 90;
        }
        if (i === 5) {
            const span = ph + 130;
            const inner = ((wxPhases[i] * span + tt * 15) % span) - 90;
            return ph - inner;
        }
        if (i === 3) return ph * 0.50 - hh / 2 + Math.sin(tt * 1.3 + 2.0) * 14;
        const bob = i === 0 ? Math.sin(tt * 0.8) * 7 : i === 1 ? Math.sin(tt * 0.7 + 1.3) * 9 : Math.sin(tt * 0.9 + 2.6) * 7;
        return ph * wxYFracs[i] - hh / 2 + bob;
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

            Repeater {
                model: 6
                delegate: AnimatedImage {
                    required property int index
                    width: 104 * calWin.wxScales[index]
                    height: width
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    opacity: 0.55
                    playing: calWin.open
                    loops: Animation.Infinite
                    source: "file://" + Quickshell.env("HOME") + "/.config/quickshell/assets/weather-icons/themed/" + calWin.wxSlug() + ".gif"
                    x: calWin.wxTrajX(index, parent.width)
                    y: calWin.wxTrajY(index, parent.height, height)
                }
            }

            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.12) }
                    GradientStop { position: 0.55; color: Qt.rgba(0, 0, 0, 0.22) }
                    GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.45) }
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
