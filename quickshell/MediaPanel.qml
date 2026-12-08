import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Mpris

DropPanel {
    id: mediaWin

    panelWidth: 360
    panelHeight: 220
    rightOffset: 10

    function isMusicPlayer(p) {
        if (!p) return false;
        const id = ((p.identity || "") + " " + (p.dbusName || "") + " " + (p.desktopEntry || "")).toLowerCase();
        // Exclude browsers so YouTube/videos never show up
        if (id.indexOf("chrom") !== -1 || id.indexOf("ardia") !== -1 || id.indexOf("firefox") !== -1 || id.indexOf("brave") !== -1 || id.indexOf("zen") !== -1 || id.indexOf("mpv") !== -1 || id.indexOf("vlc") !== -1) return false;
        return (id.indexOf("spotifast") !== -1 || id.indexOf("zapfast") !== -1 || id.indexOf("spotify") !== -1 || id.indexOf("mpd") !== -1 || id.indexOf("music") !== -1 || id.indexOf("cider") !== -1 || id.indexOf("amberol") !== -1 || id.indexOf("rhythmbox") !== -1);
    }

    readonly property var player: {
        const list = Mpris.players.values;
        if (!list || list.length === 0) return null;
        let firstMusic = null;
        for (let i = 0; i < list.length; i++) {
            if (!isMusicPlayer(list[i])) continue;
            if (list[i].playbackState === MprisPlaybackState.Playing) return list[i];
            if (!firstMusic && (list[i].trackTitle || "") !== "") firstMusic = list[i];
        }
        return firstMusic;
    }

    property real curPos: 0
    readonly property real totalLen: player && player.length > 0 ? player.length : 1

    Timer {
        interval: 1000
        running: mediaWin.open && mediaWin.player !== null
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (mediaWin.player) {
                mediaWin.curPos = mediaWin.player.position || 0;
            }
        }
    }

    function fmtTime(sec) {
        const s = Math.max(0, Math.floor(sec));
        const m = Math.floor(s / 60);
        const r = s % 60;
        return m + ":" + String(r).padStart(2, "0");
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 12

        // Album Art + Metadata
        RowLayout {
            Layout.fillWidth: true
            spacing: 14

            // Rounded Album Art
            Item {
                implicitWidth: 82
                implicitHeight: 82

                Canvas {
                    id: artCanvas
                    anchors.fill: parent
                    antialiasing: true
                    property string artSrc: mediaWin.player && mediaWin.player.trackArtUrl ? mediaWin.player.trackArtUrl : ""
                    onArtSrcChanged: if (artSrc !== "") loadImage(artSrc); else requestPaint();
                    onImageLoaded: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d");
                        var w = width, h = height, r = 14;
                        ctx.reset();
                        ctx.save();
                        ctx.beginPath();
                        ctx.moveTo(r, 0); ctx.lineTo(w - r, 0); ctx.quadraticCurveTo(w, 0, w, r);
                        ctx.lineTo(w, h - r); ctx.quadraticCurveTo(w, h, w - r, h);
                        ctx.lineTo(r, h); ctx.quadraticCurveTo(0, h, 0, h - r);
                        ctx.lineTo(0, r); ctx.quadraticCurveTo(0, 0, r, 0);
                        ctx.closePath();
                        ctx.clip();

                        ctx.fillStyle = Theme.surfaceTranslucent;
                        ctx.fillRect(0, 0, w, h);
                        if (artSrc !== "" && isImageLoaded(artSrc)) {
                            ctx.drawImage(artSrc, 0, 0, w, h);
                        }
                        ctx.restore();
                    }
                }

                Text {
                    visible: !mediaWin.player || !mediaWin.player.trackArtUrl
                    anchors.centerIn: parent
                    text: "󰎆"
                    font.family: Theme.fontFamily
                    font.pixelSize: 28
                    color: Theme.accent
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4

                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: mediaWin.player ? (mediaWin.player.identity || "Media") : "No Media"
                    font.family: Theme.fontFamily
                    font.pixelSize: 9
                    font.bold: true
                    color: Theme.accent
                }

                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: mediaWin.player ? (mediaWin.player.trackTitle || "Unknown Title") : "Nothing playing"
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    font.bold: true
                    color: Theme.text
                }

                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: mediaWin.player ? (mediaWin.player.trackArtist || "") : ""
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    color: Theme.textMuted
                }

                Text {
                    visible: mediaWin.player && (mediaWin.player.trackAlbum || "") !== ""
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: mediaWin.player ? (mediaWin.player.trackAlbum || "") : ""
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    color: Qt.rgba(Theme.textMuted.r, Theme.textMuted.g, Theme.textMuted.b, 0.75)
                }
            }
        }

        // Progress Bar
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            Rectangle {
                Layout.fillWidth: true
                height: 5
                radius: 3
                color: Theme.surfaceTranslucent

                Rectangle {
                    width: parent.width * Math.min(1, Math.max(0, mediaWin.curPos / mediaWin.totalLen))
                    height: parent.height
                    radius: 3
                    color: Theme.accent
                    Behavior on width { NumberAnimation { duration: 300 } }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Text { text: mediaWin.fmtTime(mediaWin.curPos); font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted }
                Item { Layout.fillWidth: true }
                Text { text: mediaWin.player && mediaWin.player.length > 0 ? mediaWin.fmtTime(mediaWin.player.length) : "--:--"; font.family: Theme.fontFamily; font.pixelSize: 9; color: Theme.textMuted }
            }
        }

        // Transport Controls: Prev · Play/Pause · Next
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 18

            Rectangle {
                implicitWidth: 36; implicitHeight: 36; radius: 18
                color: prevBtnM.containsMouse ? Theme.surfaceHover : Theme.surfaceTranslucent
                Behavior on color { ColorAnimation { duration: 140 } }
                Text { anchors.centerIn: parent; text: "󰒮"; font.family: Theme.fontFamily; font.pixelSize: 16; color: Theme.text }
                MouseArea {
                    id: prevBtnM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: if (mediaWin.player) mediaWin.player.previous()
                }
            }

            Rectangle {
                implicitWidth: 44; implicitHeight: 44; radius: 22
                color: Theme.accent
                Text {
                    anchors.centerIn: parent
                    text: (mediaWin.player && mediaWin.player.playbackState === MprisPlaybackState.Playing) ? "󰏤" : "󰐊"
                    font.family: Theme.fontFamily; font.pixelSize: 20; color: Theme.bg
                }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: if (mediaWin.player) mediaWin.player.togglePlaying()
                }
            }

            Rectangle {
                implicitWidth: 36; implicitHeight: 36; radius: 18
                color: nextBtnM.containsMouse ? Theme.surfaceHover : Theme.surfaceTranslucent
                Behavior on color { ColorAnimation { duration: 140 } }
                Text { anchors.centerIn: parent; text: "󰒭"; font.family: Theme.fontFamily; font.pixelSize: 16; color: Theme.text }
                MouseArea {
                    id: nextBtnM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: if (mediaWin.player) mediaWin.player.next()
                }
            }
        }
    }
}
