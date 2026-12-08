import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: drop

    property bool open: false
    property int panelWidth: 340
    property int panelHeight: 360
    property int rightOffset: 10
    property int leftOffset: 10
    property bool alignCenter: false
    property bool alignLeft: false
    default property alias contentData: contentSlot.data

    signal swipeNext()
    signal swipePrev()

    readonly property int wingSize: 16

    property bool _shown: false
    property real _wheelAccum: 0
    property bool _wheelLocked: false

    onOpenChanged: {
        if (open) {
            closeTimer.stop();
            leaveTimer.stop();
            _shown = true;
            wingsCanvas.requestPaint();
        } else {
            leaveTimer.stop();
            closeTimer.restart();
        }
    }

    // Fast 100ms close so Niri's blur disappears crisply with ZERO lingering ghost
    Timer {
        id: closeTimer
        interval: 105
        onTriggered: drop._shown = false
    }

    // 550ms grace period after pointer leaves the panel
    Timer {
        id: leaveTimer
        interval: 550
        onTriggered: {
            if (!panelHover.hovered && drop.open) {
                drop.open = false;
            }
        }
    }

    Timer {
        id: wheelCooldown
        interval: 260
        onTriggered: {
            drop._wheelLocked = false;
            drop._wheelAccum = 0;
        }
    }

    visible: _shown
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-panel"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    // Fixed panel bounds (NEVER resized per frame -> locked 144fps GPU smooth + exact (0,0,18,18) Niri blur!)
    anchors {
        top: true
        left: drop.alignLeft
        right: !drop.alignCenter && !drop.alignLeft
    }

    margins {
        top: 42
        left: drop.alignLeft ? drop.leftOffset : 0
        right: (!drop.alignCenter && !drop.alignLeft) ? drop.rightOffset : 0
    }

    implicitWidth: drop.panelWidth
    implicitHeight: drop.panelHeight
    color: "transparent"

    // Static 16px curved concave wings painted ONCE (zero per-frame CPU work, zero protruding blur!)
    PanelWindow {
        id: wingsWin
        visible: drop._shown
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell-wings"
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        anchors {
            top: true
            left: drop.alignLeft
            right: !drop.alignCenter && !drop.alignLeft
        }

        margins {
            top: 42
            left: drop.alignLeft ? (drop.leftOffset + drop.panelWidth) : 0
            right: (!drop.alignCenter && !drop.alignLeft) ? (drop.rightOffset + drop.panelWidth) : 0
        }

        implicitWidth: drop.alignCenter ? (drop.panelWidth + drop.wingSize * 2) : drop.wingSize
        implicitHeight: drop.wingSize
        color: "transparent"

        Canvas {
            id: wingsCanvas
            anchors.fill: parent
            antialiasing: true
            opacity: drop.open ? 1.0 : 0.0
            Behavior on opacity {
                NumberAnimation {
                    duration: drop.open ? 140 : 95
                    easing.type: Easing.OutCubic
                }
            }

            onPaint: {
                var ctx = getContext("2d");
                var w = width, h = height, s = drop.wingSize;
                ctx.reset();
                if (w <= 0 || h <= 0) return;

                ctx.fillStyle = Theme.bgTranslucent;

                if (!drop.alignLeft) {
                    ctx.beginPath();
                    ctx.moveTo(0, 0);
                    ctx.lineTo(s, 0);
                    ctx.lineTo(s, s);
                    ctx.quadraticCurveTo(s, 0, 0, 0);
                    ctx.closePath();
                    ctx.fill();
                }

                if (drop.alignLeft || drop.alignCenter) {
                    var rx = drop.alignCenter ? (w - s) : 0;
                    ctx.beginPath();
                    ctx.moveTo(rx, 0);
                    ctx.lineTo(rx + s, 0);
                    ctx.quadraticCurveTo(rx, 0, rx, s);
                    ctx.closePath();
                    ctx.fill();
                }
            }

            Connections {
                target: Theme
                function onBgTranslucentChanged() { wingsCanvas.requestPaint(); }
            }
        }
    }

    // Pure GPU-composited container (zero Canvas per-frame repaint!)
    Rectangle {
        id: container
        anchors.fill: parent
        topLeftRadius: 0
        topRightRadius: 0
        bottomLeftRadius: 18
        bottomRightRadius: 18
        color: Theme.bgTranslucent
        clip: true

        opacity: drop.open ? 1.0 : 0.0
        transform: Translate {
            y: drop.open ? 0 : -12
            Behavior on y {
                NumberAnimation {
                    duration: drop.open ? 170 : 100
                    easing.type: drop.open ? Easing.OutCubic : Easing.InCubic
                }
            }
        }
        Behavior on opacity {
            NumberAnimation {
                duration: drop.open ? 140 : 95
                easing.type: Easing.OutCubic
            }
        }

        // Parent HoverHandler stays true over ALL child buttons, sliders, lists!
        HoverHandler {
            id: panelHover
            blocking: false
            onHoveredChanged: {
                if (!drop.open) return;
                if (hovered) leaveTimer.stop();
                else leaveTimer.restart();
            }
        }

        // Horizontal 2-finger trackpad swipe
        WheelHandler {
            id: hSwipe
            orientation: Qt.Horizontal
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: ev => {
                if (drop._wheelLocked) return;
                const dx = (ev.pixelDelta && ev.pixelDelta.x !== 0) ? ev.pixelDelta.x : ev.angleDelta.x;
                const dy = (ev.pixelDelta && ev.pixelDelta.y !== 0) ? ev.pixelDelta.y : ev.angleDelta.y;
                if (Math.abs(dx) <= Math.abs(dy) || Math.abs(dx) < 1) return;

                drop._wheelAccum += dx;
                const threshold = (ev.pixelDelta && ev.pixelDelta.x !== 0) ? 30 : 42;
                if (Math.abs(drop._wheelAccum) >= threshold) {
                    if (drop._wheelAccum < 0) drop.swipeNext();
                    else drop.swipePrev();
                    drop._wheelLocked = true;
                    drop._wheelAccum = 0;
                    wheelCooldown.restart();
                    ev.accepted = true;
                }
            }
        }

        Item {
            id: contentSlot
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            anchors.topMargin: 12
            anchors.bottomMargin: 14
        }
    }
}
