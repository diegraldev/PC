import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

DropPanel {
    id: batWin

    panelWidth: 320
    panelHeight: 290
    alignLeft: true
    leftOffset: 10

    onSwipeNext: page = Math.min(1, page + 1)
    onSwipePrev: page = Math.max(0, page - 1)

    property int page: 0 // 0: Battery, 1: Performance / MSI-EC
    property bool msiEcPresent: false
    property string msiShiftMode: "comfort"
    property string msiFanMode: "auto"
    property bool msiCoolerBoost: false
    property int chargeLimit: 100
    property string batHealth: "--%"

    readonly property var bat: UPower.displayDevice
    readonly property int batPct: bat && bat.ready ? Math.round(bat.percentage * 100) : 100
    readonly property real batRate: bat && bat.ready ? Math.abs(bat.changeRate) : 0
    readonly property bool batCharging: bat && bat.ready && (bat.state === UPowerDeviceState.Charging || bat.state === UPowerDeviceState.FullyCharged)

    onOpenChanged: if (open) infoProc.running = true

    Process {
        id: infoProc
        command: ["bash", "-c",
            "h='--%'; " +
            "if [ -r /sys/class/power_supply/BAT1/charge_full ] && [ -r /sys/class/power_supply/BAT1/charge_full_design ]; then " +
            "  ef=$(cat /sys/class/power_supply/BAT1/charge_full); ed=$(cat /sys/class/power_supply/BAT1/charge_full_design); " +
            "  [ $ed -gt 0 ] && h=\"$((ef*100/ed))%\"; " +
            "fi; " +
            "if [ -d /sys/devices/platform/msi-ec ]; then " +
            "  m=1; sm=$(cat /sys/devices/platform/msi-ec/shift_mode 2>/dev/null || echo comfort); " +
            "  fm=$(cat /sys/devices/platform/msi-ec/fan_mode 2>/dev/null || echo auto); " +
            "  cb=$(cat /sys/devices/platform/msi-ec/cooler_boost 2>/dev/null || echo off); " +
            "else m=0; sm=off; fm=off; cb=off; fi; " +
            "cl=$(cat /sys/class/power_supply/BAT1/charge_control_end_threshold 2>/dev/null || echo 100); " +
            "printf '%s|%s|%s|%s|%s|%s\\n' \"$h\" \"$m\" \"$sm\" \"$fm\" \"$cb\" \"$cl\""
        ]
        stdout: SplitParser {
            onRead: line => {
                const p = line.trim().split("|");
                if (p.length >= 6) {
                    batWin.batHealth = p[0];
                    batWin.msiEcPresent = (p[1] === "1");
                    batWin.msiShiftMode = p[2];
                    batWin.msiFanMode = p[3];
                    batWin.msiCoolerBoost = (p[4] === "on");
                    batWin.chargeLimit = parseInt(p[5]) || 100;
                }
            }
        }
    }

    Item {
        anchors.fill: parent

        ColumnLayout {
            anchors.fill: parent
            spacing: 10

            Item {
                Layout.fillWidth: true; Layout.fillHeight: true; clip: true

                Row {
                    id: pagesRow
                    height: parent.height
                    x: -batWin.page * parent.width
                    Behavior on x { NumberAnimation { duration: Theme.durationSpatial; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveSpatial } }

                    // PAGE 0: BATTERY
                    ColumnLayout {
                        width: pagesRow.parent.width; height: pagesRow.parent.height; spacing: 10

                        Rectangle {
                            Layout.fillWidth: true; implicitHeight: 96; radius: 14; color: Theme.surfaceTranslucent
                            RowLayout {
                                anchors.fill: parent; anchors.margins: 16; spacing: 14
                                Text {
                                    text: batWin.batPct + "%"
                                    font.family: Theme.fontFamily; font.pixelSize: 34; font.bold: true
                                    color: batWin.batCharging ? Theme.success : Theme.accent
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 3
                                    Text { text: batWin.batCharging ? "Charging / Plugged in" : "On Battery"; font.family: Theme.fontFamily; font.pixelSize: 12; font.bold: true; color: Theme.text }
                                    Text { text: "Power: " + batWin.batRate.toFixed(1) + " W"; font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.textMuted }
                                    Text { text: "Health: " + batWin.batHealth; font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.textMuted }
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true; height: 8; radius: 4; color: Theme.surfaceTranslucent
                            Rectangle {
                                width: parent.width * Math.min(1, batWin.batPct / 100); height: parent.height; radius: 4
                                color: batWin.batCharging ? Theme.success : Theme.accent
                                Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                            }
                        }

                        Item { Layout.fillHeight: true }
                    }

                    // PAGE 1: MSI-EC
                    ColumnLayout {
                        width: pagesRow.parent.width; height: pagesRow.parent.height; spacing: 10

                        Rectangle {
                            Layout.fillWidth: true; Layout.fillHeight: true; radius: 14; color: Theme.surfaceTranslucent
                            ColumnLayout {
                                anchors.fill: parent; anchors.margins: 14; spacing: 10
                                Text { text: "󰈐 Performance & Fans"; font.family: Theme.fontFamily; font.pixelSize: 12; font.bold: true; color: Theme.text }
                                Text {
                                    visible: !batWin.msiEcPresent; Layout.fillWidth: true; wrapMode: Text.WordWrap
                                    text: "Ready for msi-ec. Once installed, switch between Eco / Comfort / Sport / Turbo and fan profiles here."
                                    font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.textMuted
                                }
                                GridLayout {
                                    visible: batWin.msiEcPresent; Layout.fillWidth: true; columns: 2; columnSpacing: 6; rowSpacing: 6
                                    Repeater {
                                        model: ["eco", "comfort", "sport", "turbo"]
                                        delegate: Rectangle {
                                            required property string modelData
                                            Layout.fillWidth: true; implicitHeight: 28; radius: 8
                                            color: batWin.msiShiftMode === modelData ? Theme.accent : Theme.bgTranslucent
                                            Text { anchors.centerIn: parent; text: modelData.toUpperCase(); font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: batWin.msiShiftMode === modelData ? Theme.bg : Theme.text }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: { batWin.msiShiftMode = modelData; Quickshell.execDetached(["bash", "-c", "echo " + modelData + " > /sys/devices/platform/msi-ec/shift_mode"]); }
                                            }
                                        }
                                    }
                                }

                                // Fan Mode + Cooler Boost
                                RowLayout {
                                    visible: batWin.msiEcPresent; Layout.fillWidth: true; spacing: 6
                                    Repeater {
                                        model: ["auto", "silent", "advanced"]
                                        delegate: Rectangle {
                                            required property string modelData
                                            Layout.fillWidth: true; implicitHeight: 24; radius: 7
                                            color: batWin.msiFanMode === modelData ? Theme.accent2 : Theme.bgTranslucent
                                            Text { anchors.centerIn: parent; text: modelData; font.family: Theme.fontFamily; font.pixelSize: 9; font.bold: true; color: batWin.msiFanMode === modelData ? Theme.bg : Theme.text }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: { batWin.msiFanMode = modelData; Quickshell.execDetached(["bash", "-c", "echo " + modelData + " > /sys/devices/platform/msi-ec/fan_mode"]); }
                                            }
                                        }
                                    }
                                    Rectangle {
                                        implicitWidth: 66; implicitHeight: 24; radius: 7
                                        color: batWin.msiCoolerBoost ? Theme.danger : Theme.bgTranslucent
                                        Text { anchors.centerIn: parent; text: "󰈐 MAX"; font.family: Theme.fontFamily; font.pixelSize: 9; font.bold: true; color: batWin.msiCoolerBoost ? Theme.bg : Theme.text }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                batWin.msiCoolerBoost = !batWin.msiCoolerBoost;
                                                Quickshell.execDetached(["bash", "-c", "echo " + (batWin.msiCoolerBoost ? "on" : "off") + " > /sys/devices/platform/msi-ec/cooler_boost"]);
                                            }
                                        }
                                    }
                                }

                                // Battery Charge Limit (60 / 80 / 100%)
                                RowLayout {
                                    visible: batWin.msiEcPresent; Layout.fillWidth: true; spacing: 6
                                    Text { text: "Charge max"; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted }
                                    Item { Layout.fillWidth: true }
                                    Repeater {
                                        model: [60, 80, 100]
                                        delegate: Rectangle {
                                            required property int modelData
                                            implicitWidth: 42; implicitHeight: 22; radius: 6
                                            color: batWin.chargeLimit === modelData ? Theme.success : Theme.bgTranslucent
                                            Text { anchors.centerIn: parent; text: modelData + "%"; font.family: Theme.fontFamily; font.pixelSize: 9; font.bold: true; color: batWin.chargeLimit === modelData ? Theme.bg : Theme.text }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: { batWin.chargeLimit = modelData; Quickshell.execDetached(["bash", "-c", "echo " + modelData + " > /sys/class/power_supply/BAT1/charge_control_end_threshold"]); }
                                            }
                                        }
                                    }
                                }
                                Item { Layout.fillHeight: true }
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter; spacing: 8
                Repeater {
                    model: 2
                    delegate: Rectangle {
                        required property int index
                        readonly property bool active: batWin.page === index
                        implicitWidth: active ? 22 : 7; implicitHeight: 7; radius: 4
                        color: active ? Theme.accent : Qt.rgba(Theme.textMuted.r, Theme.textMuted.g, Theme.textMuted.b, 0.45)
                        Behavior on implicitWidth { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        Behavior on color { ColorAnimation { duration: 180 } }
                        MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: batWin.page = index }
                    }
                }
            }
        }
    }
}
