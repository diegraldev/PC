import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

PanelWindow {
    id: carWin

    property bool open: false
    property bool _shown: false
    property var wallpapers: []
    property int selectedIndex: 0

    onOpenChanged: {
        if (open) {
            closeT.stop();
            _shown = true;
            scanProc.running = true;
            keyCatcher.forceActiveFocus();
        } else {
            closeT.restart();
        }
    }

    Timer { id: closeT; interval: 140; onTriggered: carWin._shown = false }

    visible: _shown
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-carousel"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    color: "transparent"

    function pickWallpaper(idx) {
        if (idx < 0 || idx >= wallpapers.length) return;
        const path = wallpapers[idx];
        carWin.open = false;
        Theme.setWallpaper(path);
    }

    function shortName(path) {
        const base = path.split("/").pop();
        return base.replace(/\.[^.]+$/, "").replace(/[-_]+/g, " ").toUpperCase();
    }

    Process {
        id: scanProc
        command: ["bash", "-c",
            "find \"$HOME/Wallpapers\" \"$HOME/Downloads\" -maxdepth 3 -type f " +
            "\\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \\) " +
            "! -path '*/LocalSend/*' 2>/dev/null | sort"
        ]
        property var _buf: []
        onRunningChanged: if (running) _buf = []
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim();
                if (s !== "") scanProc._buf.push(s);
            }
        }
        onExited: {
            carWin.wallpapers = scanProc._buf.slice();
            let curIdx = 0;
            for (let i = 0; i < carWin.wallpapers.length; i++) {
                if (carWin.wallpapers[i] === Theme.wallpaper) { curIdx = i; break; }
            }
            carWin.selectedIndex = curIdx;
        }
    }

    // Subtle dark scrim — click anywhere outside to close
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, carWin.open ? 0.42 : 0.0)
        Behavior on color { ColorAnimation { duration: 150 } }
        MouseArea { anchors.fill: parent; onClicked: carWin.open = false }
    }

    Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true

        Keys.onEscapePressed: carWin.open = false
        Keys.onLeftPressed: carWin.selectedIndex = Math.max(0, carWin.selectedIndex - 1)
        Keys.onRightPressed: carWin.selectedIndex = Math.min(carWin.wallpapers.length - 1, carWin.selectedIndex + 1)
        Keys.onReturnPressed: carWin.pickWallpaper(carWin.selectedIndex)
        Keys.onEnterPressed: carWin.pickWallpaper(carWin.selectedIndex)

        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: ev => {
                const d = (ev.angleDelta.x !== 0) ? ev.angleDelta.x : ev.angleDelta.y;
                if (d < -20) carWin.selectedIndex = Math.min(carWin.wallpapers.length - 1, carWin.selectedIndex + 1);
                else if (d > 20) carWin.selectedIndex = Math.max(0, carWin.selectedIndex - 1);
            }
        }

        // Centered floating diagonal parallelogram strip
        Item {
            id: stripWrap
            anchors.centerIn: parent
            width: Math.min(parent.width - 120, sliceRow.implicitWidth + 90)
            height: 360

            opacity: carWin.open ? 1.0 : 0.0
            transform: Translate {
                y: carWin.open ? 0 : 18
                Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            }
            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

            Row {
                id: sliceRow
                anchors.centerIn: parent
                spacing: 14

                Repeater {
                    model: carWin.wallpapers
                    delegate: Item {
                        id: cardSlot
                        required property string modelData
                        required property int index

                        readonly property bool active: index === carWin.selectedIndex
                        readonly property bool isCurrent: modelData === Theme.wallpaper

                        width: active ? 290 : 138
                        height: active ? 320 : 276
                        anchors.verticalCenter: parent.verticalCenter
                        z: active ? 10 : 1

                        Behavior on width { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
                        Behavior on height { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }

                        // Diagonal parallelogram container (pure GPU Matrix4x4 skew!)
                        Rectangle {
                            id: slantBox
                            anchors.fill: parent
                            radius: 14
                            clip: true
                            color: Theme.bg
                            border.width: cardSlot.active ? 2.5 : 1
                            border.color: cardSlot.active ? Theme.accent : Theme.borderTranslucent

                            transform: Matrix4x4 {
                                matrix: Qt.matrix4x4(
                                    1, -0.22, 0, 32,
                                    0,  1,    0, 0,
                                    0,  0,    1, 0,
                                    0,  0,    0, 1
                                )
                            }

                            // Counter-skewed image so wallpaper art stays completely upright & undistorted!
                            Image {
                                anchors.centerIn: parent
                                width: parent.width + 110
                                height: parent.height + 20
                                source: "file://" + cardSlot.modelData
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                sourceSize.width: 640
                                opacity: cardSlot.active ? 1.0 : 0.65
                                Behavior on opacity { NumberAnimation { duration: 140 } }

                                transform: Matrix4x4 {
                                    matrix: Qt.matrix4x4(
                                        1, 0.22, 0, -32,
                                        0, 1,    0, 0,
                                        0, 0,    1, 0,
                                        0, 0,    0, 1
                                    )
                                }
                            }

                            // Bottom dark gradient + title pill
                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 58
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: "transparent" }
                                    GradientStop { position: 1.0; color: Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 0.88) }
                                }
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 12
                                text: carWin.shortName(cardSlot.modelData) + (cardSlot.isCurrent ? "  ●" : "")
                                font.family: Theme.fontFamily
                                font.pixelSize: cardSlot.active ? 12 : 10
                                font.bold: true
                                color: cardSlot.active ? Theme.accent : Theme.text
                                // Counter-skew text so it stays upright
                                transform: Matrix4x4 {
                                    matrix: Qt.matrix4x4(
                                        1, 0.22, 0, 0,
                                        0, 1,    0, 0,
                                        0, 0,    1, 0,
                                        0, 0,    0, 1
                                    )
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: carWin.selectedIndex = cardSlot.index
                                onClicked: carWin.pickWallpaper(cardSlot.index)
                            }
                        }
                    }
                }
            }

            // Subtle hint pill underneath
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: -22
                implicitWidth: hintTxt.implicitWidth + 24
                implicitHeight: 26
                radius: 13
                color: Theme.bgTranslucent
                border.width: 1
                border.color: Theme.borderTranslucent

                Text {
                    id: hintTxt
                    anchors.centerIn: parent
                    text: "← → Navigate  ·  Click / Enter Apply  ·  Esc Close"
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    color: Theme.textMuted
                }
            }
        }
    }
}
