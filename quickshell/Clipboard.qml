import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

PanelWindow {
    id: clipWin

    property bool open: false
    visible: open

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    color: "transparent"

    property var items: []
    property string filter: ""
    property real popupX: -1
    property real popupY: -1
    property bool positioned: false

    readonly property int cardW: 440
    readonly property int cardH: 470

    onOpenChanged: {
        if (open) {
            filter = "";
            positioned = false;
            clipSearch.text = "";
            clipSearch.forceActiveFocus();
            listProc.running = true;
        }
    }

    // List cliphist entries and decode image thumbnails into /tmp/cliphist-thumbs/
    Process {
        id: listProc
        command: ["bash", "-c",
            "mkdir -p /tmp/cliphist-thumbs; " +
            "cliphist list | head -n 35 | while IFS= read -r line; do " +
            "  id=\"${line%%$'\t'*}\"; body=\"${line#*$'\t'}\"; " +
            "  if [[ \"$body\" == \"[[ binary data \"* ]]; then " +
            "    thumb=\"/tmp/cliphist-thumbs/${id}.img\"; " +
            "    [ -s \"$thumb\" ] || printf '%s\\n' \"$line\" | cliphist decode > \"$thumb\" 2>/dev/null; " +
            "    printf 'IMG|%s|%s|%s\\n' \"$id\" \"$thumb\" \"$body\"; " +
            "  else " +
            "    clean=\"${body//|/ }\"; " +
            "    printf 'TXT|%s||%s\\n' \"$id\" \"$clean\"; " +
            "  fi; " +
            "done"
        ]
        property var _buf: []
        onRunningChanged: if (running) _buf = []
        stdout: SplitParser {
            onRead: line => {
                const parts = line.split("|");
                if (parts.length >= 4) {
                    const kind = parts[0];
                    const id = parts[1];
                    const thumb = parts[2];
                    const preview = parts.slice(3).join("|");
                    listProc._buf.push({ isImage: kind === "IMG", id: id, thumb: thumb, preview: preview });
                }
            }
        }
        onExited: clipWin.items = listProc._buf.slice()
    }

    readonly property var filteredItems: {
        const q = filter.trim().toLowerCase();
        if (q === "") return items;
        return items.filter(it => it.preview.toLowerCase().indexOf(q) !== -1);
    }

    function placeAtCursor(mx, my) {
        const margin = 14;
        const maxX = Math.max(margin, clipWin.width - cardW - margin);
        const maxY = Math.max(46, clipWin.height - cardH - margin);
        popupX = Math.max(margin, Math.min(mx - 20, maxX));
        popupY = Math.max(46, Math.min(my - 20, maxY));
        positioned = true;
    }

    // Backdrop: captures cursor immediately on hover/move to snap popup to cursor, click closes
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        onEntered: if (!clipWin.positioned) clipWin.placeAtCursor(mouseX, mouseY)
        onPositionChanged: m => { if (!clipWin.positioned) clipWin.placeAtCursor(m.x, m.y); }
        onClicked: clipWin.open = false
    }

    Rectangle {
        id: clipCard
        visible: clipWin.positioned
        opacity: clipWin.positioned ? 1.0 : 0.0
        x: clipWin.popupX
        y: clipWin.popupY
        width: clipWin.cardW
        height: clipWin.cardH
        radius: 16
        color: Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, Math.max(0.93, Theme.bgAlpha))
        border.width: 1
        border.color: Theme.borderTranslucent

        transform: Scale {
            origin.x: clipCard.width / 2
            origin.y: 0
            xScale: clipWin.positioned ? 1.0 : 0.86
            yScale: clipWin.positioned ? 1.0 : 0.82
            Behavior on xScale { NumberAnimation { duration: Theme.durationSpatialFast; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveSpatial } }
            Behavior on yScale { NumberAnimation { duration: Theme.durationSpatialFast; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveSpatial } }
        }
        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

        MouseArea { anchors.fill: parent }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                Text { text: "󰅌 Clipboard"; font.family: Theme.fontFamily; font.pixelSize: 13; font.bold: true; color: Theme.accent }
                Item { Layout.fillWidth: true }
                Rectangle {
                    implicitWidth: 60; implicitHeight: 24; radius: 8
                    color: clrM.containsMouse ? Theme.danger : Theme.surfaceTranslucent
                    Text { anchors.centerIn: parent; text: "Clear"; font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: clrM.containsMouse ? Theme.bg : Theme.textMuted }
                    MouseArea {
                        id: clrM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Quickshell.execDetached(["bash", "-c", "cliphist wipe && rm -rf /tmp/cliphist-thumbs"]);
                            clipWin.items = [];
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 36
                radius: 10
                color: Theme.surfaceTranslucent
                border.width: 1; border.color: Theme.borderTranslucent

                TextInput {
                    id: clipSearch
                    anchors.fill: parent
                    anchors.leftMargin: 12; anchors.rightMargin: 12
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.text
                    clip: true
                    onTextChanged: clipWin.filter = text
                    Keys.onEscapePressed: clipWin.open = false
                    Text {
                        visible: clipSearch.text === ""
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Search clipboard..."
                        font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.textMuted
                    }
                }
            }

            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 6
                model: clipWin.filteredItems

                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width
                    implicitHeight: modelData.isImage ? 92 : 56
                    radius: 10
                    color: cMouse.containsMouse ? Theme.surfaceHover : Theme.surfaceTranslucent
                    border.width: cMouse.containsMouse ? 1 : 0
                    border.color: Theme.accent

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 10

                        // Image preview thumbnail when entry is an image
                        Image {
                            visible: modelData.isImage
                            source: modelData.isImage ? ("file://" + modelData.thumb) : ""
                            Layout.preferredWidth: 110
                            Layout.fillHeight: true
                            fillMode: Image.PreserveAspectCrop
                            clip: true
                            cache: false
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            verticalAlignment: Text.AlignVCenter
                            wrapMode: Text.Wrap
                            maximumLineCount: modelData.isImage ? 2 : 3
                            elide: Text.ElideRight
                            text: modelData.isImage ? ("Image • " + modelData.preview.replace("[[ binary data ", "").replace(" ]]", "")) : modelData.preview
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.text
                        }
                    }

                    MouseArea {
                        id: cMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Quickshell.execDetached(["bash", "-c", "cliphist decode \"$1\" | wl-copy", "_", modelData.id]);
                            clipWin.open = false;
                        }
                    }
                }
            }
        }
    }
}
