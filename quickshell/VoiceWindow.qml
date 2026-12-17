import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.components

// The voice assistant's floating card (controls in components/VoiceControls.qml): above the windows,
// dragged by any empty part of the card, and only there while the assistant is on or starting (power
// it with `qs ipc call voice power`, SUPER+M). It appears on the screen that has focus at that moment
// and stays there; the position is remembered (Settings.voiceX / voiceY, relative to that screen).
PanelWindow {
    id: root

    readonly property int cardWidth: 300
    readonly property bool wanted: Voice.connected || Voice.starting
    property var home: null // the screen it opened on

    screen: home
    visible: wanted && home !== null
    anchors {
        top: true
        left: true
    }
    margins.left: x
    margins.top: y
    implicitWidth: cardWidth
    implicitHeight: card.implicitHeight
    exclusiveZone: 0
    exclusionMode: ExclusionMode.Normal
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "quickshell-voice"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    // Unset (-1) puts it at the top right, under the bar.
    property real x: Settings.voiceX >= 0 ? Settings.voiceX : (home?.width ?? 0) - cardWidth - 16
    property real y: Settings.voiceY >= 0 ? Settings.voiceY : 56

    onWantedChanged: {
        if (wanted && home === null)
            home = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0] ?? null;
        else if (!wanted)
            home = null; // the next start follows the focus again
    }

    Rectangle {
        id: card

        width: parent.width
        implicitHeight: controls.implicitHeight + 24
        radius: 16
        color: Theme.surface_container_low
        border.width: 1
        border.color: Theme.outline_variant

        MouseArea {
            property point grab

            anchors.fill: parent
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.ArrowCursor
            onPressed: mouse => grab = Qt.point(mouse.x, mouse.y)
            onPositionChanged: mouse => {
                if (!pressed || !root.home)
                    return;
                // the window moves with the pointer, so mouse.x is already relative to the new spot
                const x = root.x + mouse.x - grab.x, y = root.y + mouse.y - grab.y;
                Settings.set("voiceX", Math.round(Math.max(0, Math.min(root.home.width - root.width, x))), false);
                Settings.set("voiceY", Math.round(Math.max(0, Math.min(root.home.height - root.height, y))), false);
            }
            onReleased: Settings.save()
        }

        VoiceControls {
            id: controls

            x: 12
            y: 12
            width: parent.width - 24
        }
    }
}
