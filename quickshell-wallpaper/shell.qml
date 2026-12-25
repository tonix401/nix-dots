import QtQuick
import Quickshell
import Quickshell.Io
import qs

// Animated ASCII wallpaper, a Quickshell instance of its own (`qs -p ~/.config/quickshell-wallpaper`)
// so a stalled video or shader can't freeze the bar. Off by default: awww's image shows until
//   qs -p ~/.config/quickshell-wallpaper ipc call wallpaper set <effect>|/path/to/video.mp4
// then `style ramp|edges|braille|blocks|raw`, `colors palette|source`, `setFps <n>`, `brightness <x>`,
// `background on|off` (keep playing while covered), `cellSize <px>` (glyph size).
// `status` lists the effects and styles. Remembered across restarts.
ShellRoot {
    id: root

    readonly property var effects: ["rain", "plasma", "flow", "fire", "life", "stars", "tunnel", "metaballs", "donut"]
    readonly property var styles: ["ramp", "edges", "braille", "blocks", "raw"]
    property string effect: ""
    property string video: ""
    property real fps: 30
    property int colorMode: 0
    property int style: 0
    property real gain: 1.25
    property bool keepPlaying: false
    property int cellSize: 15

    Variants {
        id: wallpapers
        model: Quickshell.screens

        Wallpaper {
            effect: root.effect
            videoFile: root.video
            fps: root.fps
            colorMode: root.colorMode
            style: root.style
            gain: root.gain
            keepPlaying: root.keepPlaying
            cellSize: root.cellSize
        }
    }

    function save() {
        state.setText(JSON.stringify({
            effect: effect,
            video: video,
            fps: fps,
            colorMode: colorMode,
            style: styles[style],
            gain: gain,
            keepPlaying: keepPlaying,
            cellSize: cellSize
        }) + "\n");
    }

    IpcHandler {
        target: "wallpaper"

        // An effect name, or the path of a video.
        function set(name: string): string {
            // the new source first, so nothing is briefly active-less (that hides and reshows the window)
            if (root.effects.includes(name)) {
                root.effect = name;
                root.video = "";
            } else {
                root.video = name;
                root.effect = "";
            }
            root.save();
            return status();
        }
        function off(): void {
            root.effect = "";
            root.video = "";
            root.save();
        }
        // effects run at the nearest whole fraction of the refresh rate: status says which
        function setFps(x: string): void {
            const n = parseFloat(x);
            if (n > 0) {
                root.fps = Math.min(240, n);
                root.save();
            }
        }
        // "palette" (matugen colours by brightness) or "source" (the video's or effect's own colours)
        function colors(mode: string): void {
            root.colorMode = mode === "source" ? 1 : 0;
            root.save();
        }
        // how the cells are drawn: ramp, edges, braille or blocks; raw shows the source as it is
        function style(name: string): void {
            root.style = Math.max(0, root.styles.indexOf(name));
            root.save();
        }
        // brightness multiplier, e.g. "1.5" for dark videos
        function brightness(x: string): void {
            const g = parseFloat(x);
            if (g > 0) {
                root.gain = Math.min(4, g);
                root.save();
            }
        }
        // "on": go on playing while windows cover the desktop; "off": pause then (the default)
        function background(mode: string): void {
            root.keepPlaying = mode === "on";
            root.save();
        }
        // the glyphs' font size in px, 6 to 48: smaller is finer
        function cellSize(x: string): void {
            const n = parseInt(x);
            if (n > 0) {
                root.cellSize = Math.max(6, Math.min(48, n));
                root.save();
            }
        }
        // from scripts/scale-video.sh before a transcode: "yes" if a screen still wants this copy
        function wants(path: string): string {
            return wallpapers.instances.some(w => w.videoFile && w.style !== 4 && w.scaledFile === path) ? "yes" : "no";
        }
        // from scripts/scale-video.sh: the scaled copy of this video is ready
        function scaled(video: string): void {
            for (const w of wallpapers.instances)
                if (w.videoFile === video)
                    w.syncVideo();
        }
        function status(): string {
            const first = wallpapers.instances[0];
            return JSON.stringify({
                effect: root.effect,
                video: root.video,
                fps: root.fps,
                colors: root.colorMode ? "source" : "palette",
                style: root.styles[root.style],
                brightness: root.gain,
                background: root.keepPlaying ? "on" : "off",
                cellSize: root.cellSize,
                // what the first screen actually runs: effects every fpsDivisor-th refresh, videos at their own rate
                refresh: first?.refresh ?? 0,
                fpsDivisor: first?.frameDivisor ?? 1,
                appliedFps: first?.appliedFps ?? root.fps,
                videoFps: first?.videoFps ?? 0,
                playing: first?.onScreen?.file ?? "", // the original or its scaled copy
                effects: root.effects,
                styles: root.styles,
                covered: Covered.monitors
            });
        }
    }

    FileView {
        id: state
        path: Quickshell.statePath("state.json")
        printErrors: false
        blockLoading: true
        onLoaded: {
            try {
                const s = JSON.parse(text());
                root.effect = s.effect ?? "";
                root.video = s.video ?? "";
                root.fps = s.fps ?? 30;
                root.colorMode = s.colorMode ?? 0;
                root.style = Math.max(0, root.styles.indexOf(s.style ?? "ramp"));
                root.gain = s.gain ?? 1.25;
                root.keepPlaying = s.keepPlaying ?? false;
                root.cellSize = Math.max(6, Math.min(48, parseInt(s.cellSize) || 15)); // as the IPC allows
            } catch (e) {}
        }
    }
}
