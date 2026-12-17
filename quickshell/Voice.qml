pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Link to the voice assistant daemon (~/git/voice-assistant): JSON state lines come in over its unix
// socket, one-word commands go out. `power()` starts the daemon when it isn't running and quits it
// otherwise, which frees the models and the GPU.
Singleton {
    id: root

    readonly property string path: Quickshell.env("XDG_RUNTIME_DIR") + "/voice-assistant.sock"
    readonly property string dir: Quickshell.env("HOME") + "/git/voice-assistant"

    readonly property bool connected: link.item?.connected ?? false
    property bool starting: false // launched by us, socket not up yet
    property string state: "off" // loading | listening | thinking | speaking | error
    property bool muted: false
    property string heard: ""
    property string reply: ""
    property real level: 0

    function send(cmd) {
        if (!connected)
            return;
        link.item.write(cmd + "\n");
        link.item.flush();
    }

    function power() {
        if (connected) {
            send("quit");
        } else if (!starting) {
            starting = true;
            Quickshell.execDetached(["sh", "-c", `cd '${dir}' && exec ./run.sh >> state/log 2>&1`]);
            giveUp.restart();
        }
    }

    onConnectedChanged: {
        if (connected) {
            starting = false;
            giveUp.stop();
        } else {
            state = "off";
            heard = reply = "";
            level = 0;
        }
    }

    function handle(line) {
        try {
            const s = JSON.parse(line);
            state = s.state;
            muted = s.muted;
            heard = s.heard;
            reply = s.reply;
            level = s.level;
        } catch (e) {}
    }

    // Quickshell's Socket can't redial after a failed attempt, so every attempt gets a fresh one.
    Loader {
        id: link

        active: false
        onLoaded: item.connected = true // dial once `item` is set: a unix connect can finish synchronously

        sourceComponent: Socket {
            path: root.path
            parser: SplitParser {
                onRead: line => root.handle(line)
            }
            onError: link.active = false
        }
    }

    // Dials while the daemon is coming up, and now and then to notice one started from a terminal.
    Timer {
        interval: root.starting ? 1000 : 5000
        running: !root.connected && (root.starting || Sidebar.open)
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            link.active = false;
            link.active = true;
        }
    }

    // Loading the models takes a while the first time (downloads).
    Timer {
        id: giveUp
        interval: 120000
        onTriggered: root.starting = false
    }
}
