pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// Volume locks from the sidebar's lock buttons, per device (node name) and remembered across
// restarts. While a device is locked, any change to its volume is undone at once, whoever made it:
// a browser's mic auto gain, the volume keys, the sidebar slider. Mute still works.
Singleton {
    id: root

    property var locks: ({}) // node name -> locked volume

    function locked(node) {
        return !!node && root.locks[node.name] !== undefined;
    }

    function toggle(node) {
        if (!node?.audio)
            return;
        const next = Object.assign({}, root.locks);
        if (root.locked(node))
            delete next[node.name];
        else
            next[node.name] = node.audio.volume;
        root.locks = next;
        state.setText(JSON.stringify(next) + "\n");
    }

    FileView {
        id: state
        path: Quickshell.statePath("volume-locks.json")
        printErrors: false
        blockLoading: true
        onLoaded: {
            try {
                root.locks = JSON.parse(text()) ?? {};
            } catch (e) {}
        }
    }

    // One guard per locked device that is present; a device plugged in later gets one when it appears.
    Variants {
        model: Pipewire.nodes.values.filter(n => n.audio && root.locks[n.name] !== undefined)

        Scope {
            id: guard

            required property PwNode modelData
            readonly property real target: root.locks[modelData.name] ?? 0

            function enforce() {
                const audio = guard.modelData.audio;
                if (guard.modelData.ready && audio && Math.abs(audio.volume - guard.target) > 0.001)
                    audio.volume = guard.target;
            }

            PwObjectTracker {
                objects: [guard.modelData]
            }

            Connections {
                target: guard.modelData.audio
                function onVolumesChanged() {
                    guard.enforce();
                }
            }

            Connections {
                target: guard.modelData
                function onReadyChanged() {
                    guard.enforce();
                }
            }
        }
    }
}
