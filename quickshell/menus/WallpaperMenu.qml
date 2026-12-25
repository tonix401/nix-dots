import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.components

// Wallpaper picker (SUPER+P): a scrollable grid of every wallpaper (most recently applied first,
// optionally narrowed by a color-direction filter); typing switches to a searchable list.
// Applying sets it with awww, updates the current-wallpaper files and re-themes with matugen.
// The toggle in the search bar (or Ctrl+Tab) switches to the animated ones: the ASCII effects and the
// videos in the wallpaper folder, played by the quickshell-wallpaper instance over awww.
PanelWindow {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string sourceDir: home + "/Pictures/Wallpapers"
    readonly property string outDir: home + "/.cache/box-dots/wallpapers"
    readonly property string thumbDir: home + "/.cache/box-dots/wallpaper-thumbnails"
    readonly property string previewDir: home + "/.cache/box-dots/wallpaper-previews"
    readonly property string helpers: home + "/.config/hypr/scripts/helpers"
    readonly property var extensions: [".jpg", ".jpeg", ".png", ".gif", ".webp", ".bmp", ".tiff"]
    readonly property string animDir: home + "/.config/quickshell-wallpaper"
    readonly property string videoPreviewDir: home + "/.cache/box-dots/wallpaper-videos"
    readonly property var videoExtensions: [".mp4", ".webm", ".mkv", ".mov"]
    readonly property var effects: anim.effects ?? [] // the wallpaper instance lists them in its status

    property var wallpapers: [] // {stem, path}
    property var recent: [] // stems, most recently applied first
    property string current: "" // stem of the wallpaper in use

    // ── animated wallpapers ──
    property bool animated: false // which set the menu shows
    property var videos: [] // {stem, path, kind: "video"}
    readonly property var animatedItems: [...effects.map(e => ({
                    stem: e,
                    path: e,
                    kind: "effect"
                })), ...videos]
    property var anim: ({}) // the wallpaper instance's status: {effect, video, fps, colors, style, cellSize, brightness, background, refresh, playing, effects, ...}
    readonly property string animActive: anim.effect || anim.video || "" // effect name or video path
    property int previewRev: 0 // bumped when new video thumbnails exist, so tiles reload them
    property string openDropdown: "" // the animated-settings dropdown that is open, if any

    function setAnimated(a) {
        animated = a;
        openDropdown = "";
        refilter();
    }

    function toggleDropdown(name) {
        openDropdown = openDropdown === name ? "" : name;
    }

    // a dropdown pick: tell the wallpaper instance and close the list
    function animSet(args, change) {
        animCall(args, change);
        openDropdown = "";
    }

    function isCurrent(w) {
        return w.kind ? animActive === w.path : animActive === "" && w.stem === current;
    }

    // `qs ipc call wallpaper <args>` on the wallpaper instance; `change` is merged into `anim` right away.
    function animCall(args, change) {
        Quickshell.execDetached(["qs", "-p", animDir, "ipc", "call", "wallpaper", ...args]);
        anim = Object.assign({}, anim, change);
    }

    readonly property bool searching: search.text.trim() !== ""

    // Per-wallpaper {colors: [primary, secondary, tertiary], direction} from prepare-wallpaper-files.py,
    // which asks matugen what it *would* theme with. Used for the swatches and the direction filter chips.
    property var palettes: ({})

    function paletteFor(stem) {
        return root.palettes[stem] ?? null;
    }

    // ── manual theme: every distinct wallpaper palette, very similar ones merged ──
    // Two palettes merge when all three colours are within 8 CIELAB units (59 wallpapers -> 15 themes);
    // each theme keeps the first wallpaper it came from, and applying it runs matugen on that one.
    function lab(c) {
        const lin = v => v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
        const r = lin(c.r), g = lin(c.g), b = lin(c.b);
        const f = t => t > 0.008856 ? Math.cbrt(t) : 7.787 * t + 16 / 116;
        const x = f((r * 0.4124 + g * 0.3576 + b * 0.1805) / 0.95047), y = f(r * 0.2126 + g * 0.7152 + b * 0.0722), z = f((r * 0.0193 + g * 0.1192 + b * 0.9505) / 1.08883);
        return [116 * y - 16, 500 * (x - y), 200 * (y - z)];
    }
    // the largest CIELAB distance between matching colours of two palettes
    function paletteDistance(a, b) {
        return Math.max(...a.map((l, i) => Math.hypot(l[0] - b[i][0], l[1] - b[i][1], l[2] - b[i][2])));
    }
    function closeColors(a, b) {
        return paletteDistance(a, b) < 8;
    }
    readonly property var themes: {
        const out = [];
        for (const stem of Object.keys(palettes).sort()) {
            const colors = palettes[stem]?.colors ?? [];
            if (colors.length < 3)
                continue;
            const labs = colors.map(c => lab(Qt.color(c)));
            if (!out.some(t => closeColors(t.labs, labs)))
                out.push({
                    stem: stem,
                    colors: colors,
                    labs: labs
                });
        }
        // by hue, greys last
        const key = t => {
            const c = Qt.color(t.colors[0]);
            return c.hslSaturation < 0.15 ? 2 + c.hslLightness : c.hslHue;
        };
        return out.sort((a, b) => key(a) - key(b));
    }
    readonly property var themeNow: [Theme.primary, Theme.secondary, Theme.tertiary].map(c => lab(c))
    // the theme in use: the closest one, if it is close at all (a video's theme may match none)
    readonly property string currentTheme: {
        let best = "", bestDistance = 8;
        for (const t of themes) {
            const d = paletteDistance(t.labs, themeNow);
            if (d < bestDistance) {
                best = t.stem;
                bestDistance = d;
            }
        }
        return best;
    }

    function applyTheme(t) {
        // the same matugen run as applying the wallpaper itself: its small preview, else its full copy
        Quickshell.execDetached(["sh", "-c", `img="$1"; [ -e "$img" ] || img="$2"; matugen image "$img" --prefer saturation`, "sh", `${previewDir}/${t.stem}.png`, `${outDir}/${t.stem}.png`]);
        openDropdown = "";
    }

    readonly property var directions: ["red", "orange", "yellow", "green", "cyan", "blue", "purple", "pink", "neutral"]
    readonly property var directionSwatch: ({
            red: "#e0574c",
            orange: "#e08a3c",
            yellow: "#d6c440",
            green: "#5cb86b",
            cyan: "#45b8c4",
            blue: "#4c86d8",
            purple: "#9166d8",
            pink: "#d86ab0",
            neutral: "#9aa0a6"
        })
    property string activeDirection: "" // "" = no filter

    function setDirection(d) {
        activeDirection = activeDirection === d ? "" : d;
        refilter();
    }

    // Wallpapers left after the color-direction filter; search then ranks within this set.
    readonly property var filtered: animated ? animatedItems : activeDirection === "" ? wallpapers : wallpapers.filter(w => paletteFor(w.stem)?.direction === activeDirection)

    // All filtered wallpapers, current then most-recently-applied first, the rest in list order — the
    // browse grid scrolls through this whole set, so there's no cap here unlike a typical "top 9".
    readonly property var ordered: {
        const order = animated ? [animActive] : [current, ...recent];
        const rank = w => {
            const i = order.indexOf(animated ? w.path : w.stem);
            return i === -1 ? order.length : i;
        };
        // the list position breaks ties, so equally ranked wallpapers keep their order
        return filtered.map((w, i) => [w, i]).sort((a, b) => rank(a[0]) - rank(b[0]) || a[1] - b[1]).map(e => e[0]);
    }

    property var results: []
    property int selected: 0 // index into the grid or the result list

    function refilter() {
        results = Search.rank(filtered, search.text, w => w.stem, {
            fuzzy: true
        });
        selected = 0;
    }

    function apply(w) {
        if (w.kind) {
            // Effects draw in the current theme's colours, so only a video re-themes (from its thumbnail).
            // matugen first (~100 ms): the video's shader then starts in its theme, not swapped mid-fade.
            // A video added since the menu opened may have no thumbnail yet: make it here (as video-previews.sh).
            if (w.kind === "video")
                Quickshell.execDetached(["sh", "-c", `[ -e "$1" ] || ffmpeg -loglevel error -ss 2 -i "$3" -frames:v 1 -vf scale=480:201:force_original_aspect_ratio=increase,crop=480:201 "$1"
                    timeout 5 matugen image "$1" --prefer saturation
                    exec qs -p "$2" ipc call wallpaper set "$3"`, "sh", `${videoPreviewDir}/${w.stem}.png`, animDir, w.path]);
            else
                animCall(["set", w.path], {});
            Menus.close();
            return;
        }
        animCall(["off"], {}); // the static image shows once the animated one is hidden
        // use the resized copy when prepare-wallpaper-files.py made one; matugen reads the small preview ($6), which
        // is ~10x faster and gives the same palette on most wallpapers.
        // Each step's exit is logged to wallpaper-apply.log in ms since the click/Enter ($5), to chase slow transitions.
        const cmd = `img="$1"; [ -e "$2" ] && img="$2"; log="$4"; t0="$5"
            colors="$img"; [ -e "$6" ] && colors="$6"
            ts() { echo "+$(( $(date +%s%3N) - t0 ))ms $*" >> "$log"; }
            echo "--- $(date '+%F %T') $img" >> "$log"
            ts "sh started"
            { awww img --transition-type grow --transition-duration 1.8 "$img"; ts "awww img exited $?"; } &
            { python3 "$3/update-current-wallpaper.py" "$img"; ts "update-current-wallpaper exited $?"; } &
            { matugen image "$colors" --prefer saturation; ts "matugen exited $?"; } &
            wait
            tail -n 500 "$log" > "$log.tmp" && mv "$log.tmp" "$log"`;
        Quickshell.execDetached(["sh", "-c", cmd, "sh", w.path, `${outDir}/${w.stem}.png`, helpers, `${home}/.cache/box-dots/wallpaper-apply.log`, String(Date.now()), `${previewDir}/${w.stem}.png`]);
        recentFile.setText(JSON.stringify([w.stem, ...recent.filter(s => s !== w.stem)].slice(0, 30), null, 2) + "\n");
        Menus.close();
    }

    // small monitor-shaped copy from prepare-wallpaper-files.py; the full-size one takes ~60ms each to decode
    // effects have a frame committed in quickshell-wallpaper/previews, videos one from video-previews.sh
    function preview(w) {
        if (w.kind === "effect")
            return `file://${animDir}/previews/${w.stem}.png`;
        if (w.kind === "video")
            return `file://${videoPreviewDir}/${w.stem}.png?${previewRev}`;
        return `file://${previewDir}/${w.stem}.png`;
    }

    function setWallpapers(text) {
        const names = text.split("\n").sort();
        const entry = name => ({
                stem: name.replace(/\.[^.]*$/, ""),
                path: `${sourceDir}/${name}`
            });
        wallpapers = names.filter(n => extensions.some(ext => n.toLowerCase().endsWith(ext))).map(entry);
        videos = names.filter(n => videoExtensions.some(ext => n.toLowerCase().endsWith(ext))).map(n => Object.assign(entry(n), {
                    kind: "video"
                }));
    }

    // ── window: covers the usable area, box centered, click outside closes ──
    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? null
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusiveZone: 0
    exclusionMode: ExclusionMode.Normal
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-menu"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    MouseArea {
        anchors.fill: parent
        onClicked: Menus.close()
    }

    Rectangle {
        id: panel

        // fixed size: search (48) + gap (14) + filter chips (30) + gap (14) + three rows of monitor-shaped
        // tiles (each row's own height already includes its gap, GridView-style), plus 18 padding
        readonly property real cellGap: 12
        readonly property real tileWidth: (width - 36) / 3 - cellGap
        readonly property real tileHeight: Math.round(tileWidth * 1440 / 3440)
        readonly property real cellWidth: tileWidth + cellGap
        readonly property real cellHeight: tileHeight + cellGap

        anchors.centerIn: parent
        scale: Theme.popoutScale // laid out at full size, smaller on small screens
        width: 760
        height: 18 + 48 + 14 + 30 + 14 + 3 * cellHeight + 18
        radius: 12
        color: Theme.surface
        border.width: 2
        border.color: Theme.primary

        MouseArea {
            anchors.fill: parent // keep clicks inside from closing the menu
            onClicked: root.openDropdown = "" // but close an open dropdown
        }

        ColumnLayout {
            id: content

            anchors.fill: parent
            anchors.margins: 18
            spacing: 14

            // ── search ──
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 48
                radius: 12
                color: Theme.surface_container_high

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 12

                    Text {
                        text: Theme.g(0xf0349)
                        color: Theme.primary
                        font.family: Theme.fontFamily
                        font.pixelSize: 20
                    }

                    TextInput {
                        id: search

                        Layout.fillWidth: true
                        focus: true
                        color: Theme.on_surface
                        selectionColor: Theme.primary
                        selectedTextColor: Theme.on_primary
                        font.family: Theme.uiFont
                        font.pixelSize: 17
                        onTextChanged: root.refilter()

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: search.text === ""
                            text: "Search wallpapers..."
                            color: Theme.on_surface_variant
                            font: search.font
                        }

                        Keys.onPressed: event => {
                            const k = event.key;
                            const count = root.searching ? root.results.length : root.ordered.length;
                            if (k === Qt.Key_Escape && root.openDropdown !== "") {
                                root.openDropdown = "";
                            } else if (k === Qt.Key_Escape) {
                                Menus.close();
                            } else if (k === Qt.Key_Tab && (event.modifiers & Qt.ControlModifier)) {
                                root.setAnimated(!root.animated);
                            } else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
                                const list = root.searching ? root.results : root.ordered;
                                if (list[root.selected])
                                    root.apply(list[root.selected]);
                            } else if (count === 0) {
                                return;
                            } else if (root.searching && (k === Qt.Key_Down || k === Qt.Key_Tab)) {
                                root.selected = (root.selected + 1) % count;
                            } else if (root.searching && (k === Qt.Key_Up || k === Qt.Key_Backtab)) {
                                root.selected = (root.selected - 1 + count) % count;
                            } else if (!root.searching && (k === Qt.Key_Right || k === Qt.Key_Tab)) {
                                root.selected = (root.selected + 1) % count;
                            } else if (!root.searching && (k === Qt.Key_Left || k === Qt.Key_Backtab)) {
                                root.selected = (root.selected - 1 + count) % count;
                            } else if (!root.searching && k === Qt.Key_Down) {
                                root.selected = Math.min(count - 1, root.selected + 3);
                            } else if (!root.searching && k === Qt.Key_Up) {
                                root.selected = Math.max(0, root.selected - 3);
                            } else {
                                return;
                            }
                            event.accepted = true;
                        }
                    }

                    // manual theme: a popover of every distinct palette
                    Rectangle {
                        id: themeButton

                        readonly property bool open: root.openDropdown === "theme"

                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32
                        radius: 16
                        color: open ? Theme.primary : themeMouse.containsMouse ? Theme.surface_container_highest : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: Theme.g(0xf03d8) // palette
                            color: themeButton.open ? Theme.on_primary : Theme.on_surface_variant
                            font.family: Theme.fontFamily
                            font.pixelSize: 17
                        }

                        MouseArea {
                            id: themeMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.toggleDropdown("theme")
                        }

                    }

                    // static | animated (Ctrl+Tab)
                    Rectangle {
                        Layout.preferredWidth: 72
                        Layout.preferredHeight: 32
                        radius: 16
                        color: Theme.surface_container_highest

                        Rectangle {
                            x: root.animated ? 36 : 0
                            width: 36
                            height: 32
                            radius: 16
                            color: Theme.primary

                            Behavior on x {
                                NumberAnimation {
                                    duration: 140
                                    easing.type: Easing.OutCubic
                                }
                            }
                        }

                        Repeater {
                            model: [Theme.g(0xf02e9), Theme.g(0xf05d8)] // image, animation

                            Text {
                                required property string modelData
                                required property int index
                                readonly property bool on: root.animated === (index === 1)

                                x: index * 36
                                width: 36
                                height: 32
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: modelData
                                color: on ? Theme.on_primary : Theme.on_surface_variant
                                font.family: Theme.fontFamily
                                font.pixelSize: 17

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.setAnimated(index === 1)
                                }
                            }
                        }
                    }
                }
            }

            // ── animated: style, size, colours, frame rate, brightness and background, in place of the direction filter ──
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                visible: root.animated
                z: 10 // an open list lies over the grid
                spacing: 8

                Dropdown {
                    icon: 0xf09a8 // text
                    value: root.anim.style ?? "ramp"
                    options: [
                        {
                            label: "Ramp",
                            value: "ramp"
                        },
                        {
                            label: "Edges",
                            value: "edges"
                        },
                        {
                            label: "Braille",
                            value: "braille"
                        },
                        {
                            label: "Blocks",
                            value: "blocks"
                        },
                        {
                            label: "Raw",
                            value: "raw"
                        }
                    ]
                    open: root.openDropdown === "style"
                    onToggle: root.toggleDropdown("style")
                    onPicked: v => root.animSet(["style", v], {
                            style: v
                        })
                }

                // the glyph size; narrow, so the row's other labels keep their room
                Dropdown {
                    Layout.fillWidth: false
                    Layout.preferredWidth: 84
                    icon: 0xf027f // format-size
                    value: root.anim.cellSize ?? 15
                    // a size set over IPC outside the list shows too
                    options: [...new Set([8, 10, 12, 15, 18, 24, value])].sort((a, b) => a - b).map(px => ({
                                label: `${px} px`,
                                value: px
                            }))
                    open: root.openDropdown === "cellSize"
                    onToggle: root.toggleDropdown("cellSize")
                    onPicked: v => root.animSet(["cellSize", String(v)], {
                            cellSize: v
                        })
                }

                Dropdown {
                    icon: 0xf03d8 // palette
                    value: root.anim.colors ?? "palette"
                    options: [
                        {
                            label: "Theme",
                            value: "palette"
                        },
                        {
                            label: "Own",
                            value: "source"
                        }
                    ]
                    open: root.openDropdown === "colors"
                    onToggle: root.toggleDropdown("colors")
                    onPicked: v => root.animSet(["colors", v], {
                            colors: v
                        })
                }

                // The rates effects can really run at: every nth refresh (100, 50, 33.3 ... on 100 Hz).
                // A video plays at its own rate, shown here but not settable.
                Dropdown {
                    readonly property real refresh: root.anim.refresh || 60
                    readonly property bool video: !!root.anim.video
                    function rate(fps) {
                        return `${Math.abs(fps - Math.round(fps)) < 0.05 ? Math.round(fps) : fps.toFixed(1)} fps`;
                    }

                    icon: 0xf04c5 // speedometer
                    enabled: !video
                    value: video ? "video" : (root.anim.fpsDivisor ?? 2)
                    options: video ? [
                        {
                            label: root.anim.videoFps ? rate(root.anim.videoFps) : "Video",
                            value: "video"
                        }
                    ] : [1, 2, 3, 4, 5, 6].map(n => ({
                                label: rate(refresh / n),
                                value: n
                            }))
                    open: root.openDropdown === "fps"
                    onToggle: root.toggleDropdown("fps")
                    onPicked: n => root.animSet(["setFps", String(refresh / n)], {
                            fps: refresh / n,
                            fpsDivisor: n,
                            appliedFps: refresh / n
                        })
                }

                Dropdown {
                    icon: 0xf00df // brightness-6
                    value: root.anim.brightness ?? 1.25
                    options: [0.75, 1, 1.25, 1.5, 2, 3].map(g => ({
                                label: `${Math.round(g * 100)} %`,
                                value: g
                            }))
                    open: root.openDropdown === "brightness"
                    onToggle: root.toggleDropdown("brightness")
                    onPicked: v => root.animSet(["brightness", String(v)], {
                            brightness: v
                        })
                }

                Dropdown {
                    icon: root.anim.background === "on" ? 0xf040a : 0xf03e4 // play, pause
                    value: root.anim.background ?? "off"
                    options: [
                        {
                            label: "Pause hidden",
                            value: "off"
                        },
                        {
                            label: "Keep playing",
                            value: "on"
                        }
                    ]
                    open: root.openDropdown === "background"
                    onToggle: root.toggleDropdown("background")
                    onPicked: v => root.animSet(["background", v], {
                            background: v
                        })
                }
            }

            // ── color-direction filter chips ──
            RowLayout {
                id: filterRow

                Layout.fillWidth: true
                Layout.preferredHeight: 30
                visible: !root.animated
                spacing: 8

                Repeater {
                    model: root.directions

                    Rectangle {
                        id: chip

                        required property string modelData
                        readonly property bool active: root.activeDirection === modelData

                        readonly property color swatch: root.directionSwatch[modelData]
                        readonly property bool hovered: chipMouse.containsMouse

                        // equal-width chips spanning the row; each is tinted with its own direction color
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: 30
                        radius: 15
                        color: active ? Qt.alpha(swatch, 0.28) : hovered ? Qt.alpha(swatch, 0.14) : Theme.surface_container_high
                        border.width: active ? 1.5 : 0
                        border.color: swatch

                        Behavior on color {
                            ColorAnimation {
                                duration: 120
                            }
                        }

                        Row {
                            anchors.centerIn: parent
                            spacing: 6

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: chip.active ? 10 : 8
                                height: width
                                radius: width / 2
                                color: chip.swatch

                                Behavior on width {
                                    NumberAnimation {
                                        duration: 120
                                    }
                                }
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: chip.modelData
                                color: chip.active || chip.hovered ? Theme.on_surface : Theme.on_surface_variant
                                font.family: Theme.uiFont
                                font.pixelSize: 12
                                font.weight: chip.active ? Font.DemiBold : Font.Normal
                                font.capitalization: Font.Capitalize
                            }
                        }

                        MouseArea {
                            id: chipMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.setDirection(chip.modelData)
                        }
                    }
                }
            }

            // ── scrollable grid of every filtered wallpaper, favourites first ──
            GridView {
                id: grid

                Layout.fillWidth: true
                Layout.preferredHeight: 3 * panel.cellHeight // exactly 3 rows visible; the rest scrolls
                visible: !root.searching
                clip: true
                cellWidth: panel.cellWidth
                cellHeight: panel.cellHeight
                boundsBehavior: Flickable.StopAtBounds
                model: root.ordered
                currentIndex: root.selected
                highlightFollowsCurrentItem: false
                onCurrentIndexChanged: positionViewAtIndex(currentIndex, GridView.Contain)

                delegate: Item {
                    id: tile

                    required property var modelData
                    required property int index
                    readonly property bool isSelected: index === root.selected

                    width: grid.cellWidth
                    height: grid.cellHeight

                    ClippingRectangle {
                        anchors.fill: parent
                        anchors.margins: panel.cellGap / 2
                        radius: 10
                        color: Theme.surface_container_high

                        Image {
                            anchors.fill: parent
                            source: root.preview(tile.modelData)
                            fillMode: Image.PreserveAspectCrop
                            sourceSize.width: 480
                            asynchronous: true
                        }

                        // name on hover / selection
                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: 28
                            visible: tile.isSelected || tileMouse.containsMouse
                            gradient: Gradient {
                                GradientStop {
                                    position: 0
                                    color: "transparent"
                                }
                                GradientStop {
                                    position: 1
                                    color: Qt.alpha(Theme.surface, 0.9)
                                }
                            }

                            Text {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                verticalAlignment: Text.AlignBottom
                                bottomPadding: 5
                                text: tile.modelData.stem.replace(/\s*\(.*\)$/, "") // drop the "(tags)"
                                elide: Text.ElideRight
                                color: Theme.on_surface
                                font.family: Theme.uiFont
                                font.pixelSize: 12
                            }
                        }
                    }

                    // palette swatches from the theme matugen would generate for this wallpaper
                    Row {
                        readonly property var colors: root.paletteFor(tile.modelData.stem)?.colors ?? []

                        visible: colors.length > 0
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.margins: panel.cellGap / 2 + 6
                        spacing: 4

                        Repeater {
                            model: parent.colors

                            Rectangle {
                                width: 11
                                height: 11
                                radius: 5.5
                                color: modelData
                                border.width: 1
                                border.color: Qt.alpha("#000000", 0.4)
                            }
                        }
                    }

                    // animated tiles: what kind (ASCII effect or video)
                    Rectangle {
                        visible: !!tile.modelData.kind
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.margins: panel.cellGap / 2 + 6
                        width: 22
                        height: 22
                        radius: 11
                        color: Qt.alpha(Theme.surface, 0.85)

                        Text {
                            anchors.centerIn: parent
                            text: Theme.g(tile.modelData.kind === "video" ? 0xf040a : 0xf05d8) // play, animation
                            color: Theme.primary
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                        }
                    }

                    // current-wallpaper badge
                    Rectangle {
                        visible: root.isCurrent(tile.modelData)
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: panel.cellGap / 2 + 6
                        width: 22
                        height: 22
                        radius: 11
                        color: Theme.primary

                        Text {
                            anchors.centerIn: parent
                            text: Theme.g(0xf012c) // check
                            color: Theme.on_primary
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                        }
                    }

                    // selection ring
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: panel.cellGap / 2 - 3
                        radius: 13
                        color: "transparent"
                        border.width: 2
                        border.color: Theme.primary
                        visible: tile.isSelected
                    }

                    MouseArea {
                        id: tileMouse
                        anchors.fill: parent
                        anchors.margins: panel.cellGap / 2
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.selected = tile.index
                        onClicked: root.apply(tile.modelData)
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: root.ordered.length === 0
                    text: "No wallpapers found"
                    color: Theme.on_surface_variant
                    font.family: Theme.uiFont
                    font.pixelSize: 15
                }
            }

            // ── search results ──
            ListView {
                id: list

                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.searching
                clip: true
                spacing: 2
                model: root.results
                currentIndex: root.selected
                highlightMoveDuration: 0

                delegate: Rectangle {
                    id: row

                    required property var modelData
                    required property int index
                    readonly property bool current: index === root.selected

                    width: list.width
                    height: 40
                    radius: 8
                    color: current ? Theme.primary : rowMouse.containsMouse ? Theme.surface_container_high : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 12
                        spacing: 12

                        ClippingRectangle {
                            Layout.preferredWidth: 28
                            Layout.preferredHeight: 28
                            radius: 6
                            color: Theme.surface_container_high

                            Image {
                                anchors.fill: parent
                                source: row.modelData.kind ? root.preview(row.modelData) : `file://${root.thumbDir}/${row.modelData.stem}.png`
                                fillMode: Image.PreserveAspectCrop
                                sourceSize.width: 56
                                asynchronous: true
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: row.modelData.stem
                            elide: Text.ElideRight
                            color: row.current ? Theme.on_primary : Theme.primary
                            font.family: Theme.uiFont
                            font.pixelSize: 15
                        }

                        Row {
                            readonly property var colors: root.paletteFor(row.modelData.stem)?.colors ?? []

                            visible: colors.length > 0
                            spacing: 3

                            Repeater {
                                model: parent.colors

                                Rectangle {
                                    width: 9
                                    height: 9
                                    radius: 4.5
                                    color: modelData
                                    border.width: 1
                                    border.color: Qt.alpha("#000000", 0.4)
                                }
                            }
                        }
                    }

                    MouseArea {
                        id: rowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        onEntered: root.selected = row.index
                        onClicked: root.apply(row.modelData)
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: root.results.length === 0
                    text: "No wallpapers found"
                    color: Theme.on_surface_variant
                    font.family: Theme.uiFont
                    font.pixelSize: 15
                }
            }
        }
        // ── theme popover, under the palette button ──
        // A child of the panel, not of the button: Qt didn't deliver clicks to it while it hung below the
        // search bar's bounds, so they fell through to the tiles.
        Rectangle {
            visible: root.openDropdown === "theme"
            z: 30
            anchors.right: parent.right
            anchors.rightMargin: 18
            y: 18 + 48 + 8 // below the search bar
            width: themeGrid.width + 20
            height: themeGrid.height + 20
            radius: 12
            color: Theme.surface_container_high
            border.width: 1
            border.color: Theme.outline_variant

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true // keeps hover and clicks off the tiles below
            }

            Grid {
                id: themeGrid

                x: 10
                y: 10
                columns: 5
                spacing: 8

                Repeater {
                    model: root.themes

                    Rectangle {
                        id: swatch

                        required property var modelData
                        readonly property bool current: modelData.stem === root.currentTheme

                        width: 64
                        height: 30
                        radius: 15
                        color: swatchMouse.containsMouse ? Theme.surface_container_highest : Theme.surface_container
                        border.width: current ? 2 : 0
                        border.color: Theme.primary

                        Row {
                            anchors.centerIn: parent
                            spacing: -4 // the dots overlap a little

                            Repeater {
                                model: swatch.modelData.colors

                                Rectangle {
                                    required property string modelData
                                    width: 18
                                    height: 18
                                    radius: 9
                                    color: modelData
                                    border.width: 1
                                    border.color: Qt.alpha("#000000", 0.35)
                                }
                            }
                        }

                        MouseArea {
                            id: swatchMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.applyTheme(swatch.modelData)
                        }
                    }
                }
            }
        }
    }

    // ── data ──
    // List right away from the cached files, then refresh the resized copies, previews and thumbnails in the
    // background; only when that made something new (it prints a line per file) is the list loaded again.
    Process {
        running: true
        command: ["ls", "-1", root.sourceDir]
        stdout: StdioCollector {
            onStreamFinished: root.setWallpapers(text)
        }
    }

    Process {
        running: true
        command: ["sh", "-c", `out=$(python3 "$1/prepare-wallpaper-files.py" 2>/dev/null) && [ -n "$out" ] && ls -1 "$2"`, "sh", root.helpers, root.sourceDir]
        stdout: StdioCollector {
            onStreamFinished: if (text !== "")
                root.setWallpapers(text)
        }
    }

    // thumbnails for new videos; tiles reload theirs once it made any
    Process {
        running: true
        command: ["bash", root.animDir + "/scripts/video-previews.sh", root.sourceDir, root.videoPreviewDir]
        stdout: StdioCollector {
            onStreamFinished: if (text !== "")
                root.previewRev++
        }
    }

    // what the wallpaper instance plays; the menu opens on the animated set while one is on
    Process {
        id: animStatus
        running: true
        command: ["qs", "-p", root.animDir, "ipc", "call", "wallpaper", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.anim = JSON.parse(text);
                    if (root.animActive !== "")
                        root.setAnimated(true);
                } catch (e) {}
            }
        }
    }

    FileView {
        path: root.home + "/.cache/box-dots/current/wallpaper"
        onLoaded: root.current = text().trim().replace(/^.*\//, "").replace(/\.[^.]*$/, "")
    }

    FileView {
        id: recentFile
        path: Quickshell.statePath("wallpaper-recent.json")
        printErrors: false
        onLoaded: {
            try {
                root.recent = JSON.parse(text());
            } catch (e) {}
        }
    }

    FileView {
        path: root.home + "/.cache/box-dots/wallpaper-palettes.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                root.palettes = JSON.parse(text());
            } catch (e) {}
        }
    }
}
