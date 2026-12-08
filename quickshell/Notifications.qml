import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Notifications

Scope {
    id: notifScope

    property var activeNotifs: []

    NotificationServer {
        id: server
        bodySupported: true
        actionsSupported: true
        onNotification: notif => {
            notif.tracked = true;
            const list = notifScope.activeNotifs.slice();
            list.unshift(notif);
            if (list.length > 5) list.pop();
            notifScope.activeNotifs = list;

            const timer = Qt.createQmlObject('import QtQuick; Timer { interval: 4500; repeat: false }', notifScope);
            timer.triggered.connect(() => {
                notifScope.removeNotif(notif);
                timer.destroy();
            });
            timer.start();
        }
    }

    function removeNotif(notif) {
        const idx = activeNotifs.indexOf(notif);
        if (idx !== -1) {
            const list = activeNotifs.slice();
            list.splice(idx, 1);
            activeNotifs = list;
        }
    }

    PanelWindow {
        visible: notifScope.activeNotifs.length > 0
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell-glass"
        WlrLayershell.exclusionMode: ExclusionMode.Ignore

        anchors {
            top: true
            right: true
        }

        margins {
            top: 42
            right: 10
        }

        implicitWidth: 346
        implicitHeight: col.implicitHeight + 18
        color: "transparent"

        onImplicitHeightChanged: nCanvas.requestPaint()

        // Single-path seamless right-aligned shape (left concave curve, flush right edge)
        Canvas {
            id: nCanvas
            anchors.fill: parent
            antialiasing: true
            onPaint: {
                var ctx = getContext("2d");
                var w = width;
                var h = height;
                var wl = 16;
                var r = 16;
                ctx.reset();
                if (w <= 0 || h <= 0) return;

                ctx.beginPath();
                ctx.moveTo(0, 0);
                ctx.quadraticCurveTo(wl, 0, wl, wl);
                ctx.lineTo(wl, h - r);
                ctx.quadraticCurveTo(wl, h, wl + r, h);
                ctx.lineTo(w - r, h);
                ctx.quadraticCurveTo(w, h, w, h - r);
                ctx.lineTo(w - 0.5, 0);
                ctx.closePath();
                ctx.fillStyle = Theme.bgTranslucent;
                ctx.fill();
            }
            Connections {
                target: Theme
                function onBgTranslucentChanged() { nCanvas.requestPaint(); }
                function onBorderTranslucentChanged() { nCanvas.requestPaint(); }
            }
        }

        ColumnLayout {
            id: col
            anchors.left: parent.left
            anchors.leftMargin: 24
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.top: parent.top
            anchors.topMargin: 8
            spacing: 6

            Repeater {
                model: notifScope.activeNotifs
                delegate: Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: innerCol.implicitHeight + 16
                    radius: 11
                    color: Theme.surfaceTranslucent

                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.margins: 7
                        width: 3
                        radius: 2
                        color: Theme.accent
                    }

                    ColumnLayout {
                        id: innerCol
                        anchors.fill: parent
                        anchors.leftMargin: 18
                        anchors.rightMargin: 10
                        anchors.topMargin: 8
                        anchors.bottomMargin: 8
                        spacing: 3

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: modelData.appName || "Notification"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.bold: true
                                color: Theme.accent
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                            }
                            Text {
                                text: "✕"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: Theme.textMuted
                                MouseArea {
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        modelData.dismiss();
                                        notifScope.removeNotif(modelData);
                                    }
                                }
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: modelData.summary || ""
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.bold: true
                            color: Theme.text
                            wrapMode: Text.WordWrap
                        }

                        Text {
                            visible: (modelData.body || "") !== ""
                            Layout.fillWidth: true
                            text: modelData.body || ""
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.textMuted
                            wrapMode: Text.WordWrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }
}
