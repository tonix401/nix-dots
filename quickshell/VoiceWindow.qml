import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.components

// The voice assistant's floating card (controls in components/VoiceControls.qml): a normal floating
// Hyprland window, shown while the assistant is on or starting (power it with `qs ipc call voice power`,
// SUPER+M). Dragging an empty part of the card asks the compositor to move it (startSystemMove), so
// Hyprland does the moving; the position is read back when the pointer leaves and put back on the next
// start (Settings.voiceX / voiceY). The window rule (float, pinned, no border) is in hypr/windowrules.lua.
FloatingWindow {
    id: root

    readonly property string windowTitle: "voice-assistant"
    readonly property bool wanted: Voice.connected || Voice.starting

    title: windowTitle
    visible: wanted
    color: "transparent"
    implicitWidth: 400
    implicitHeight: card.implicitHeight
    minimumSize: Qt.size(implicitWidth, implicitHeight)
    maximumSize: Qt.size(implicitWidth, implicitHeight)

    // The same rule as hypr/windowrules.lua, so the card also works before that is applied. Rules are
    // read when a window maps, so it takes effect from the next time the card appears.
    Component.onCompleted: Quickshell.execDetached(["hyprctl", "eval", `hl.window_rule({ name = "quickshell-voice", match = { title = "^${windowTitle}$" }, float = true, pin = true, no_initial_focus = true, border_size = 0, no_shadow = true })`])

    // Where Hyprland has put the window: [x, y] in layout coordinates.
    function savePosition() {
        locate.running = true;
    }

    onVisibleChanged: {
        if (visible && Settings.voiceX >= 0)
            place.restart();
        else if (!visible)
            savePosition();
    }

    // The window has to be mapped before it can be moved.
    Timer {
        id: place
        interval: 250
        onTriggered: Quickshell.execDetached(["hyprctl", "dispatch", `hl.dsp.window.move({ x = ${Settings.voiceX}, y = ${Settings.voiceY}, window = "title:^${root.windowTitle}$" })`])
    }

    Process {
        id: locate
        command: ["sh", "-c", `hyprctl clients -j | jq -c '.[] | select(.title == "${root.windowTitle}") | .at'`]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const at = JSON.parse(text.trim());
                    if (at[0] !== Settings.voiceX || at[1] !== Settings.voiceY) {
                        Settings.set("voiceX", at[0], false);
                        Settings.set("voiceY", at[1]);
                    }
                } catch (e) {}
            }
        }
    }

    Rectangle {
        id: card

        anchors.fill: parent
        implicitHeight: controls.implicitHeight + 36
        radius: 22
        color: Theme.surface_container_low
        border.width: 1
        border.color: Theme.outline_variant

        MouseArea {
            anchors.fill: parent
            onPressed: root.startSystemMove()
        }

        HoverHandler {
            onHoveredChanged: if (!hovered)
                root.savePosition()
        }

        VoiceControls {
            id: controls

            x: 18
            y: 18
            width: parent.width - 36
        }
    }
}
