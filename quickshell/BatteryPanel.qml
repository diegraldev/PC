import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

DropPanel {
    id: batWin

    panelWidth: 336
    panelHeight: 396
    alignLeft: true
    leftOffset: 10

    property bool msiEcPresent: false
    property string msiShiftMode: "comfort"
    property string msiFanMode: "auto"
    property bool msiCoolerBoost: false
    property int chargeLimit: 100
    property string batHealth: "--%"

    // Headphones (Bluetooth) battery, via BlueZ Battery1 percentage.
    property string phonesName: "Headphones"
    property int phonesPct: -1
    property bool phonesSeen: false

    readonly property var bat: UPower.displayDevice
    readonly property int batPct: bat && bat.ready ? Math.round(bat.percentage * 100) : 100
    readonly property real batRate: bat && bat.ready ? Math.abs(bat.changeRate) : 0
    readonly property bool batCharging: bat && bat.ready && (bat.state === UPowerDeviceState.Charging || bat.state === UPowerDeviceState.FullyCharged)

    onOpenChanged: if (open) { infoProc.running = true; phonesProc.running = true; }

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

    Process {
        id: phonesProc
        command: ["bash", "-c",
            "mac=$(bluetoothctl devices Connected 2>/dev/null | awk '{print $2; exit}'); " +
            "if [ -z \"$mac\" ]; then echo \"none||\"; exit 0; fi; " +
            "name=$(bluetoothctl info \"$mac\" 2>/dev/null | awk -F': ' '/^Name:/{print $2; exit}'); " +
            "pct=$(busctl get-property org.bluez \"/org/bluez/hci0/dev_${mac//:/_}\" org.bluez.Battery1 Percentage 2>/dev/null | awk '{print $2}'); " +
            "printf '%s|%s' \"${name:-Headphones}\" \"${pct:-}\""]
        stdout: SplitParser {
            onRead: line => {
                const p = line.trim().split("|");
                if (p[0] === "none") {
                    batWin.phonesSeen = false;
                    batWin.phonesPct = -1;
                } else if (p.length >= 2) {
                    batWin.phonesSeen = true;
                    batWin.phonesName = p[0] || "Headphones";
                    batWin.phonesPct = parseInt(p[1]);
                }
            }
        }
    }

    Timer {
        interval: 30000
        running: batWin.open
        repeat: true
        onTriggered: phonesProc.running = true
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // === BATTERY STATUS HERO ===
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 84
            radius: 14
            color: Theme.surfaceTranslucent

            RowLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 14

                Text {
                    text: batWin.batPct + "%"
                    font.family: Theme.fontFamily
                    font.pixelSize: 30
                    font.bold: true
                    color: batWin.batCharging ? Theme.success : Theme.accent
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: batWin.batCharging ? "Charging / Plugged in" : "On Battery"
                        font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.text
                    }
                    Text {
                        text: "Power: " + batWin.batRate.toFixed(1) + " W  ·  Health: " + batWin.batHealth
                        font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted
                    }
                    Rectangle {
                        Layout.fillWidth: true; Layout.topMargin: 4
                        height: 6; radius: 3; color: Theme.bgTranslucent
                        Rectangle {
                            width: parent.width * Math.min(1, batWin.batPct / 100)
                            height: parent.height; radius: 3
                            color: batWin.batCharging ? Theme.success : Theme.accent
                            Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                        }
                    }
                }
            }
        }

        // === HEADPHONES (BLUETOOTH) ===
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 64
            radius: 14
            color: Theme.surfaceTranslucent

            RowLayout {
                anchors.fill: parent; anchors.margins: 14; spacing: 12

                Text { text: "󰂱"; font.family: Theme.fontFamily; font.pixelSize: 20; color: Theme.accent2 }

                ColumnLayout {
                    Layout.fillWidth: true; spacing: 2
                    Text {
                        text: batWin.phonesSeen ? batWin.phonesName : "Headphones"
                        font.family: Theme.fontFamily; font.pixelSize: 12; font.bold: true; color: Theme.text
                        elide: Text.ElideRight; Layout.fillWidth: true
                    }
                    Text {
                        visible: batWin.phonesSeen && batWin.phonesPct >= 0
                        text: "Reported by the device (standard Bluetooth battery)"
                        font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted
                    }
                    Text {
                        visible: !batWin.phonesSeen
                        text: "Not connected"
                        font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted
                    }
                    Rectangle {
                        visible: batWin.phonesSeen && batWin.phonesPct >= 0
                        Layout.fillWidth: true; Layout.topMargin: 3
                        height: 5; radius: 3; color: Theme.bgTranslucent
                        Rectangle {
                            width: parent.width * Math.min(1, Math.max(0, batWin.phonesPct / 100))
                            height: parent.height; radius: 3; color: Theme.accent2
                            Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                        }
                    }
                }

                Text {
                    visible: batWin.phonesSeen && batWin.phonesPct >= 0
                    text: batWin.phonesPct + "%"
                    font.family: "Geist Mono"; font.pixelSize: 17; font.bold: true; color: Theme.accent2
                }
            }
        }

        // === UNIFIED MSI-EC PERFORMANCE, FANS & CHARGE LIMIT ===
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 14
            color: Theme.surfaceTranslucent

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 9

                // Performance Shift Mode (Exact modes on MSI Pulse GL66: eco / comfort / turbo)
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 4
                    Text { text: "󰓅 Performance Mode"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.textMuted }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 6
                        Repeater {
                            model: [
                                { id: "eco", label: "Eco" },
                                { id: "comfort", label: "Comfort" },
                                { id: "turbo", label: "Turbo" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true; implicitHeight: 28; radius: 8
                                color: batWin.msiShiftMode === modelData.id ? Theme.accent : Theme.bgTranslucent
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Text {
                                    anchors.centerIn: parent; text: modelData.label
                                    font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true
                                    color: batWin.msiShiftMode === modelData.id ? Theme.bg : Theme.text
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        batWin.msiShiftMode = modelData.id;
                                        Quickshell.execDetached(["bash", "-c", "echo " + modelData.id + " > /sys/devices/platform/msi-ec/shift_mode"]);
                                    }
                                }
                            }
                        }
                    }
                }

                // Fan Mode (Exact modes: auto / silent / advanced) + Cooler Boost
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 4
                    Text { text: "󰈐 Fan Control"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.textMuted }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 6
                        Repeater {
                            model: [
                                { id: "auto", label: "Auto" },
                                { id: "silent", label: "Silent" },
                                { id: "advanced", label: "Adv" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true; implicitHeight: 26; radius: 8
                                color: batWin.msiFanMode === modelData.id ? Theme.accent2 : Theme.bgTranslucent
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Text {
                                    anchors.centerIn: parent; text: modelData.label
                                    font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true
                                    color: batWin.msiFanMode === modelData.id ? Theme.bg : Theme.text
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        batWin.msiFanMode = modelData.id;
                                        Quickshell.execDetached(["bash", "-c", "echo " + modelData.id + " > /sys/devices/platform/msi-ec/fan_mode"]);
                                    }
                                }
                            }
                        }
                        Rectangle {
                            implicitWidth: 68; implicitHeight: 26; radius: 8
                            color: batWin.msiCoolerBoost ? Theme.danger : Theme.bgTranslucent
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Text {
                                anchors.centerIn: parent; text: "󰈐 MAX"
                                font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true
                                color: batWin.msiCoolerBoost ? Theme.bg : Theme.text
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    batWin.msiCoolerBoost = !batWin.msiCoolerBoost;
                                    Quickshell.execDetached(["bash", "-c", "echo " + (batWin.msiCoolerBoost ? "on" : "off") + " > /sys/devices/platform/msi-ec/cooler_boost"]);
                                }
                            }
                        }
                    }
                }

                // Battery Charge Limit (60% / 80% / 100%)
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 4
                    Text { text: "󰂄 Charge Limit"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.textMuted }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 6
                        Repeater {
                            model: [
                                { val: 60, label: "60% (Best)" },
                                { val: 80, label: "80% (Bal)" },
                                { val: 100, label: "100% (Full)" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true; implicitHeight: 26; radius: 8
                                color: batWin.chargeLimit === modelData.val ? Theme.success : Theme.bgTranslucent
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Text {
                                    anchors.centerIn: parent; text: modelData.label
                                    font.family: Theme.fontFamily; font.pixelSize: 9; font.bold: true
                                    color: batWin.chargeLimit === modelData.val ? Theme.bg : Theme.text
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        batWin.chargeLimit = modelData.val;
                                        Quickshell.execDetached(["bash", "-c", "echo " + modelData.val + " > /sys/class/power_supply/BAT1/charge_control_end_threshold"]);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
