import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

PanelWindow {
    id: pickWin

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

    property real mx: width / 2
    property real my: height / 2
    property bool hasMoved: false
    property string imgUrl: ""
    property string currentHex: "#FFFFFF"
    property color currentColor: "#FFFFFF"
    property int imgW: 1920
    property int imgH: 1080
    property bool imgReady: false

    readonly property int loupeSize: 136
    readonly property int gridCells: 11 // 11x11 crisp zoomed square pixels

    function startPick() {
        imgReady = false;
        hasMoved = false;
        imgUrl = "file:///tmp/qs-pick.png?t=" + Date.now();
        open = true;
        loupeCanvas.loadImage(imgUrl);
    }

    function pickAndClose() {
        const hex = currentHex;
        open = false;
        Quickshell.execDetached(["bash", "-c",
            "printf '%s' \"$1\" | wl-copy; " +
            "pw-play /usr/share/sounds/freedesktop/stereo/message.oga >/dev/null 2>&1 & " +
            "notify-send -a 'Color Picker' 'Color Copied' \"$1 copied to clipboard\" >/dev/null 2>&1 || true",
            "_", hex
        ]);
    }

    function updatePixelColor(px, py) {
        if (!imgReady) return;
        const sx = Math.max(0, Math.min(imgW - 1, Math.round(px * (imgW / Math.max(1, pickWin.width)))));
        const sy = Math.max(0, Math.min(imgH - 1, Math.round(py * (imgH / Math.max(1, pickWin.height)))));
        const ctx = sampleCanvas.getContext("2d");
        const data = ctx.getImageData(sx, sy, 1, 1).data;
        if (data && data.length >= 3) {
            const r = data[0].toString(16).padStart(2, "0");
            const g = data[1].toString(16).padStart(2, "0");
            const b = data[2].toString(16).padStart(2, "0");
            currentHex = ("#" + r + g + b).toUpperCase();
            currentColor = Qt.rgba(data[0] / 255, data[1] / 255, data[2] / 255, 1.0);
        }
    }

    // Hidden 1:1 canvas to read exact pixel RGB & source image for zoomed loupe
    Canvas {
        id: sampleCanvas
        width: pickWin.imgW
        height: pickWin.imgH
        visible: false
    }

    // Frozen full-screen image
    Image {
        id: bgImg
        anchors.fill: parent
        source: pickWin.imgUrl
        cache: false
        smooth: false
        onStatusChanged: {
            if (status === Image.Ready) {
                pickWin.imgW = sourceSize.width > 0 ? sourceSize.width : pickWin.width;
                pickWin.imgH = sourceSize.height > 0 ? sourceSize.height : pickWin.height;
                sampleCanvas.loadImage(pickWin.imgUrl);
            }
        }
    }

    Connections {
        target: sampleCanvas
        function onImageLoaded() {
            const ctx = sampleCanvas.getContext("2d");
            ctx.reset();
            ctx.drawImage(pickWin.imgUrl, 0, 0, pickWin.imgW, pickWin.imgH);
            pickWin.imgReady = true;
            pickWin.updatePixelColor(pickWin.mx, pickWin.my);
            loupeCanvas.requestPaint();
        }
    }

    // Dark scrim over whole screen (everything EXCEPT the circular loupe!)
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.48)
    }

    Item {
        focus: pickWin.open
        Keys.onEscapePressed: pickWin.open = false
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.CrossCursor

        onPositionChanged: m => {
            pickWin.mx = m.x;
            pickWin.my = m.y;
            pickWin.hasMoved = true;
            pickWin.updatePixelColor(m.x, m.y);
            loupeCanvas.requestPaint();
        }
        onClicked: m => {
            if (m.button === Qt.RightButton) {
                pickWin.open = false;
            } else {
                pickWin.updatePixelColor(m.x, m.y);
                pickWin.pickAndClose();
            }
        }
    }

    // Circular Pixel-Grid Magnifier Loupe following cursor
    Item {
        id: loupeWrap
        visible: pickWin.open && pickWin.hasMoved
        readonly property real offX: (pickWin.mx + pickWin.loupeSize + 28 > pickWin.width) ? -(pickWin.loupeSize + 18) : 18
        readonly property real offY: (pickWin.my + pickWin.loupeSize + 52 > pickWin.height) ? -(pickWin.loupeSize + 44) : 18
        x: pickWin.mx + offX
        y: pickWin.my + offY
        width: pickWin.loupeSize
        height: pickWin.loupeSize + 34

        Canvas {
            id: loupeCanvas
            width: pickWin.loupeSize
            height: pickWin.loupeSize
            antialiasing: true

            onPaint: {
                var ctx = getContext("2d");
                var s = width;
                var r = s / 2;
                ctx.reset();
                if (!pickWin.imgReady) return;

                var cells = pickWin.gridCells;
                var half = Math.floor(cells / 2);
                var cellPx = s / cells;
                var scaleX = pickWin.imgW / Math.max(1, pickWin.width);
                var scaleY = pickWin.imgH / Math.max(1, pickWin.height);
                var cx = Math.round(pickWin.mx * scaleX);
                var cy = Math.round(pickWin.my * scaleY);

                // Clip to clean circle
                ctx.save();
                ctx.beginPath();
                ctx.arc(r, r, r - 3, 0, Math.PI * 2);
                ctx.clip();

                // Read 11x11 pixel neighborhood and draw razor-sharp square pixels (un-darkened!)
                var srcCtx = sampleCanvas.getContext("2d");
                var sx0 = Math.max(0, cx - half);
                var sy0 = Math.max(0, cy - half);
                var sw = Math.min(cells, pickWin.imgW - sx0);
                var sh = Math.min(cells, pickWin.imgH - sy0);
                var imgData = srcCtx.getImageData(sx0, sy0, sw, sh).data;

                for (var gy = 0; gy < sh; gy++) {
                    for (var gx = 0; gx < sw; gx++) {
                        var idx = (gy * sw + gx) * 4;
                        ctx.fillStyle = "rgb(" + imgData[idx] + "," + imgData[idx + 1] + "," + imgData[idx + 2] + ")";
                        ctx.fillRect(Math.floor(gx * cellPx), Math.floor(gy * cellPx), Math.ceil(cellPx), Math.ceil(cellPx));
                    }
                }

                // Subtle pixel grid lines
                ctx.strokeStyle = "rgba(255,255,255,0.14)";
                ctx.lineWidth = 0.7;
                for (var i = 1; i < cells; i++) {
                    var p = Math.round(i * cellPx) + 0.5;
                    ctx.beginPath(); ctx.moveTo(p, 0); ctx.lineTo(p, s); ctx.stroke();
                    ctx.beginPath(); ctx.moveTo(0, p); ctx.lineTo(s, p); ctx.stroke();
                }

                // Center pixel highlight square
                var midX = Math.floor(half * cellPx);
                var midY = Math.floor(half * cellPx);
                ctx.strokeStyle = "#ffffff";
                ctx.lineWidth = 2;
                ctx.strokeRect(midX + 0.5, midY + 0.5, Math.ceil(cellPx) - 1, Math.ceil(cellPx) - 1);
                ctx.strokeStyle = "#000000";
                ctx.lineWidth = 1;
                ctx.strokeRect(midX - 0.5, midY - 0.5, Math.ceil(cellPx) + 1, Math.ceil(cellPx) + 1);

                ctx.restore();

                // Outer crisp ring tinted with currentColor
                ctx.beginPath();
                ctx.arc(r, r, r - 2.5, 0, Math.PI * 2);
                ctx.strokeStyle = pickWin.currentColor;
                ctx.lineWidth = 3.5;
                ctx.stroke();

                ctx.beginPath();
                ctx.arc(r, r, r - 0.5, 0, Math.PI * 2);
                ctx.strokeStyle = "rgba(0,0,0,0.6)";
                ctx.lineWidth = 1;
                ctx.stroke();
            }
        }

        // Live HEX pill right under the circular loupe
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            implicitHeight: 26
            implicitWidth: hexRow.implicitWidth + 16
            radius: 10
            color: Theme.bgTranslucent
            border.width: 1
            border.color: Theme.borderTranslucent

            RowLayout {
                id: hexRow
                anchors.centerIn: parent
                spacing: 6
                Rectangle { width: 11; height: 11; radius: 6; color: pickWin.currentColor; border.width: 1; border.color: "#ffffff" }
                Text { text: pickWin.currentHex; font.family: Theme.fontFamily; font.pixelSize: 11; font.bold: true; color: Theme.text }
            }
        }
    }
}
