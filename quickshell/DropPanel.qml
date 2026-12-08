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

    // Animates the ACTUAL Wayland surface height so Niri's GPU blur unfolds & retracts
    // in lockstep with the panel — ZERO blur ghost / delay when closing quickly!
    property real animHeight: open ? panelHeight : 0
    Behavior on animHeight {
        NumberAnimation {
            duration: drop.open ? Theme.durationSpatial : Theme.durationSpatialFast
            easing.type: drop.open ? Easing.Bezier : Easing.InCubic
            easing.bezierCurve: Theme.curveSpatial
        }
    }

    property real contentOpacity: open ? 1.0 : 0.0
    Behavior on contentOpacity {
        NumberAnimation {
            duration: Theme.durationEffectsFast
            easing.type: Easing.Bezier
            easing.bezierCurve: Theme.curveEffects
        }
    }

    property real _wheelAccum: 0
    property bool _wheelLocked: false

    onOpenChanged: {
        if (open) {
            leaveTimer.stop();
            shapeCanvas.requestPaint();
            wingsCanvas.requestPaint();
        } else {
            leaveTimer.stop();
        }
    }

    onAnimHeightChanged: shapeCanvas.requestPaint()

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
        interval: 280
        onTriggered: {
            drop._wheelLocked = false;
            drop._wheelAccum = 0;
        }
    }

    visible: drop.open || drop.animHeight > 1.5
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-panel"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    // Exact panel bounds -> Niri clips native GPU blur pixel-for-pixel to (0, 0, 18, 18) with ZERO overflow!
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
    implicitHeight: Math.max(1, Math.round(drop.animHeight))
    color: "transparent"

    // Dedicated non-blurred 16px-tall wing fillets joining the panel smoothly into the top bar!
    PanelWindow {
        id: wingsWin
        visible: drop.visible && drop.animHeight > 4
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
            opacity: Math.min(1.0, drop.animHeight / 28.0)

            onPaint: {
                var ctx = getContext("2d");
                var w = width, h = height, s = drop.wingSize;
                ctx.reset();
                if (w <= 0 || h <= 0) return;

                ctx.fillStyle = Theme.bgTranslucent;

                // Left concave fillet (for right-aligned & centered panels)
                if (!drop.alignLeft) {
                    ctx.beginPath();
                    ctx.moveTo(0, 0);
                    ctx.lineTo(s, 0);
                    ctx.lineTo(s, s);
                    ctx.quadraticCurveTo(s, 0, 0, 0);
                    ctx.closePath();
                    ctx.fill();
                }

                // Right concave fillet (for left-aligned & centered panels)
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

    Item {
        id: container
        anchors.fill: parent
        clip: true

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

        // Fixed HORIZONTAL 2-finger trackpad swipe (orientation: Qt.Horizontal + pixelDelta/angleDelta!)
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
                const threshold = (ev.pixelDelta && ev.pixelDelta.x !== 0) ? 32 : 45;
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

        // Single-path rounded-bottom shape matching Niri's (0, 0, 18, 18) layer-rule pixel-for-pixel
        Canvas {
            id: shapeCanvas
            anchors.fill: parent
            antialiasing: true

            onPaint: {
                var ctx = getContext("2d");
                var w = width, h = height;
                var r = Math.min(18, h);
                ctx.reset();
                if (w <= 0 || h <= 0) return;

                ctx.beginPath();
                ctx.moveTo(0, 0);
                ctx.lineTo(w, 0);
                ctx.lineTo(w, h - r);
                ctx.quadraticCurveTo(w, h, w - r, h);
                ctx.lineTo(r, h);
                ctx.quadraticCurveTo(0, h, 0, h - r);
                ctx.closePath();

                ctx.fillStyle = Theme.bgTranslucent;
                ctx.fill();
            }

            Connections {
                target: Theme
                function onBgTranslucentChanged() { shapeCanvas.requestPaint(); }
            }
        }

        // Held at final panelHeight & revealed cleanly as the panel unfolds (GodGMN Popover motion!)
        Item {
            id: contentSlot
            x: 14
            y: 12
            width: drop.panelWidth - 28
            height: drop.panelHeight - 26
            opacity: drop.contentOpacity
        }
    }
}
