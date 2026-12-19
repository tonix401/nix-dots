import QtQuick
import QtMultimedia
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs

// One screen's animated wallpaper, drawn as ASCII in two GPU passes. The source (an effect shader or
// a video) renders at one pixel per glyph cell; the ascii shader then fills the screen with the glyph
// matching each cell's brightness. Nothing is drawn while the desktop is covered, and effects tick at
// `fps` instead of the monitor's refresh rate. Hidden while off, so awww's image shows.
PanelWindow {
    id: win

    required property var modelData
    property string effect: "" // a shaders/<effect>.frag
    property string videoFile: "" // any video ffmpeg reads; shrunk by prepare-video.sh
    property int fps: 30
    property int colorMode: 0 // 0: palette, 1: the source's colours

    readonly property bool active: effect !== "" || videoFile !== ""
    readonly property bool running: active && !Covered.covered(screen)
    readonly property string ramp: " .:-=+*#%@"

    // Grid from the screen, not the window: the window's size arrives a moment after it's shown.
    // Even counts, because the h264 copy of a video needs them.
    readonly property int cellW: Math.max(4, Math.round(metrics.advanceWidth("M")))
    readonly property int cellH: Math.max(8, Math.round(metrics.height))
    readonly property int cols: Math.ceil(screen.width / cellW / 2) * 2
    readonly property int rows: Math.ceil(screen.height / cellH / 2) * 2

    property real time: 0
    property string prepared: "" // the shrunk video

    screen: modelData
    visible: active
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
        running: win.running && win.effect !== ""
        onTriggered: win.time += interval / 1000
    }

    // ── glyph atlas: the ramp in one row ──
    // live, though it never changes: a live source re-renders only when its items do, so it costs
    // nothing per frame, and it comes back after hiding the window drops its texture (live: false
    // rendered once and left every glyph blank after the first hide).
    Row {
        id: glyphs
        Repeater {
            model: win.ramp.length
            Text {
                required property int index
                width: win.cellW
                height: win.cellH
                text: win.ramp[index]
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

    // ── source pass, one pixel per cell; drawn under the ascii pass ──
    ShaderEffect {
        id: effectItem
        visible: win.effect !== ""
        width: win.cols
        height: win.rows
        property vector2d grid: Qt.vector2d(win.cols, win.rows)
        property real time: win.time
        property real aspect: win.cellH / win.cellW
        // always a real shader: Qt's default one wants a `source` this item doesn't have
        fragmentShader: Qt.resolvedUrl(`shaders/${win.effect || "rain"}.frag.qsb`)
    }
    VideoOutput {
        id: videoItem
        visible: win.videoFile !== ""
        width: win.cols
        height: win.rows
        fillMode: VideoOutput.Stretch
    }
    MediaPlayer {
        id: player
        videoOutput: videoItem
        loops: MediaPlayer.Infinite
        source: win.videoFile && win.prepared ? "file://" + win.prepared : ""
        onSourceChanged: win.syncPlayer()
        onMediaStatusChanged: win.syncPlayer()
    }
    ShaderEffectSource {
        id: source
        width: win.cols
        height: win.rows
        sourceItem: win.videoFile ? videoItem : effectItem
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
        property real glyphCount: win.ramp.length
        property real time: win.time
        property real scramble: win.effect === "rain" ? 1 : 0
        property real colorMode: win.colorMode
        property real gain: 1.25
        property color background: Colors.background
        property color dim: Colors.dim
        property color mid: Colors.mid
        property color bright: Colors.bright
        property variant source: source
        property variant atlas: atlas
        fragmentShader: Qt.resolvedUrl("shaders/ascii.frag.qsb")
    }

    function syncPlayer() {
        if (!player.source.toString())
            player.stop();
        else if (running)
            player.play();
        else
            player.pause();
    }
    onRunningChanged: syncPlayer()

    // The command is set here, not bound: a binding may still hold the old path when this runs.
    function prepare() {
        prepared = "";
        prep.running = false;
        if (!videoFile)
            return;
        prep.command = ["bash", Quickshell.shellDir + "/scripts/prepare-video.sh", videoFile, String(cols), String(rows), String(screen.width), String(screen.height)];
        prep.running = true;
    }
    onVideoFileChanged: prepare()
    onColsChanged: prepare()
    onRowsChanged: prepare()
    Component.onCompleted: prepare()

    Process {
        id: prep
        stdout: StdioCollector {
            onStreamFinished: win.prepared = text.trim()
        }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim())
                console.warn("prepare-video:", text.trim())
        }
    }
}
