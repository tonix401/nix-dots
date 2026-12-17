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
    property bool bargein: true
    property string language: "" // en | zh | de
    property string voice: ""
    property var voices: []
    // The card's cat (VoiceCat.qml): the emotion the model tagged ("" = none), motions as an event
    // (motionSeq counts them), and [active, open, wide, round] of the voice being heard.
    property string emotion: ""
    property string motion: ""
    property int motionSeq: 0
    property var mouth: [0, 0, 0, 0]
    property bool hearing: false // the mic is picking up speech right now
    property string activity: "" // what it does while silent (a tool call), e.g. "Searching the web"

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
            heard = reply = language = voice = "";
            voices = [];
            level = 0;
            emotion = motion = "";
            mouth = [0, 0, 0, 0];
            hearing = false;
            activity = "";
        }
    }

    function handle(line) {
        try {
            const s = JSON.parse(line);
            state = s.state;
            muted = s.muted;
            bargein = s.bargein;
            heard = s.heard;
            reply = s.reply;
            level = s.level;
            language = s.language;
            voice = s.voice;
            emotion = s.emotion ?? "";
            motion = s.motion ?? "";
            motionSeq = s.motion_seq ?? 0;
            mouth = s.mouth ?? [0, 0, 0, 0];
            hearing = s.hearing ?? false;
            activity = s.activity ?? "";
            if (s.voices.length !== voices.length)
                voices = s.voices;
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

    // Dials while the daemon is coming up, and every few seconds otherwise, to notice one started from a terminal.
    Timer {
        interval: root.starting ? 1000 : 5000
        running: !root.connected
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
