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

    property bool _shown: false
    property real _wheelAccum: 0
    property bool _wheelLocked: false

    onOpenChanged: {
        if (open) {
            closeTimer.stop();
            leaveTimer.stop();
            _shown = true;
            shapeCanvas.requestPaint();
        } else {
            leaveTimer.stop();
            closeTimer.restart();
        }
    }

    onPanelHeightChanged: shapeCanvas.requestPaint()

    Timer {
        id: closeTimer
        interval: 220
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
        interval: 300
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

    // Exact panel bounds with zero protruding wings -> Niri clips native GPU blur cleanly to (0, 0, 18, 18)!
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

    Item {
        id: container
        anchors.fill: parent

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

        // Real Scale-from-Origin animation
        opacity: drop.open ? 1.0 : 0.0
        transform: Scale {
            origin.x: drop.alignCenter ? container.width / 2 : (drop.alignLeft ? 0 : container.width)
            origin.y: 0
            xScale: drop.open ? 1.0 : 0.90
            yScale: drop.open ? 1.0 : 0.80
            Behavior on xScale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            Behavior on yScale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        }
        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        // HORIZONTAL-ONLY two-finger trackpad swipe
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: ev => {
                if (drop._wheelLocked) return;
                const dx = ev.angleDelta.x;
                const dy = ev.angleDelta.y;
                if (Math.abs(dx) <= Math.abs(dy) || Math.abs(dx) < 2) return;

                drop._wheelAccum += dx;
                if (Math.abs(drop._wheelAccum) >= 40) {
                    if (drop._wheelAccum < 0) drop.swipeNext();
                    else drop.swipePrev();
                    drop._wheelLocked = true;
                    drop._wheelAccum = 0;
                    wheelCooldown.restart();
                }
            }
        }

        // Single-path rounded-bottom shape matching Niri's layer-rule (0, 0, 18, 18) pixel-for-pixel
        Canvas {
            id: shapeCanvas
            anchors.fill: parent
            antialiasing: true

            onPaint: {
                var ctx = getContext("2d");
                var w = width, h = height, r = 18;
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
