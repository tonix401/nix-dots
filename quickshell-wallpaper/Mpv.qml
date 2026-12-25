import QtQuick
import Quickshell
import Quickshell.Io

// One mpvpaper on one screen, driven over its IPC socket. Wallpaper.qml keeps two of them, so a new
// video starts in the second while the first stays on screen, and the first stops once the new one
// shows: switching never uncovers awww's image underneath.
Item {
    id: player

    required property string output // screen name
    required property string slot // "a" or "b", for the socket name
    property string shader: "" // the text shader file mpv runs; "" for raw
    property bool paused: false
    property real refresh: 0 // the screen's refresh rate (mpv can't measure it through libmpv rendering)

    property bool shown: false // mpv has put up its first frame
    property real videoFps: 0 // the video's own rate
    readonly property bool running: proc.running
    readonly property bool connected: link.item?.connected ?? false
    readonly property string socket: `${Quickshell.env("XDG_RUNTIME_DIR")}/qs-wallpaper-mpv-${output}-${slot}.sock`
    property string startedShader: ""
    property string pendingFile: "" // waits for the previous mpv to exit
    property string pendingOpts: ""
    property string file: "" // what this player plays, from start to stop
    // From launch to stop. A stopping mpv takes a moment to exit, and its socket, events and timers
    // must not count for the player meanwhile (they marked a stopped player as shown).
    property bool wanted: false
    signal died // the mpvpaper exited without being told to

    property var positionCallback: null
    property real askedPos: -1
    property real askedDuration: -1

    // An mpvpaper outlives the Quickshell that started it: one left on this player's socket goes (only
    // older ones: this player may have started its own by the time pkill runs).
    Component.onCompleted: Quickshell.execDetached(["pkill", "--older", "2", "-f", `input-ipc-server=${socket}`])

    // Setting proc.running false and true again at once didn't restart it (the old mpv was still
    // exiting), so a new start waits for the exit.
    // `opts`: more mpv options for this file
    function start(path, opts) {
        stop();
        pendingFile = path;
        pendingOpts = opts ?? "";
        file = path;
        if (!proc.running)
            launch();
    }

    function launch() {
        const path = pendingFile;
        pendingFile = "";
        wanted = true;
        startedShader = shader;
        // display-resample locks the video to the refresh (it needs display-fps-override here);
        // interpolation blends at the frame boundaries a 30 fps video can't hit evenly on 100 Hz;
        // nvdec first (VA-API through nvidia-vaapi-driver fails there), VA-API on Intel (nvdec alone
        // fell back to the CPU there)
        const opts = `hwdec=nvdec,vaapi loop-file=inf no-audio panscan=1.0 video-sync=display-resample interpolation tscale=oversample pause=${paused ? "yes" : "no"} input-ipc-server=${socket}` + (refresh > 0 ? ` display-fps-override=${refresh}` : "") + (shader ? ` glsl-shaders=${shader}` : "") + (pendingOpts ? ` ${pendingOpts}` : "");
        pendingOpts = "";
        proc.command = ["mpvpaper", "-o", opts, output, path];
        proc.running = true;
    }

    // Also cancels this run's timers and drops its socket: a timer firing after the stop marked a
    // stopped player as shown, and the next switch then took the visible video down too early.
    function stop() {
        wanted = false;
        shownDelay.stop();
        fallback.stop();
        link.active = false;
        shown = false;
        videoFps = 0;
        pendingFile = "";
        file = "";
        if (proc.running) {
            proc.running = false;
            killer.restart();
        }
    }

    // The socket's own state: in its connect handler `connected` was still false, and what it sent was lost.
    function send(command, id) {
        if (!link.item?.connected || !wanted)
            return;
        link.item.write(JSON.stringify({
            command: command,
            request_id: id ?? 0
        }) + "\n");
        link.item.flush();
    }
    // Calls back with the playback position and the duration in seconds (0, 0 if mpv can't answer).
    function position(callback) {
        if (!link.item?.connected || !wanted) {
            callback(0, 0);
            return;
        }
        positionCallback = callback;
        askedPos = -1;
        askedDuration = -1;
        send(["get_property", "time-pos"], 3);
        send(["get_property", "duration"], 4);
        positionTimeout.restart();
    }
    function answerPosition() {
        const callback = positionCallback;
        positionCallback = null;
        positionTimeout.stop();
        if (callback)
            callback(Math.max(0, askedPos), Math.max(0, askedDuration));
    }

    function sendShader() {
        send(shader ? ["change-list", "glsl-shaders", "set", shader] : ["change-list", "glsl-shaders", "clr", ""]);
    }

    onShaderChanged: sendShader()
    onPausedChanged: send(["set_property", "pause", paused])
    onRefreshChanged: if (refresh > 0)
        send(["set_property", "display-fps-override", refresh])

    function message(line) {
        if (!wanted)
            return;
        try {
            const m = JSON.parse(line);
            if (m.request_id === 3 || m.request_id === 4) {
                if (m.request_id === 3)
                    askedPos = typeof m.data === "number" ? m.data : 0;
                else
                    askedDuration = typeof m.data === "number" ? m.data : 0;
                if (askedPos >= 0 && askedDuration >= 0)
                    answerPosition();
            } else if (m.event === "playback-restart" && !shown)
                shownDelay.start();
            else if (m.event === "property-change" && m.name === "container-fps")
                videoFps = m.data ?? 0;
        } catch (e) {}
    }

    Process {
        id: proc
        onRunningChanged: if (!running) {
            killer.stop(); // armed for the mpv that just exited, it would kill the next one
            const unexpected = player.wanted && !player.pendingFile;
            player.shown = false;
            player.videoFps = 0;
            link.active = false;
            if (player.pendingFile)
                player.launch();
            else if (unexpected) {
                player.stop();
                player.died();
            }
        }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim())
                console.warn("mpvpaper:", text.trim().slice(-500))
        }
    }

    // Quickshell's Socket can't redial after a failed attempt (as in the bar's Voice.qml), so each
    // attempt gets a fresh one, until mpv has created its socket.
    Loader {
        id: link
        active: false
        onLoaded: item.connected = true
        sourceComponent: Socket {
            path: player.socket
            parser: SplitParser {
                onRead: line => player.message(line)
            }
            onConnectionStateChanged: if (connected && player.wanted) {
                player.send(["observe_property", 1, "container-fps"]);
                player.send(["set_property", "pause", player.paused]);
                if (player.refresh > 0) // in case Hyprland's answer came after mpv started
                    player.send(["set_property", "display-fps-override", player.refresh]);
                if (player.shader !== player.startedShader) // settings changed while mpv was starting
                    player.sendShader();
                fallback.start();
            }
            onError: link.active = false
        }
    }
    Timer {
        interval: 100
        repeat: true
        running: player.wanted && proc.running && !player.connected
        onTriggered: {
            link.active = false;
            link.active = true;
        }
    }
    // An mpvpaper told to stop while it was still starting kept running (and its successor waited
    // forever); whatever hasn't exited after a moment gets SIGKILL.
    Timer {
        id: killer
        interval: 300
        onTriggered: if (proc.running)
            proc.signal(9)
    }
    Timer {
        id: positionTimeout
        interval: 500
        onTriggered: player.answerPosition()
    }
    // playback-restart comes as playback starts; give the first frame time to reach the screen
    Timer {
        id: shownDelay
        interval: 150
        onTriggered: player.shown = true
    }
    // in case no playback-restart comes (not seen, but the old video would stay on forever)
    Timer {
        id: fallback
        interval: 2500
        onTriggered: player.shown = true
    }
}
