import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    id: root

    function closeAll(except) {
        if (except !== "calendar") calendar.open = false;
        if (except !== "battery") battery.open = false;
        if (except !== "monitor") monitor.open = false;
        if (except !== "themeRgb") themeRgb.open = false;
        if (except !== "home") home.open = false;
        if (except !== "media") media.open = false;
        if (except !== "launcher") launcher.open = false;
        if (except !== "clipboard") clipboard.open = false;
        if (except !== "session") sessionMenu.open = false;
    }

    Bar {
        id: bar
        leftAttached: battery.open
        rightAttached: monitor.open || themeRgb.open || home.open || media.open || notifications.activeNotifs.length > 0
        onToggleCalendar: { closeAll("calendar"); calendar.open = !calendar.open; }
        onToggleBattery: { closeAll("battery"); battery.open = !battery.open; }
        onToggleMonitor: { closeAll("monitor"); monitor.open = !monitor.open; }
        onToggleThemeRgb: { closeAll("themeRgb"); themeRgb.open = !themeRgb.open; }
        onToggleHome: { closeAll("home"); home.open = !home.open; }
        onToggleMedia: { closeAll("media"); media.open = !media.open; }
    }

    CalendarPopup { id: calendar }
    BatteryPanel { id: battery }
    MonitorPanel { id: monitor }
    ThemeRgbPanel { id: themeRgb }
    HomePanel { id: home }
    MediaPanel { id: media }
    Launcher { id: launcher }
    Clipboard { id: clipboard }
    SessionMenu { id: sessionMenu }
    Notifications { id: notifications }
    Osd { id: osd }
    ColorPicker { id: colorPicker }

    IpcHandler {
        target: "shell"

        function launcher() { closeAll("launcher"); launcher.open = !launcher.open; }
        function clipboard() { closeAll("clipboard"); clipboard.open = !clipboard.open; }
        function session() { closeAll("session"); sessionMenu.open = !sessionMenu.open; }
        function hub() { closeAll("home"); home.open = !home.open; }
        function monitor() { closeAll("monitor"); monitor.open = !monitor.open; }
        function themeRgb() { closeAll("themeRgb"); themeRgb.open = !themeRgb.open; }
        function media() { closeAll("media"); media.open = !media.open; }
        function osdVolume() { osd.showVolume(); }
        function osdBrightness() { osd.showBrightness(); }
        function colorPicker() { closeAll(""); colorPicker.startPick(); }
    }
}
