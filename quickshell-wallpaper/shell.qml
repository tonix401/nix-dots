import QtQuick
import Quickshell
import Quickshell.Io
import qs

// Animated ASCII wallpaper, a Quickshell instance of its own (`qs -p ~/.config/quickshell-wallpaper`)
// so a stalled video or shader can't freeze the bar. Off by default: awww's image shows until
//   qs -p ~/.config/quickshell-wallpaper ipc call wallpaper set rain|plasma|flow|/path/to/video.mp4
// Remembered across restarts.
ShellRoot {
    id: root

    readonly property var effects: ["rain", "plasma", "flow"]
    property string effect: ""
    property string video: ""
    property int fps: 30
    property int colorMode: 0

    Variants {
        model: Quickshell.screens

        Wallpaper {
            effect: root.effect
            videoFile: root.video
            fps: root.fps
            colorMode: root.colorMode
        }
    }

    function save() {
        state.setText(JSON.stringify({
            effect: effect,
            video: video,
            fps: fps,
            colorMode: colorMode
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
        function setFps(n: int): void {
            root.fps = Math.max(1, Math.min(120, n));
            root.save();
        }
        // "palette" (matugen colours by brightness) or "source" (the video's or effect's own colours)
        function colors(mode: string): void {
            root.colorMode = mode === "source" ? 1 : 0;
            root.save();
        }
        function status(): string {
            return JSON.stringify({
                effect: root.effect,
                video: root.video,
                fps: root.fps,
                colors: root.colorMode ? "source" : "palette",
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
            } catch (e) {}
        }
    }
}
