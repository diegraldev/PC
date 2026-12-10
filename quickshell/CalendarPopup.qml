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
    property int navDir: 0

    // Two-finger horizontal trackpad swipe (DropPanel WheelHandler) and
    // chevron buttons share these; swipe left = next month, right = previous.
    onSwipeNext: goMonth(1)
    onSwipePrev: goMonth(-1)
    onOpenChanged: if (open) {
        const today = new Date();
        viewYear = today.getFullYear();
        viewMonth = today.getMonth();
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
}
