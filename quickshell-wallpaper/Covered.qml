pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland

// Which screens have their desktop hidden by a tiled or fullscreen window (floating windows don't
// count). The wallpaper stops animating there. Same logic as the bar's Desktop.qml.
Singleton {
    id: root

    readonly property var monitors: Hyprland.toplevels.values.reduce((names, t) => {
        const ws = t.workspace, ipc = t.lastIpcObject;
        if (!ws || !ipc || ipc.hidden || (ipc.floating !== false && !ipc.fullscreen))
            return names;
        const special = ws.name.startsWith("special:");
        const monitor = special ? t.monitor : ws.monitor;
        // not ws.active: a fresh instance only gets that after the first workspace event
        const shown = (special ? monitor?.lastIpcObject?.specialWorkspace?.name : monitor?.lastIpcObject?.activeWorkspace?.name) === ws.name;
        if (shown && monitor && !names.includes(monitor.name))
            names.push(monitor.name);
        return names;
    }, [])

    function covered(screen) {
        return monitors.includes(screen?.name);
    }

    // Events come in bursts (opening a window sends several); refresh once they stop.
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            settle.restart();
        }
    }

    Timer {
        id: settle
        interval: 60
        onTriggered: {
            Hyprland.refreshToplevels();
            Hyprland.refreshMonitors();
        }
    }

    Component.onCompleted: {
        Hyprland.refreshToplevels();
        Hyprland.refreshMonitors();
    }
}
