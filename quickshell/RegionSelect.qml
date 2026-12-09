import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

// Frozen-screen region selection, same pattern as ColorPicker: the caller
// runs `grim /tmp/qs-region.png` first, this window shows that still frame
// fullscreen (Overlay layer) while the user drags a selection over it.
PanelWindow {
    id: selWin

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

    property string mode: "shot" // "shot" | "ocr"
    property string imgUrl: ""
    property int imgW: 1920
    property int imgH: 1080
    property bool imgReady: false
    property bool dragging: false
    property real startX: 0
    property real startY: 0
    property real curX: 0
    property real curY: 0

    readonly property real selX: Math.min(startX, curX)
    readonly property real selY: Math.min(startY, curY)
    readonly property real selW: Math.abs(curX - startX)
    readonly property real selH: Math.abs(curY - startY)
    readonly property int selImgW: Math.round(selW * imgW / Math.max(1, width))
    readonly property int selImgH: Math.round(selH * imgH / Math.max(1, height))

    function start(m) {
        mode = m;
        dragging = false;
        imgReady = false;
        imgUrl = "file:///tmp/qs-region.png?t=" + Date.now();
        open = true;
    }

    function cancel() {
        open = false;
        dragging = false;
    }

    function finish() {
        if (!imgReady || selImgW < 8 || selImgH < 8) {
            cancel();
            return;
        }
        const sx = Math.round(selX * imgW / Math.max(1, width));
        const sy = Math.round(selY * imgH / Math.max(1, height));
        const sw = selImgW;
        const sh = selImgH;
        open = false;
        dragging = false;

        let script;
        if (mode === "ocr") {
            script =
                "ffmpeg -v error -y -i /tmp/qs-region.png -vf \"crop=$3:$4:$1:$2\" /tmp/qs-region-crop.png; " +
                "TEXT=$(tesseract /tmp/qs-region-crop.png stdout -l eng+spa --psm 6 2>/dev/null); " +
                "if [ -n \"$TEXT\" ]; then printf '%s' \"$TEXT\" | wl-copy; " +
                "pw-play /usr/share/sounds/freedesktop/stereo/message.oga >/dev/null 2>&1 & " +
                "PREVIEW=$(printf '%s' \"$TEXT\" | tr '\\n' ' ' | cut -c1-80); " +
                "notify-send -a OCR 'Text Extracted' \"$PREVIEW\" >/dev/null 2>&1 || true; " +
                "else notify-send -a OCR 'No Text Detected' 'Try selecting a clearer region' >/dev/null 2>&1 || true; fi";
        } else {
            script =
                "mkdir -p \"$HOME/Pictures/Screenshots\"; " +
                "FILE=\"$HOME/Pictures/Screenshots/screenshot_$(date +%Y%m%d_%H%M%S).png\"; " +
                "ffmpeg -v error -y -i /tmp/qs-region.png -vf \"crop=$3:$4:$1:$2\" \"$FILE\"; " +
                "wl-copy < \"$FILE\"; " +
                "pw-play /usr/share/sounds/freedesktop/stereo/camera-shutter.oga >/dev/null 2>&1 & " +
                "notify-send -a Screenshot 'Screenshot Captured' 'Copied to clipboard & saved' >/dev/null 2>&1 || true";
        }
        Quickshell.execDetached(["bash", "-c", script, "_", String(sx), String(sy), String(sw), String(sh)]);
    }

    // Frozen full-screen frame
    Image {
        id: bgImg
        anchors.fill: parent
        source: selWin.imgUrl
        cache: false
        smooth: false
        onStatusChanged: {
            if (status === Image.Ready) {
                selWin.imgW = sourceSize.width > 0 ? sourceSize.width : selWin.width;
                selWin.imgH = sourceSize.height > 0 ? sourceSize.height : selWin.height;
                selWin.imgReady = true;
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.35)
    }

    Item {
        focus: selWin.open
        Keys.onEscapePressed: selWin.cancel()
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.CrossCursor

        onPressed: m => {
            if (m.button === Qt.RightButton) {
                selWin.cancel();
                return;
            }
            selWin.dragging = true;
            selWin.startX = selWin.curX = m.x;
            selWin.startY = selWin.curY = m.y;
        }
        onPositionChanged: m => {
            if (selWin.dragging) {
                selWin.curX = m.x;
                selWin.curY = m.y;
            }
        }
        onReleased: m => {
            if (!selWin.dragging) return;
            selWin.curX = m.x;
            selWin.curY = m.y;
            if (m.button === Qt.LeftButton) selWin.finish();
            else selWin.cancel();
        }
    }

    // Selection box (accent border like slurp, dimensions label)
    Rectangle {
        visible: selWin.dragging && selWin.selW > 2 && selWin.selH > 2
        x: selWin.selX
        y: selWin.selY
        width: selWin.selW
        height: selWin.selH
        color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
        border.width: 2
        border.color: Theme.accent

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.top
            anchors.bottomMargin: 6
            implicitWidth: dimText.implicitWidth + 14
            implicitHeight: 20
            radius: 7
            color: Theme.bgTranslucent
            border.width: 1
            border.color: Theme.borderTranslucent
            Text {
                id: dimText
                anchors.centerIn: parent
                text: selWin.selImgW + "×" + selWin.selImgH
                font.family: Theme.fontFamily; font.pixelSize: 10; font.bold: true; color: Theme.text
            }
        }
    }

    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 18
        implicitWidth: hintText.implicitWidth + 18
        implicitHeight: 24
        radius: 9
        color: Theme.bgTranslucent
        border.width: 1
        border.color: Theme.borderTranslucent
        Text {
            id: hintText
            anchors.centerIn: parent
            text: "Drag to select · Esc / right-click to cancel"
            font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted
        }
    }
}
