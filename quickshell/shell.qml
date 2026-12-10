import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    id: root

    function closeAll(except) {
        if (except !== "calendar") calendar.open = false;
        if (except !== "battery") battery.open = false;
        if (except !== "monitor") monitor.open = false;
        if (except !== "themes") wallCarousel.open = false;
        if (except !== "home") home.open = false;
        if (except !== "media") media.open = false;
        if (except !== "ai") ai.open = false;
        if (except !== "launcher") launcher.open = false;
        if (except !== "clipboard") clipboard.open = false;
        if (except !== "session") sessionMenu.open = false;
    }

    Bar {
        id: bar
        leftAttached: battery.open
        rightAttached: monitor.open || home.open || media.open || ai.open || notifications.activeNotifs.length > 0
        onToggleCalendar: { closeAll("calendar"); calendar.open = !calendar.open; }
        onToggleBattery: { closeAll("battery"); battery.open = !battery.open; }
        onToggleMonitor: { closeAll("monitor"); monitor.open = !monitor.open; }
        onToggleHome: { closeAll("home"); home.open = !home.open; }
        onToggleMedia: { closeAll("media"); media.open = !media.open; }
        onToggleAi: { closeAll("ai"); ai.open = !ai.open; }
    }

    CalendarPopup { id: calendar }
    BatteryPanel { id: battery }
    MonitorPanel { id: monitor }
    WallpaperCarousel { id: wallCarousel }
    HomePanel {
        id: home
        onOpenThemes: {
            closeAll("themes");
            wallCarousel.open = true;
        }
    }
    MediaPanel { id: media }
    AiPanel { id: ai }
    Launcher { id: launcher }
    Clipboard { id: clipboard }
    SessionMenu { id: sessionMenu }
    Notifications { id: notifications }
    Osd { id: osd }
    ColorPicker { id: colorPicker }
    RegionSelect { id: regionSelect }

    IpcHandler {
        target: "shell"

        function launcher() { closeAll("launcher"); launcher.open = !launcher.open; }
        function clipboard() { closeAll("clipboard"); clipboard.open = !clipboard.open; }
        function session() { closeAll("session"); sessionMenu.open = !sessionMenu.open; }
        function hub() { closeAll("home"); home.open = !home.open; }
        function monitor() { closeAll("monitor"); monitor.open = !monitor.open; }
        function calendar() { closeAll("calendar"); calendar.open = !calendar.open; }
        function themes() { closeAll("themes"); wallCarousel.open = !wallCarousel.open; }
        function media() { closeAll("media"); media.open = !media.open; }
        function ai() { closeAll("ai"); ai.open = !ai.open; }
        function osdVolume() { osd.showVolume(); }
        function osdBrightness() { osd.showBrightness(); }
        function mediaAction(act: string): void { bar.showMediaAction(act); }
        function colorPicker() { closeAll(""); colorPicker.startPick(); }
        function regionShot() { closeAll(""); regionSelect.start("shot"); }
        function regionOcr() { closeAll(""); regionSelect.start("ocr"); }
    }
}
