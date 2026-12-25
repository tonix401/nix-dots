import QtQuick
import Quickshell.Io
import qs

// Blinking red dot while a T3 Code agent is running on nixbox (nixtop runs no T3 since 2026-12-25). It serves
// {"running": N} on port 3774 (nixos/home.nix t3-status); an unreachable machine counts as idle.
Item {
    id: root

    readonly property var hosts: ["nixbox"]
    property var counts: ({})
    readonly property bool active: Object.values(counts).some(n => n > 0)

    visible: active
    width: active ? 18 : 0
    height: Theme.barHeight

    Repeater {
        model: root.hosts

        Item {
            id: poll
            required property string modelData

            Process {
                id: proc
                // The hostname can resolve to a local or IPv6 address the status server doesn't listen on, so ask tailscale for the IPv4.
                command: ["sh", "-c", `curl -s -m 2 http://$(tailscale ip -4 ${poll.modelData}):3774/`]
                stdout: StdioCollector {
                    onStreamFinished: {
                        let n = 0;
                        try {
                            n = JSON.parse(text).running;
                        } catch (e) {}
                        root.counts = Object.assign({}, root.counts, {
                            [poll.modelData]: n
                        });
                    }
                }
            }

            Timer {
                interval: 5000
                running: true
                repeat: true
                triggeredOnStart: true
                onTriggered: if (!proc.running)
                    proc.running = true
            }
        }
    }

    Rectangle {
        id: dot
        anchors.centerIn: parent
        width: 8
        height: 8
        radius: 4
        color: "#ff1a1a"

        SequentialAnimation on opacity {
            running: root.active
            loops: Animation.Infinite
            NumberAnimation {
                to: 0.2
                duration: 600
            }
            NumberAnimation {
                to: 1
                duration: 600
            }
        }
    }
}
