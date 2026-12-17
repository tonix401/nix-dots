import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.components

// The voice assistant's floating pieces, with no card behind them (components/VoiceControls.qml): a normal floating
// Hyprland window, shown while the assistant is on or starting (power it with `qs ipc call voice power`,
// SUPER+M). Dragging an empty part of the window asks the compositor to move it (startSystemMove), so
// Hyprland does the moving; the position is read back when the pointer leaves and put back on the next
// start (Settings.voiceX / voiceY). The window rule (float, pinned, no border) is in hypr/windowrules.lua.
FloatingWindow {
    id: root

    readonly property string windowTitle: "voice-assistant"
    readonly property bool wanted: Voice.connected || Voice.starting

    title: windowTitle
    visible: wanted
    color: "transparent"
    readonly property int margin: 16 // room for the pieces' shadows
    implicitWidth: controls.implicitWidth + 2 * margin
    // Fixed height: the chat grows upward inside it, so the cat and the buttons never move
    implicitHeight: 560 + 2 * margin
    // only the pieces take clicks, not the empty space above them
    mask: Region {
        Region {
            item: controls.pieces
        }
        Region {
            item: controls.chatView
        }
        Region {
            item: controls.workingBubble
        }
    }
    minimumSize: Qt.size(implicitWidth, implicitHeight)
    maximumSize: Qt.size(implicitWidth, implicitHeight)

    // The same rule as hypr/windowrules.lua, so the card also works before that is applied. Rules are
    // read when a window maps, so it takes effect from the next time the card appears.
    Component.onCompleted: Quickshell.execDetached(["hyprctl", "eval", `hl.window_rule({ name = "quickshell-voice", match = { title = "^${windowTitle}$" }, float = true, pin = true, no_initial_focus = true, border_size = 0, no_shadow = true, no_blur = true })`])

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

    // No card: the pieces of VoiceControls float on the transparent window. Dragging anywhere that isn't
    // a piece asks the compositor to move it.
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

        x: margin
        y: margin
        width: parent.width - 2 * margin
        height: parent.height - 2 * margin
    }
}
