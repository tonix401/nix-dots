import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs

// One screen's animated wallpaper. Effects are drawn here as text in three GPU passes: the effect
// shader renders at 2x4 pixels per glyph cell, the cells pass averages that to one pixel per cell, and
// the ascii shader fills the screen in the chosen style (ramp, edges, braille, blocks, raw). Nothing
// is drawn while the desktop is covered (unless `keepPlaying`), and effects step on every nth display
// frame, so they run at a whole fraction of the refresh rate (`appliedFps`). Hidden while off, so
// awww's image shows.
//
// Videos play in mpvpaper instead, in every style: NVDEC hands frames straight to the GPU, display-
// resample locks them to the refresh, and the text styles run as an mpv user shader (generated from
// shaders/mpv-ascii.glsl.in). Qt's player timed frames by the system clock, which drifted against the
// display and stuttered about once a minute. This window hides once mpv shows the video.
PanelWindow {
    id: win

    required property var modelData
    property string effect: "" // a shaders/<effect>.frag
    property string videoFile: "" // any video mpv plays
    property real fps: 30 // wanted; effects run at the nearest whole fraction of the refresh
    property int colorMode: 0 // 0: palette, 1: the source's colours
    property int style: 0 // 0 ramp, 1 edges, 2 braille, 3 blocks, 4 raw (see shaders/ascii.frag)
    property real gain: 1.25 // brightness
    property bool keepPlaying: false // go on while windows cover the desktop, instead of pausing

    readonly property bool active: effect !== "" || videoFile !== ""
    readonly property bool running: active && (keepPlaying || !Covered.covered(screen))
    readonly property string ramp: " .:-=+*#%@"
    readonly property string atlasGlyphs: ramp + "|/-\\" // the edge glyphs follow the ramp

    // Grid from the screen, not the window: the window's size arrives a moment after it's shown.
    readonly property int cellW: Math.max(4, Math.round(metrics.advanceWidth("M")))
    readonly property int cellH: Math.max(8, Math.round(metrics.height))
    readonly property int cols: Math.ceil(screen.width / cellW / 2) * 2
    readonly property int rows: Math.ceil(screen.height / cellH / 2) * 2
    // the source's size: 2x4 pixels per cell, one per braille dot
    readonly property int detailW: cols * 2
    readonly property int detailH: rows * 4

    // Effects step every `frameDivisor` display frames: a timer at 30 or 60 fps drifts against 100 Hz
    // and holds some frames longer than others, the judder videos had.
    readonly property real refresh: Hyprland.monitorFor(screen)?.lastIpcObject?.refreshRate ?? 0
    readonly property int frameDivisor: refresh > 0 ? Math.max(1, Math.round(refresh / Math.max(1, fps))) : 1
    readonly property real appliedFps: refresh > 0 ? refresh / frameDivisor : fps
    property real videoFps: 0 // the playing video's own rate, from mpv

    property real time: 0
    // frames left to seed Life at random: on start, and after a hide drops its texture
    property int seedFrames: 2
    // Until a picked video shows, the last effect keeps animating.
    property string lastEffect: ""
    readonly property string shownEffect: effect || (videoFile !== "" && !mpvShown ? lastEffect : "")
    readonly property string plainEffect: shownEffect === "life" ? "" : shownEffect // Life has its own loop

    screen: modelData
    visible: active && !(videoFile !== "" && mpvShown)
    color: Colors.background
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.namespace: "quickshell-wallpaper"
    exclusionMode: ExclusionMode.Ignore
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    mask: Region {}

    FontMetrics {
        id: metrics
        font.family: "JetBrainsMono Nerd Font"
        font.pixelSize: 15
    }

    FrameAnimation {
        property int frames: 0

        running: win.running && win.shownEffect !== ""
        onTriggered: {
            if (++frames % win.frameDivisor !== 0)
                return;
            win.time += win.refresh > 0 ? win.frameDivisor / win.refresh : frameTime;
            if (win.seedFrames > 0)
                win.seedFrames--;
            if (life.item)
                life.item.texture.scheduleUpdate(); // one generation per step
        }
    }
    onEffectChanged: {
        seedFrames = 2;
        if (effect)
            lastEffect = effect;
    }
    onVisibleChanged: if (visible)
        seedFrames = 2

    // ── glyph atlas: the ramp and the edge glyphs in one row ──
    // live, though it never changes: a live source re-renders only when its items do, so it costs
    // nothing per frame, and it comes back after hiding the window drops its texture (live: false
    // rendered once and left every glyph blank after the first hide).
    Row {
        id: glyphs
        Repeater {
            model: win.atlasGlyphs.length
            Text {
                required property int index
                width: win.cellW
                height: win.cellH
                text: win.atlasGlyphs[index]
                color: "white"
                font: metrics.font
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
        }
    }
    ShaderEffectSource {
        id: atlas
        width: glyphs.width
        height: win.cellH
        sourceItem: glyphs
        hideSource: true
        smooth: false
        textureSize: Qt.size(glyphs.width, win.cellH)
    }

    // ── source pass, 2x4 pixels per cell; drawn under the ascii pass ──
    ShaderEffect {
        id: effectItem
        visible: win.plainEffect !== ""
        width: win.detailW
        height: win.detailH
        property vector2d grid: Qt.vector2d(win.cols, win.rows)
        property real time: win.time
        property real aspect: win.cellH / win.cellW
        // always a real shader: Qt's default one wants a `source` this item doesn't have
        fragmentShader: Qt.resolvedUrl(`shaders/${win.plainEffect || "rain"}.frag.qsb`)
    }
    ShaderEffectSource {
        id: source
        width: win.detailW
        height: win.detailH
        sourceItem: effectItem
        hideSource: true
        smooth: false
        textureSize: Qt.size(win.detailW, win.detailH)
    }

    // ── Life: its own feedback loop, a ShaderEffect reading its last frame ──
    // The texture is recursive but not live, rendered once per step (FrameAnimation): a live recursive
    // source repaints every display frame, even with the desktop covered (6.5% CPU for nothing). It
    // only exists while Life runs, because toggling `recursive` off again froze the texture.
    Loader {
        id: life
        active: win.shownEffect === "life"
        sourceComponent: Item {
            property alias texture: feedback

            ShaderEffect {
                id: lifeItem
                width: win.detailW
                height: win.detailH
                property vector2d grid: Qt.vector2d(win.cols, win.rows)
                property real time: win.time
                property real seed: win.seedFrames > 0 ? 1 : 0
                property variant prev: feedback
                fragmentShader: Qt.resolvedUrl("shaders/life.frag.qsb")
            }
            ShaderEffectSource {
                id: feedback
                width: win.detailW
                height: win.detailH
                sourceItem: lifeItem
                recursive: true
                live: false
                hideSource: true
                smooth: false
                textureSize: Qt.size(win.detailW, win.detailH)
            }
        }
    }
    readonly property Item detailTexture: life.item ? life.item.texture : source

    // ── cells pass: one pixel per cell, for the ramp and edge styles ──
    ShaderEffect {
        id: cellsItem
        width: win.cols
        height: win.rows
        property vector2d grid: Qt.vector2d(win.cols, win.rows)
        property variant detail: win.detailTexture
        fragmentShader: Qt.resolvedUrl("shaders/cells.frag.qsb")
    }
    ShaderEffectSource {
        id: cells
        width: win.cols
        height: win.rows
        sourceItem: cellsItem
        hideSource: true
        smooth: false
        textureSize: Qt.size(win.cols, win.rows)
    }

    // ── ascii pass ──
    ShaderEffect {
        anchors.fill: parent
        property vector2d size: Qt.vector2d(width, height)
        property vector2d cell: Qt.vector2d(win.cellW, win.cellH)
        property vector2d grid: Qt.vector2d(win.cols, win.rows)
        property real rampCount: win.ramp.length
        property real time: win.time
        property real scramble: win.shownEffect === "rain" ? 1 : 0
        property real colorMode: win.colorMode
        property real gain: win.gain
        property real style: win.style
        property color background: Colors.background
        property color dim: Colors.dim
        property color mid: Colors.mid
        property color bright: Colors.bright
        property variant cells: cells
        property variant detail: win.detailTexture
        property variant atlas: atlas
        fragmentShader: Qt.resolvedUrl("shaders/ascii.frag.qsb")
    }

    // ── videos: mpvpaper on this screen, driven over its IPC socket ──
    readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR")
    readonly property string mpvSocket: `${runtimeDir}/qs-wallpaper-mpv-${screen.name}.sock`
    readonly property bool mpvConnected: mpvLink.item?.connected ?? false
    property bool mpvShown: false // mpv has had time to put up its first frame
    property string shaderFile: "" // the text shader mpv should run; "" for raw
    property string startedShader: "" // the one mpv was started with
    property int shaderSeq: 0 // a new file name per settings change, so mpv reads it again
    // mpv can't measure the refresh through mpvpaper's libmpv rendering, and without it display-resample
    // stays off and frames follow the system clock (the drift Qt's player had); so it gets told
    onRefreshChanged: if (refresh > 0)
        mpvSend(["set_property", "display-fps-override", refresh])

    // everything the generated shader depends on
    readonly property string shaderSettings: JSON.stringify([style, colorMode, gain, String(Colors.background), String(Colors.dim), String(Colors.mid), String(Colors.bright), cellW, cellH, cols, rows])
    onShaderSettingsChanged: if (videoFile)
        writeShader()

    // A new video goes into the running mpv (its last frame stays up until the new one shows), or
    // starts mpv once the shader for it is written.
    function syncVideo() {
        if (!videoFile) {
            mpv.running = false;
            videoFps = 0;
            return;
        }
        if (mpvConnected)
            mpvSend(["loadfile", videoFile]);
        else if (!mpv.running)
            writeShader();
    }
    onVideoFileChanged: syncVideo()
    Component.onCompleted: syncVideo()

    // Writes the text shader for the current settings (none for raw), then hands it over: to mpv
    // if it is running, else by starting it.
    function writeShader() {
        if (style === 4) {
            useShader("");
            return;
        }
        shaderSeq++;
        gen.running = false;
        gen.command = ["bash", Quickshell.shellDir + "/scripts/mpv-shader.sh", `${runtimeDir}/qs-wallpaper-${screen.name}-${shaderSeq}.glsl`, String(cellW), String(cellH), String(cols), String(rows), atlasGlyphs, String(ramp.length), String(style), String(colorMode), gain.toFixed(3), String(Colors.background), String(Colors.dim), String(Colors.mid), String(Colors.bright)];
        gen.running = true;
    }

    function useShader(path) {
        shaderFile = path;
        if (mpvConnected)
            mpvSend(path ? ["change-list", "glsl-shaders", "set", path] : ["change-list", "glsl-shaders", "clr", ""]);
        else if (!mpv.running && videoFile)
            startMpv();
    }

    function startMpv() {
        startedShader = shaderFile;
        // display-resample retimes the video to the refresh rate; interpolation blends at the frame
        // boundaries a 30 fps video can't hit evenly on 100 Hz
        const opts = `hwdec=nvdec loop-file=inf no-audio panscan=1.0 video-sync=display-resample interpolation tscale=oversample pause=${running ? "no" : "yes"} input-ipc-server=${mpvSocket}` + (refresh > 0 ? ` display-fps-override=${refresh}` : "") + (shaderFile ? ` glsl-shaders=${shaderFile}` : "");
        mpv.command = ["mpvpaper", "-o", opts, screen.name, videoFile];
        mpv.running = true;
    }

    function mpvSend(command) {
        if (!mpvConnected)
            return;
        mpvLink.item.write(JSON.stringify({
            command: command
        }) + "\n");
        mpvLink.item.flush();
    }
    onRunningChanged: mpvSend(["set_property", "pause", !running])

    Process {
        id: gen
        stdout: StdioCollector {
            onStreamFinished: if (text.trim())
                win.useShader(text.trim())
        }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim())
                console.warn("mpv-shader:", text.trim())
        }
    }

    Process {
        id: mpv
        onRunningChanged: if (!running) {
            win.mpvShown = false;
            mpvLink.active = false;
        }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim())
                console.warn("mpvpaper:", text.trim().slice(-500))
        }
    }

    // Quickshell's Socket can't redial after a failed attempt (as in the bar's Voice.qml), so each
    // attempt gets a fresh one, until mpv has created its socket.
    Loader {
        id: mpvLink
        active: false
        onLoaded: item.connected = true
        sourceComponent: Socket {
            path: win.mpvSocket
            parser: SplitParser {
                onRead: line => win.mpvMessage(line)
            }
            onConnectionStateChanged: if (connected) {
                win.mpvSend(["observe_property", 1, "container-fps"]); // the video's own rate, for the menu
                win.mpvSend(["set_property", "pause", !win.running]);
                if (win.refresh > 0) // in case Hyprland's answer came after mpv started
                    win.mpvSend(["set_property", "display-fps-override", win.refresh]);
                if (win.shaderFile !== win.startedShader) // settings changed while mpv was starting
                    win.useShader(win.shaderFile);
                shown.start();
            }
            onError: mpvLink.active = false
        }
    }
    Timer {
        interval: 300
        repeat: true
        running: mpv.running && !win.mpvConnected
        onTriggered: {
            mpvLink.active = false;
            mpvLink.active = true;
        }
    }
    function mpvMessage(line) {
        try {
            const m = JSON.parse(line);
            if (m.event === "property-change" && m.name === "container-fps")
                videoFps = m.data ?? 0;
        } catch (e) {}
    }

    Timer {
        id: shown
        interval: 500 // mpv's socket is up a moment before its first frame
        onTriggered: win.mpvShown = true
    }
}
