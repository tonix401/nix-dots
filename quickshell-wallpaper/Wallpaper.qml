import QtQuick
import QtMultimedia
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs

// One screen's animated wallpaper, drawn as text in three GPU passes. The source (an effect shader or
// a video) renders at 2x4 pixels per glyph cell; the cells pass averages that to one pixel per cell;
// the ascii shader fills the screen in the chosen style (ramp, edges, braille, blocks). Nothing is
// drawn while the desktop is covered (unless `keepPlaying`), and effects tick at `fps` instead of the
// monitor's refresh rate.
// Hidden while off, so awww's image shows. Raw videos (style 4) play in mpvpaper instead: it hands
// NVDEC frames straight to the GPU (~4% CPU at 4K, against 13-23% through Qt), and this window hides.
PanelWindow {
    id: win

    required property var modelData
    property string effect: "" // a shaders/<effect>.frag
    property string videoFile: "" // any video ffmpeg reads; shrunk by prepare-video.sh
    property int fps: 30
    property int colorMode: 0 // 0: palette, 1: the source's colours
    property int style: 0 // 0 ramp, 1 edges, 2 braille, 3 blocks, 4 raw (see shaders/ascii.frag)
    property real gain: 1.25 // brightness
    property string videoDir: "" // prepared in the background by prepare-all.sh
    property int prepareRequest: 0 // bumped to prepare the folder's videos again
    property bool keepPlaying: false // go on while windows cover the desktop, instead of pausing

    readonly property bool active: effect !== "" || videoFile !== ""
    readonly property bool running: active && (keepPlaying || !Covered.covered(screen))
    readonly property bool rawVideo: style === 4 && videoFile !== "" // played by mpvpaper
    readonly property string ramp: " .:-=+*#%@"
    readonly property string atlasGlyphs: ramp + "|/-\\" // the edge glyphs follow the ramp

    // Grid from the screen, not the window: the window's size arrives a moment after it's shown.
    // Even counts, because the h264 copy of a video needs them.
    readonly property int cellW: Math.max(4, Math.round(metrics.advanceWidth("M")))
    readonly property int cellH: Math.max(8, Math.round(metrics.height))
    readonly property int cols: Math.ceil(screen.width / cellW / 2) * 2
    readonly property int rows: Math.ceil(screen.height / cellH / 2) * 2
    // the source's size: 2x4 pixels per cell, one per braille dot
    readonly property int detailW: cols * 2
    readonly property int detailH: rows * 4

    // Videos are prepared at a rate the refresh is a multiple of (50 on 100 Hz, 60 on 120 Hz), so each
    // frame stays on screen equally long; 30 fps on 100 Hz alternates 3 and 4 refreshes and judders.
    readonly property real refresh: Hyprland.monitorFor(screen)?.lastIpcObject?.refreshRate ?? 0
    readonly property int videoFps: Math.round(refresh > 75 ? refresh / 2 : refresh)

    property real time: 0
    // frames left to seed Life at random: on start, and after a hide drops its texture
    property int seedFrames: 2
    property string prepared: "" // the shrunk video; kept while the next one is being prepared
    property string preparedFor: "" // the videoFile `prepared` belongs to
    // Until a picked video is ready, the previous picture stays: the old video keeps playing (its
    // `prepared` isn't cleared) or the last effect keeps animating.
    readonly property bool videoShown: videoFile !== "" && prepared !== ""
    property string lastEffect: ""
    readonly property string shownEffect: effect || (videoShown ? "" : lastEffect)
    readonly property string plainEffect: shownEffect === "life" ? "" : shownEffect // Life has its own loop


    screen: modelData
    visible: active && !rawVideo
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

    Timer {
        interval: Math.round(1000 / Math.max(1, win.fps))
        repeat: true
        running: win.running && win.shownEffect !== ""
        onTriggered: {
            win.time += interval / 1000;
            if (win.seedFrames > 0)
                win.seedFrames--;
            if (life.item)
                life.item.texture.scheduleUpdate(); // one generation per tick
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
    VideoOutput {
        id: videoItem
        visible: win.videoShown
        width: win.detailW
        height: win.detailH
        fillMode: VideoOutput.Stretch
    }
    MediaPlayer {
        id: player
        videoOutput: videoItem
        loops: MediaPlayer.Infinite
        source: win.videoShown ? "file://" + win.prepared : ""
        onSourceChanged: win.syncPlayer()
        onMediaStatusChanged: win.syncPlayer()
    }
    ShaderEffectSource {
        id: source
        width: win.detailW
        height: win.detailH
        sourceItem: win.videoShown ? videoItem : effectItem
        hideSource: true
        smooth: false
        textureSize: Qt.size(win.detailW, win.detailH)
    }

    // ── Life: its own feedback loop, a ShaderEffect reading its last frame ──
    // The texture is recursive but not live, rendered once per tick by the Timer: a live recursive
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

    function syncPlayer() {
        if (!player.source.toString())
            player.stop();
        else if (running && !rawVideo) // a raw video plays in mpvpaper
            player.play();
        else
            player.pause();
    }
    onRunningChanged: {
        syncPlayer();
        mpvPause();
    }

    // ── raw video: mpvpaper on this screen, paused over its IPC socket while the desktop is covered ──
    readonly property string mpvSocket: `${Quickshell.env("XDG_RUNTIME_DIR")}/qs-wallpaper-mpv-${screen.name}.sock`

    // (Re)starts mpvpaper for the current video, or stops it. Not a binding, for the reason prepare() gives.
    function syncMpv() {
        mpv.running = false;
        mpvLink.active = false;
        if (!rawVideo)
            return;
        // display-resample retimes the video to the refresh rate and blends frames (interpolation), as
        // the prepared copies do for the text styles
        mpv.command = ["mpvpaper", "-o", `hwdec=nvdec loop-file=inf no-audio panscan=1.0 video-sync=display-resample interpolation tscale=oversample pause=${running ? "no" : "yes"} input-ipc-server=${mpvSocket}`, screen.name, videoFile];
        mpv.running = true;
    }
    onRawVideoChanged: {
        syncMpv();
        syncPlayer();
    }

    function mpvPause() {
        if (mpvLink.item?.connected) {
            mpvLink.item.write(JSON.stringify({
                command: ["set_property", "pause", !running]
            }) + "\n");
            mpvLink.item.flush();
        }
    }

    Process {
        id: mpv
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
            onConnectionStateChanged: if (connected)
                win.mpvPause()
            onError: mpvLink.active = false
        }
    }
    Timer {
        interval: 300
        repeat: true
        running: mpv.running && !mpvLink.item?.connected
        onTriggered: {
            mpvLink.active = false;
            mpvLink.active = true;
        }
    }

    // The command is set here, not bound: a binding may still hold the old path when this runs.
    function prepare() {
        prep.running = false;
        if (!videoFile) {
            prepared = "";
            preparedFor = "";
            return;
        }
        if (videoFps <= 0)
            return; // runs again once Hyprland has told us the refresh rate
        prep.command = ["bash", Quickshell.shellDir + "/scripts/prepare-video.sh", videoFile, String(detailW), String(detailH), String(screen.width), String(screen.height), String(videoFps)];
        prep.running = true;
    }
    onVideoFileChanged: {
        prepare();
        syncMpv();
    }
    onDetailWChanged: prepare()
    onVideoFpsChanged: prepare()
    onDetailHChanged: prepare()
    Component.onCompleted: {
        prepare();
        syncMpv();
    }

    // ── every video in the folder, prepared ahead of time so a pick starts at once ──
    function prepareAll() {
        if (prepAll.running || !videoDir || videoFps <= 0)
            return;
        prepAll.command = ["bash", Quickshell.shellDir + "/scripts/prepare-all.sh", videoDir, String(detailW), String(detailH), String(screen.width), String(screen.height), String(videoFps)];
        prepAll.running = true;
    }
    onPrepareRequestChanged: prepareAll()
    Process {
        id: prepAll
    }
    Timer {
        interval: 15000 // not during login
        running: true
        onTriggered: win.prepareAll()
    }

    Process {
        id: prep
        stdout: StdioCollector {
            onStreamFinished: {
                const path = text.trim();
                if (path) {
                    win.prepared = path;
                    win.preparedFor = win.videoFile;
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim())
                console.warn("prepare-video:", text.trim())
        }
    }
}
