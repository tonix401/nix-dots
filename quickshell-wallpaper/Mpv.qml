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
    // From launch to stop. A stopping mpv takes a moment to exit, and its socket, events and timers
    // must not count for the player meanwhile (they marked a stopped player as shown).
    property bool wanted: false

    // Setting proc.running false and true again at once didn't restart it (the old mpv was still
    // exiting), so a new start waits for the exit.
    function start(file) {
        stop();
        pendingFile = file;
        if (!proc.running)
            launch();
    }

    function launch() {
        const file = pendingFile;
        pendingFile = "";
        wanted = true;
        startedShader = shader;
        // display-resample locks the video to the refresh (it needs display-fps-override here);
        // interpolation blends at the frame boundaries a 30 fps video can't hit evenly on 100 Hz
        const opts = `hwdec=nvdec loop-file=inf no-audio panscan=1.0 video-sync=display-resample interpolation tscale=oversample pause=${paused ? "yes" : "no"} input-ipc-server=${socket}` + (refresh > 0 ? ` display-fps-override=${refresh}` : "") + (shader ? ` glsl-shaders=${shader}` : "");
        proc.command = ["mpvpaper", "-o", opts, output, file];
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
        if (proc.running) {
            proc.running = false;
            killer.restart();
        }
    }

    function send(command) {
        if (!connected || !wanted)
            return;
        link.item.write(JSON.stringify({
            command: command
        }) + "\n");
        link.item.flush();
    }

    onShaderChanged: send(shader ? ["change-list", "glsl-shaders", "set", shader] : ["change-list", "glsl-shaders", "clr", ""])
    onPausedChanged: send(["set_property", "pause", paused])
    onRefreshChanged: if (refresh > 0)
        send(["set_property", "display-fps-override", refresh])

    function message(line) {
        if (!wanted)
            return;
        try {
            const m = JSON.parse(line);
            if (m.event === "playback-restart" && !shown)
                shownDelay.start();
            else if (m.event === "property-change" && m.name === "container-fps")
                videoFps = m.data ?? 0;
        } catch (e) {}
    }

    Process {
        id: proc
        onRunningChanged: if (!running) {
            player.shown = false;
            player.videoFps = 0;
            link.active = false;
            if (player.pendingFile)
                player.launch();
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
                    player.send(player.shader ? ["change-list", "glsl-shaders", "set", player.shader] : ["change-list", "glsl-shaders", "clr", ""]);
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
