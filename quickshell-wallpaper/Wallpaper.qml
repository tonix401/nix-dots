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
// display and stuttered about once a minute. The text styles play a copy scaled down to the detail grid,
// which looks the same through the shader at a fraction of the decoding. This window hides once mpv
// shows the video.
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
    property int cellSize: 15 // the glyphs' font size in px; the grid follows

    readonly property bool active: effect !== "" || videoFile !== ""
    readonly property bool running: active && (keepPlaying || !Covered.covered(screen))
    readonly property string ramp: " .:-=+*#%@"
    readonly property string atlasGlyphs: ramp + "|/-\\" // the edge glyphs follow the ramp

    // Grid from the screen, not the window: the window's size arrives a moment after it's shown.
    // advanceWidth() is a call, not a property: naming the size makes the binding follow it (it was stuck
    // at the default font's width)
    readonly property int cellW: Math.max(4, Math.round(metrics.font.pixelSize > 0 ? metrics.advanceWidth("M") : 0))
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
        font.pixelSize: win.displayCellSize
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
        crossfade(() => displayEffect = effect);
    }
    onDisplayEffectChanged: {
        seedFrames = 2;
        if (displayEffect)
            lastEffect = displayEffect;
    }
    onStyleChanged: {
        crossfade(() => displayStyle = style);
    }
    onColorModeChanged: {
        crossfade(() => displayColorMode = colorMode);
    }
    onCellSizeChanged: {
        crossfade(() => displayCellSize = cellSize);
    }
    // a new grid gives Life's feedback texture a new size, blank: seed it again
    onColsChanged: seedFrames = 2
    onRowsChanged: seedFrames = 2

    // ── crossfade for changes inside this window (effect, style, colours, cell size) ──
    // Hyprland fades layers, not what one window draws, so: a snapshot of the current frame goes on
    // top, the change happens underneath, and the snapshot fades out.
    // bound until the first crossfade sets them, so a restart starts with the saved settings
    property string displayEffect: effect
    property int displayStyle: style
    property int displayColorMode: colorMode
    property int displayCellSize: cellSize
    property bool snapshotPending: false
    property var pendingChange: null
    // The changes read the current values when they run, so a late one can't undo a newer setting.
    function crossfade(change) {
        if (!visible || mpvShown || !displayEffect) { // nothing of this window on screen to fade from
            if (pendingChange) // one still waiting for a snapshot (no frame came, e.g. under fullscreen)
                pendingChange();
            pendingChange = null;
            snapshotPending = false;
            snapshot.opacity = 0;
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
    property string textShader: "" // the newest text shader file (kept for a scaled copy while raw)
    property string textShaderFor: "" // the `shaderSettings` it was written for
    // a new file name per settings change, so mpv reads it again; from the clock, so a restart doesn't reuse one
    property int shaderSeq: Date.now() % 1000000000
    property bool genAgain: false // settings changed while the generator ran
    property string genFailedFor: "" // the settings the generator last failed on
    property var onScreen: null // the player showing the video
    property var incoming: null // the player starting the next one
    property bool startPending: false // `incoming` starts once a shader for the current settings is written
    property string pendingFile: "" // the file it starts
    property bool awaitingPosition: false // `incoming` waits for the on-screen player's position
    readonly property bool mpvShown: onScreen !== null && onScreen.shown
    readonly property real videoFps: (onScreen ?? incoming)?.videoFps ?? 0

    // The text styles play a copy scaled to the detail grid (scripts/scale-video.sh), made on first use
    // per video and cell size; the original plays until it's ready. Raw plays the original.
    readonly property string scaledDir: Quickshell.env("HOME") + "/.cache/box-dots/wallpaper-videos/scaled/"
    // the name and a hash of the whole path: foo.mp4 and foo.webm, or foo and foo-bar, don't share copies
    readonly property string scaledPrefix: videoFile ? `${scaledDir}${videoFile.replace(/^.*\//, "").replace(/\.[^.]*$/, "")}-${Qt.md5(videoFile).slice(0, 8)}-` : ""
    // "s": made at the screen's shape (the copies before it were zoomed in)
    readonly property string scaledFile: videoFile ? `${scaledPrefix}${detailW}x${detailH}s.mp4` : ""
    // A new video or a switch between raw and text syncs at once; a new grid (cell size) once it has
    // settled, so stepping through sizes doesn't start a transcode for each.
    readonly property string videoKey: videoFile ? JSON.stringify([videoFile, style === 4]) : ""
    property string syncedScaled: "" // the scaledFile the last sync asked for
    property bool scaleAgain: false
    onVideoKeyChanged: {
        retryDelay = 3000;
        syncVideo();
    }
    onScaledFileChanged: if (videoFile && scaledFile !== syncedScaled)
        gridSettle.restart()
    Timer {
        id: gridSettle
        interval: 1000
        onTriggered: if (win.scaledFile !== win.syncedScaled)
            win.syncVideo()
    }

    // In raw, a player of an original shows it as it is. A scaled copy always runs the text shader, also
    // while it fades out after a switch to raw (as it is, it's a blurry thumbnail), and so does an
    // original in a text style.
    function shaderFor(player) {
        return style === 4 && !player.file.startsWith(scaledDir) ? "" : textShader;
    }
    function playsThisVideo(player) {
        return !!player && player.file !== "" && (player.file === videoFile || player.file.startsWith(scaledPrefix));
    }

    Mpv {
        id: mpvA
        output: win.screen.name
        slot: "a"
        shader: win.shaderFor(mpvA)
        paused: !win.running
        refresh: win.refresh
        onShownChanged: if (shown)
            win.promote(mpvA)
        onDied: win.playerDied(mpvA)
    }
    Mpv {
        id: mpvB
        output: win.screen.name
        slot: "b"
        shader: win.shaderFor(mpvB)
        paused: !win.running
        refresh: win.refresh
        onShownChanged: if (shown)
            win.promote(mpvB)
        onDied: win.playerDied(mpvB)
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
        retryDelay = 3000;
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

    // An mpvpaper that exited by itself (crash, unreadable file, GPU reset): forget it, try again in a moment.
    function playerDied(player) {
        if (onScreen === player)
            onScreen = null;
        if (incoming === player) {
            incoming = null;
            startPending = false;
        }
        if (videoFile) {
            retryVideo.interval = retryDelay; // (a running Timer restarts on a new interval)
            retryVideo.restart();
            retryDelay = Math.min(60000, retryDelay * 2);
        }
    }
    // 3 s, doubling up to a minute for a file that keeps failing; back to 3 s once a video shows or
    // another is picked
    property int retryDelay: 3000
    Timer {
        id: retryVideo
        onTriggered: if (win.videoFile)
            win.syncVideo()
    }

    function stopVideos() {
        retryVideo.stop();
        stopAfterSwap.stop();
        stopAnyway.stop();
        effectFramePending = false;
        mpvA.stop();
        mpvB.stop();
        onScreen = null;
        incoming = null;
        startPending = false;
    }

    // everything the generated shader depends on; in the source's colours only the background is the theme's
    readonly property string shaderSettings: JSON.stringify([style, colorMode, gain, String(Colors.background), ...(colorMode === 0 ? [String(Colors.dim), String(Colors.mid), String(Colors.bright)] : []), displayCellSize, cellW, cellH, cols, rows])
    // Batched: a matugen run changes the four colours one after another, and a video switch brings one.
    // A shader per colour made mpv swap through half-themed shaders (and raced the file cleanup).
    onShaderSettingsChanged: shaderBatch.restart()
    Timer {
        id: shaderBatch
        interval: 150
        onTriggered: if (win.videoFile)
            win.writeShader()
    }

    function syncVideo() {
        syncedScaled = scaledFile;
        if (!videoFile) {
            // back to an effect: mpv stops once this window has a frame of it up; off: awww shows.
            // A video still waiting to start doesn't.
            startPending = false;
            if (active) {
                effectFramePending = true;
                stopAnyway.restart();
            } else {
                stopVideos();
            }
            return;
        }
        // a switch to an effect just before may still be about to stop the players: not this video's
        effectFramePending = false;
        stopAnyway.stop();
        stopAfterSwap.stop();
        if (style === 4)
            play(videoFile);
        else
            lookupScaled();
    }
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

    // Starts `file` in the free player, unless it's already playing or starting. Picking the video
    // on screen again cancels a switch still starting.
    function play(file) {
        if (onScreen?.file === file) {
            if (incoming) {
                incoming.stop();
                incoming = null;
            }
            startPending = false;
            return;
        }
        if (incoming && (startPending || awaitingPosition ? pendingFile : incoming.file) === file)
            return;
        incoming = onScreen === mpvA ? mpvB : mpvA;
        incoming.stop();
        awaitingPosition = false;
        pendingFile = file;
        startPending = true;
        startIfReady();
    }
    // A text style waits for its shader, so the first frame already shows as text.
    // A failed generator doesn't run again for the same settings: the video starts without the new shader.
    function startIfReady() {
        if (!startPending || !incoming || !videoFile)
            return;
        if (style !== 4 && textShaderFor !== shaderSettings && genFailedFor !== shaderSettings) {
            writeShader();
            return;
        }
        startPending = false;
        const player = incoming;
        const file = pendingFile;
        // the copy is a few hundred pixels: the default upscaler would spend more than the decoding saves
        const opts = file === videoFile ? "" : "scale=bilinear";
        // The same video in another file (its copy taking over, a new size, raw <-> text): start where
        // the one on screen is, a moment ahead for the new player's startup, not from the beginning.
        if (!playsThisVideo(onScreen)) {
            player.start(file, opts);
            return;
        }
        awaitingPosition = true;
        onScreen.position((pos, duration) => {
            if (incoming !== player || startPending || player.file !== "")
                return; // superseded meanwhile
            awaitingPosition = false;
            const at = duration > 0 ? (pos + (onScreen?.paused ? 0 : 0.4)) % duration : 0;
            player.start(file, (opts ? opts + " " : "") + `start=${at.toFixed(2)}`);
        });
    }

    // Writes the text shader for the current settings (none for raw); the players swap to it over IPC.
    // One run at a time: restarting a running Process didn't (as in Mpv.qml), and dropped the newest.
    function writeShader() {
        if (style === 4)
            return;
        if (gen.running) {
            genAgain = true;
            return;
        }
        shaderSeq++;
        gen.out = `${runtimeDir}/qs-wallpaper-${screen.name}-${shaderSeq}.glsl`;
        gen.settings = shaderSettings;
        gen.command = ["bash", Quickshell.shellDir + "/scripts/mpv-shader.sh", gen.out, String(cellW), String(cellH), String(cols), String(rows), atlasGlyphs, String(ramp.length), String(style), String(colorMode), gain.toFixed(3), String(Colors.background), String(Colors.dim), String(Colors.mid), String(Colors.bright), String(displayCellSize)];
        gen.running = true;
    }

    Process {
        id: gen
        property string out
        property string settings
        onExited: code => {
            if (code === 0) {
                win.textShader = out;
                win.textShaderFor = settings;
            } else {
                win.genFailedFor = settings;
                console.warn("mpv-shader.sh failed with", code);
            }
            // queued for settings that have changed since (not just a start waiting for this run)
            if (win.genAgain) {
                win.genAgain = false;
                if (win.shaderSettings !== settings)
                    win.writeShader();
            }
            win.startIfReady();
        }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim())
                console.warn("mpv-shader:", text.trim())
        }
    }

    // Plays the scaled copy if it's there; else the original, and the script makes the copy and calls
    // `scaled`, which looks again.
    function lookupScaled() {
        if (scaler.running) {
            scaleAgain = true;
            return;
        }
        scaler.file = scaledFile;
        scaler.command = ["bash", Quickshell.shellDir + "/scripts/scale-video.sh", videoFile, scaledFile, String(detailW), String(detailH), String(screen.width), String(screen.height), Quickshell.shellDir];
        scaler.running = true;
    }

    Process {
        id: scaler
        property string file
        onExited: code => {
            if (win.scaleAgain || file !== win.scaledFile) { // settled on another video or size meanwhile
                win.scaleAgain = false;
                if (win.videoFile && win.style !== 4)
                    win.lookupScaled();
                return;
            }
            if (!win.videoFile || win.style === 4)
                return;
            if (code === 0)
                win.play(file);
            else if (!win.playsThisVideo(win.incoming ?? win.onScreen)) // an older size goes on until then
                win.play(win.videoFile);
        }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim())
                console.warn("scale-video:", text.trim())
        }
    }
}
