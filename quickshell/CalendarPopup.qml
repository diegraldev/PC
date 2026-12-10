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

    // Real animated frame sets (XBMC weathericons, CC BY-SA 3.0; see assets/weather/NOTICE.txt)
    property int wxFrame: 0

    function wxInfo(code) {
        if (code === 0) return { f: "32", n: 9 };
        if (code === 1) return { f: "44", n: 48 };
        if (code === 2) return { f: "30", n: 35 };
        if (code === 3) return { f: "12", n: 18 };
        if (code === 45 || code === 48) return { f: "19", n: 1 };
        if (code >= 51 && code <= 55) return { f: "11", n: 11 };
        if ((code >= 71 && code <= 77) || (code >= 85 && code <= 86)) return { f: "14", n: 16 };
        if (code >= 95) return { f: "3", n: 15 };
        if (code >= 61) return { f: "10", n: 18 };
        return { f: "12", n: 18 };
    }

    Timer {
        interval: 90
        running: calWin.open
        repeat: true
        onTriggered: calWin.wxFrame++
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

            ColumnLayout {
                anchors.fill: parent; anchors.margins: 10; spacing: 3

                Text { text: "WEATHER"; font.family: Theme.fontFamily; font.pixelSize: 9; font.bold: true; color: Theme.textMuted; Layout.alignment: Qt.AlignHCenter }
                Text { text: "GUAYAQUIL"; font.family: Theme.fontFamily; font.pixelSize: 9; font.bold: true; color: Theme.textMuted; Layout.alignment: Qt.AlignHCenter }

                Image {
                    visible: calWin.wxState === "ready"
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 6
                    Layout.preferredWidth: 72; Layout.preferredHeight: 72
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    source: {
                        const info = calWin.wxInfo(calWin.wxCode);
                        const idx = (calWin.wxFrame % info.n) + 1;
                        return "file://" + Quickshell.env("HOME") + "/.config/quickshell/assets/weather/" + info.f + "/weather-" + info.f.padStart(2, "0") + "_" + String(idx).padStart(2, "0") + ".png";
                    }
                }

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
