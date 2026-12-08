import QtQuick
import QtQuick.Layouts
import Quickshell

DropPanel {
    id: calWin

    panelWidth: 276
    panelHeight: 286
    alignCenter: true

    property int viewYear: new Date().getFullYear()
    property int viewMonth: new Date().getMonth()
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

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        RowLayout {
            Layout.fillWidth: true

            Rectangle {
                implicitWidth: 26; implicitHeight: 26; radius: 8
                color: prevM.containsMouse ? Theme.surfaceHover : Theme.surfaceTranslucent
                Text { anchors.centerIn: parent; text: "‹"; color: Theme.text; font.pixelSize: 16; font.family: Theme.fontFamily }
                MouseArea {
                    id: prevM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (calWin.viewMonth === 0) { calWin.viewMonth = 11; calWin.viewYear--; }
                        else calWin.viewMonth--;
                    }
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
                    onClicked: {
                        if (calWin.viewMonth === 11) { calWin.viewMonth = 0; calWin.viewYear++; }
                        else calWin.viewMonth++;
                    }
                }
            }
        }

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
