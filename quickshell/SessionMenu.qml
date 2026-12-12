import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: sessWin

    property bool open: false
    property bool _shown: false
    visible: _shown

    Timer { id: sessCloseT; interval: Theme.durationSpatial + 30; onTriggered: sessWin._shown = false }
    onOpenChanged: {
        if (open) { sessCloseT.stop(); _shown = true; }
        else sessCloseT.restart();
    }

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-glass"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    color: "transparent"

    // Scrim as a fading rect (not the window color) so it can join the
    // close animation instead of cutting out when the window unmaps.
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.45)
        opacity: sessWin.open ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: Theme.durationEffects; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveEffects } }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: sessWin.open = false
    }

    Item {
        focus: sessWin.open
        Keys.onEscapePressed: sessWin.open = false
    }

    Rectangle {
        anchors.centerIn: parent
        width: 470
        height: 150
        radius: 20
        color: Theme.bgTranslucent
        border.width: 1.5
        border.color: Theme.borderTranslucent

        opacity: sessWin.open ? 1.0 : 0.0
        scale: sessWin.open ? 1.0 : 0.94
        Behavior on opacity { NumberAnimation { duration: Theme.durationEffects; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveEffects } }
        Behavior on scale { NumberAnimation { duration: Theme.durationSpatial; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveSpatial } }

        MouseArea { anchors.fill: parent }

        RowLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 12

            Repeater {
                model: [
                    { icon: "󰌾", label: "Lock", cmd: ["hyprlock"], danger: false },
                    { icon: "󰤄", label: "Suspend", cmd: ["systemctl", "suspend"], danger: false },
                    { icon: "󰍃", label: "Logout", cmd: ["niri", "msg", "action", "quit", "--skip-confirmation"], danger: false },
                    { icon: "󰜉", label: "Reboot", cmd: ["systemctl", "reboot"], danger: false },
                    { icon: "󰐥", label: "Poweroff", cmd: ["systemctl", "poweroff"], danger: true }
                ]
                delegate: Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 14
                    color: btnM.containsMouse ? (modelData.danger ? Theme.danger : Theme.accent) : Theme.surfaceTranslucent
                    border.width: 1
                    border.color: btnM.containsMouse ? "transparent" : Theme.borderTranslucent

                    Behavior on color { ColorAnimation { duration: 140 } }

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 6

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: modelData.icon
                            font.family: Theme.fontFamily
                            font.pixelSize: 24
                            color: btnM.containsMouse ? Theme.bg : (modelData.danger ? Theme.danger : Theme.text)
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: modelData.label
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.bold: true
                            color: btnM.containsMouse ? Theme.bg : Theme.textMuted
                        }
                    }

                    MouseArea {
                        id: btnM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            sessWin.open = false;
                            Quickshell.execDetached(modelData.cmd);
                        }
                    }
                }
            }
        }
    }
}
