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

    property real time: 0
    // frames left to seed Life at random: on start, and after a hide drops its texture
    property int seedFrames: 2
    // Until a picked video shows, the last effect keeps animating.
    property string lastEffect: ""
    readonly property string shownEffect: effect ? displayEffect : (videoFile !== "" && !mpvShown ? lastEffect : "")
    // Mapped while an effect shows, and kept mapped under a video that replaced one, so nothing
    // uncovers awww's image. A video picked while off plays without it (mpv alone over awww).
    property bool windowWanted: false
    property bool freshlyMapped: false // the last switch mapped this window (it fades in first)
    readonly property string plainEffect: shownEffect === "life" ? "" : shownEffect // Life has its own loop

    screen: modelData
    visible: active && windowWanted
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
        if (!effect)
            return;
        freshlyMapped = !visible;
        windowWanted = true;
        const next = effect;
        crossfade(() => displayEffect = next);
    }
    onDisplayEffectChanged: {
        seedFrames = 2;
        if (displayEffect)
            lastEffect = displayEffect;
    }
    onStyleChanged: {
        const next = style;
        crossfade(() => displayStyle = next);
    }
    onColorModeChanged: {
        const next = colorMode;
        crossfade(() => displayColorMode = next);
    }

    // ── crossfade for changes inside this window (effect, style, colours) ──
    // Hyprland fades layers, not what one window draws, so: a snapshot of the current frame goes on
    // top, the change happens underneath, and the snapshot fades out.
    // bound until the first crossfade sets them, so a restart starts with the saved settings
    property string displayEffect: effect
    property int displayStyle: style
    property int displayColorMode: colorMode
    property bool snapshotPending: false
    property var pendingChange: null
    function crossfade(change) {
        if (!visible || mpvShown || !displayEffect) { // nothing of this window on screen to fade from
            change();
            return;
        }
        if (pendingChange) // a change still waiting for its snapshot goes in first
            pendingChange();
        pendingChange = change;
        fade.stop();
        snapshot.opacity = 0.001; // barely visible, so it renders (and captures) in the next frame
        snapshot.scheduleUpdate();
        snapshotPending = true;
    }
    function finishCrossfade() {
        const change = pendingChange;
        pendingChange = null;
        snapshot.opacity = 1;
        if (change)
            change();
        fade.restart();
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
        property real cellPx: win.cellH // rain's speeds are in screen px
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
        id: asciiPass
        anchors.fill: parent
        property vector2d size: Qt.vector2d(width, height)
        property vector2d cell: Qt.vector2d(win.cellW, win.cellH)
        property vector2d grid: Qt.vector2d(win.cols, win.rows)
        property real rampCount: win.ramp.length
        property real time: win.time
        property real scramble: win.shownEffect === "rain" ? 1 : 0
        property real colorMode: win.displayColorMode
        property real gain: win.gain
        property real style: win.displayStyle
        property color background: Colors.background
        property color dim: Colors.dim
        property color mid: Colors.mid
        property color bright: Colors.bright
        property variant cells: cells
        property variant detail: win.detailTexture
        property variant atlas: atlas
        fragmentShader: Qt.resolvedUrl("shaders/ascii.frag.qsb")
    }

    ShaderEffectSource {
        id: snapshot
        anchors.fill: parent
        z: 10
        sourceItem: asciiPass
        live: false
        hideSource: false
        opacity: 0
        visible: opacity > 0
    }
    NumberAnimation {
        id: fade
        target: snapshot
        property: "opacity"
        from: 1
        to: 0
        duration: 450
        easing.type: Easing.InOutQuad
    }

    // ── awww: the theme's background colour while an animated wallpaper covers it ──
    // Then any gap during a switch shows that colour rather than the image. Switched off, awww gets
    // its image back (the menu also sets one when picking a static wallpaper).
    readonly property bool covering: active && (visible || mpvShown)
    onCoveringChanged: if (covering)
        awwwClear.restart()
    Connections {
        target: Colors
        function onBackgroundChanged() {
            if (win.covering)
                awwwClear.restart();
        }
    }
    Timer {
        id: awwwClear
        interval: 800 // once the wallpaper has faded in over awww
        onTriggered: if (win.covering)
            Quickshell.execDetached(["awww", "clear", "-o", win.screen.name, String(Colors.background).slice(1, 7)])
    }

    // ── videos: mpvpaper on this screen, two players so switching never uncovers awww ──
    // A new video starts in the free player, on top of whatever shows; the old player stops once the
    // new one's first frame is up. This window stays mapped underneath a video (paused, so it costs
    // nothing) and draws an effect before mpv stops when switching back.
    readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR")
    property string shaderFile: "" // the text shader mpv should run; "" for raw
    property int shaderSeq: 0 // a new file name per settings change, so mpv reads it again
    property var onScreen: null // the player showing the video
    property var incoming: null // the player starting the next one
    property bool startPending: false // `incoming` starts once its shader is written
    readonly property bool mpvShown: onScreen !== null && onScreen.shown
    readonly property real videoFps: (onScreen ?? incoming)?.videoFps ?? 0

    Mpv {
        id: mpvA
        output: win.screen.name
        slot: "a"
        shader: win.shaderFile
        paused: !win.running
        refresh: win.refresh
        onShownChanged: if (shown)
            win.promote(mpvA)
    }
    Mpv {
        id: mpvB
        output: win.screen.name
        slot: "b"
        shader: win.shaderFile
        paused: !win.running
        refresh: win.refresh
        onShownChanged: if (shown)
            win.promote(mpvB)
    }

    // The incoming player's first frame is up: it takes over. Hyprland fades the new layer in
    // (layersIn, ~400 ms), so the old one stops only once that's done, unseen underneath: a crossfade.
    property var retiring: null
    function promote(player) {
        if (player !== incoming)
            return;
        const old = onScreen;
        onScreen = player;
        incoming = null;
        if (old && old !== player) {
            retiring = old;
            retire.restart();
        }
    }
    Timer {
        id: retire
        interval: 500
        onTriggered: {
            // unless a newer switch took that player in the meantime
            if (win.retiring && win.retiring !== win.onScreen && win.retiring !== win.incoming)
                win.retiring.stop();
            win.retiring = null;
        }
    }

    function stopVideos() {
        effectFramePending = false;
        mpvA.stop();
        mpvB.stop();
        onScreen = null;
        incoming = null;
        startPending = false;
    }

    // everything the generated shader depends on
    readonly property string shaderSettings: JSON.stringify([style, colorMode, gain, String(Colors.background), String(Colors.dim), String(Colors.mid), String(Colors.bright), cellW, cellH, cols, rows])
    onShaderSettingsChanged: if (videoFile)
        writeShader()

    function syncVideo() {
        if (!videoFile) {
            // back to an effect: mpv stops once this window has a frame of it up; off: awww shows
            if (active) {
                effectFramePending = true;
                stopAnyway.restart();
            } else {
                stopVideos();
            }
            return;
        }
        effectFramePending = false;
        stopAnyway.stop();
        incoming = onScreen === mpvA ? mpvB : mpvA;
        incoming.stop();
        startPending = true;
        writeShader();
    }
    onVideoFileChanged: syncVideo()
    onActiveChanged: if (!active) {
        stopVideos();
        windowWanted = false;
        awwwClear.stop();
        Quickshell.execDetached(["awww", "restore", "-o", screen.name]);
    }
    Component.onCompleted: {
        windowWanted = effect !== "";
        syncVideo();
    }

    // A fixed wait wasn't enough: a window mapping afresh took over a second for its first frame
    // (pipeline, shaders, glyph atlas), and awww showed in between. So wait for a swapped frame.
    property bool effectFramePending: false
    Connections {
        target: win.contentItem?.Window?.window ?? null
        function onFrameSwapped() {
            if (win.effectFramePending) {
                win.effectFramePending = false;
                stopAfterSwap.start();
            }
            if (win.snapshotPending) {
                win.snapshotPending = false;
                win.finishCrossfade();
            }
        }
    }
    Timer {
        id: stopAfterSwap
        // the compositor shows the frame on its next refresh; a window mapped afresh fades in first
        interval: win.freshlyMapped ? 500 : 50
        onTriggered: {
            win.stopVideos();
            stopAnyway.stop();
        }
    }
    Timer {
        id: stopAnyway
        interval: 2000 // if no frame comes
        onTriggered: {
            win.effectFramePending = false;
            win.stopVideos();
        }
    }

    // Writes the text shader for the current settings (none for raw), then hands it over: the players
    // take `shaderFile` (a running mpv swaps it over IPC), and a pending start goes ahead with it.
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
        if (startPending && incoming && videoFile) {
            startPending = false;
            incoming.start(videoFile);
        }
    }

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
}
