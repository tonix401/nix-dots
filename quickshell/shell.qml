//@ pragma IconTheme Adwaita

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.menus

ShellRoot {
    id: root

    Variants {
        model: Quickshell.screens

        Bar {
            required property var modelData
            screen: modelData
        }
    }

    // Desktop widgets, on every screen: hidden together with `qs ipc call widgets toggle` (SUPER+D) and
    // while OBS runs (Privacy, so they stay off stream), and on one screen while a tiled or fullscreen
    // window is on its desktop (Desktop.covered).
    // The week calendar sits top left under the bar, down to the screen's bottom; the todo list and
    // the habit tracker are stacked at the right edge, the todo list under the bar down to the habit
    // tracker, the habit tracker (square, as wide as the column) down to the screen's bottom. Their
    // windows reach to the screen's edges and meet halfway across the gap, so their backdrops make one
    // dark band from top to bottom that fades out left of the column.
    //
    // The whole layout is worked out here, from the screen's size alone: each widget gets its panel's
    // size and draws only from that, never from its own window's size. Hyprland confirms a window's
    // size a moment after it is shown (until then it is a default), and a layout chained through those
    // sizes resized twice on every show and once got stuck halfway.
    readonly property int edge: Theme.compact ? 16 : 24 // from the screen's left, right and bottom edges
    readonly property int gap: Theme.compact ? 12 : 16 // between the widgets and below the bar
    readonly property int fade: 160 // the bands' fade beside the widgets
    readonly property int panelTop: Theme.barTop + Theme.barHeight + gap // the panels' top, under the bar
    // Bound so the Displays singleton starts at launch and applies a saved display profile right away.
    readonly property string displaySet: Displays.key
    // Bound so volume locks hold from launch, not only once the sidebar has been opened.
    readonly property var volumeLocks: VolumeLock.locks

    Variants {
        id: desktops
        model: Quickshell.screens

        Scope {
            id: desktop

            required property var modelData
            readonly property alias calendar: calendar // for the power menu
            readonly property bool widgetsVisible: Desktop.widgetsShown && !Desktop.covered(modelData) && !Privacy.active
            readonly property int screenHeight: modelData.height
            readonly property int column: Math.round(screenHeight * 0.4) // the right column's width
            // The todo list: from under the bar down to the habit tracker's window.
            readonly property int todoHeight: Math.max(0, screenHeight - root.panelTop - root.gap / 2 - habits.implicitHeight)

            WeekCalendar {
                id: calendar
                screen: desktop.modelData
                visible: desktop.widgetsVisible
                anchors.top: true
                anchors.bottom: true
                anchors.left: true
                room: ({
                        left: root.edge,
                        top: root.panelTop, // up to the screen's top, behind the bar
                        right: root.fade,
                        bottom: root.edge
                    })
                fade: root.fade
            }

            TodoList {
                id: todo
                screen: desktop.modelData
                visible: desktop.widgetsVisible
                anchors.top: true
                anchors.right: true
                margins.bottom: habits.implicitHeight
                panelWidth: desktop.column
                panelHeight: desktop.todoHeight
                room: ({
                        left: root.fade,
                        top: root.panelTop, // up to the screen's top, behind the bar
                        right: root.edge,
                        bottom: root.gap / 2
                    })
                fade: root.fade
                fadeLeft: true
            }

            HabitTracker {
                id: habits
                screen: desktop.modelData
                visible: desktop.widgetsVisible
                anchors.bottom: true
                anchors.right: true
                panelWidth: desktop.column
                panelHeight: desktop.column
                room: ({
                        left: root.fade,
                        top: root.gap / 2,
                        right: root.edge,
                        bottom: root.edge
                    })
                fade: root.fade
                fadeLeft: true
            }
        }
    }

    KittyCat {}

    // Notification toasts, and the right-hand drawer (screen edge, or the bell / media block / clock).
    NotificationPopups {}
    SidePanel {}
    VoiceWindow {}

    // Software dimming below the backlight minimum: a click-through black layer over everything.
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData

            screen: modelData
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "quickshell-dim"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            mask: Region {} // no input region: clicks go through
            visible: Monitor.dim > 0
            color: Qt.rgba(0, 0, 0, Monitor.dim)
        }
    }

    // Brightness keys: `qs ipc call brightness change 8` / `-8`
    IpcHandler {
        target: "brightness"

        function change(percent: int): void {
            Monitor.change(percent);
        }
        function set(level: real): void {
            Monitor.setLevel(level);
        }
        function temperature(kelvin: int): void {
            Monitor.setTemperature(kelvin);
        }
    }

    // Voice assistant (Voice.qml): `qs ipc call voice power` (SUPER+M) starts or quits it; it is shown as a floating card, VoiceWindow.qml; `mute` toggles the mic,
    // `interrupt` cuts the reply off.
    IpcHandler {
        target: "voice"

        function power(): void {
            Voice.power();
        }
        function mute(): void {
            Voice.send("toggle_mute");
        }
        function interrupt(): void {
            Voice.send("interrupt");
        }
    }

    // Desktop widgets: `qs ipc call widgets toggle` / `open` / `close` (`show` would clash with qs's own
    // `ipc show`).
    IpcHandler {
        target: "widgets"

        function toggle(): void {
            Desktop.toggle();
        }
        function open(): void {
            Desktop.setShown(true);
        }
        function close(): void {
            Desktop.setShown(false);
        }
    }

    // The terminal cats (KittyCat, Pet): `qs ipc call cat react error|ok|cheer|wake|pet` plays a reaction
    // on every cat, `reactPid <event> <pid>` only on the window of that process,
    // `mood <expression>` pins one (see ~/.config/cat/poses.json), `unpin` lets context decide again,
    // `tester` opens or closes CatTester, `kitty` hides or shows the cats, `sing` turns singing along to
// the audio off or on, `singOffset <ms>` shifts the mouths later (or earlier, negative) to match the sound.
    IpcHandler {
        target: "cat"

        function react(event: string): bool {
            return Pet.react(event);
        }
        // Only the cat on the window of process `pid` (the fish hook sends $KITTY_PID).
        function reactPid(event: string, pid: int): bool {
            return Pet.reactPid(event, pid);
        }
        // The fish hook: a command (`id`) in the window of `pid` started, then finished with `event`
        // ("none", or a reaction) — the cat strains, squished, in between.
        function busyPid(pid: int, id: string): bool {
            return Pet.busyPid(pid, id);
        }
        // An ssh/mosh session (`id`) in the window of `pid`: the cat is red with sunglasses until finishedPid.
        function remotePid(pid: int, id: string): bool {
            return Pet.remotePid(pid, id);
        }
        function finishedPid(pid: int, id: string, event: string): bool {
            return Pet.finishedPid(pid, id, event);
        }
        function mood(expression: string): void {
            Pet.pin(expression);
        }
        function unpin(): void {
            Pet.unpin();
        }
        function tester(): void {
            Pet.testerOpen = !Pet.testerOpen;
        }
        function kitty(): void {
            Settings.set("kittyCats", !Settings.kittyCats);
        }
        function sing(): bool {
            Pet.singAlong = !Pet.singAlong;
            return Pet.singAlong;
        }
        function singOffset(ms: int): void {
            Pet.singOffset = ms;
        }
    }

    // Shell extras that can be switched off (Settings, also in the sidebar): `qs ipc call settings
    // toggle kittyCats|barGif` flips one and returns its new value.
    IpcHandler {
        target: "settings"

        function toggle(key: string): bool {
            if (typeof Settings[key] !== "boolean")
                return false;
            Settings.set(key, !Settings[key]);
            return Settings[key];
        }
    }

    // The drawer: `qs ipc call sidebar toggle` / `open` / `close`.
    IpcHandler {
        target: "sidebar"

        function toggle(): void {
            Sidebar.toggle();
        }
        function open(): void {
            Sidebar.pinned = true;
        }
        function close(): void {
            Sidebar.close();
        }
    }

    // Notifications (listed in the drawer) and do not disturb: `qs ipc call notifications toggle` /
    // `close` (the drawer), `dnd` / `clear`.
    IpcHandler {
        target: "notifications"

        function toggle(): void {
            Sidebar.toggle();
        }
        function close(): void {
            Sidebar.close();
        }
        function dnd(): void {
            Notifs.setDnd(!Notifs.dnd);
        }
        function clear(): void {
            Notifs.clearAll();
        }
    }

    // Replacements for the rofi menus: `qs ipc call menu toggle <name>`.
    IpcHandler {
        target: "menu"

        function open(name: string): void {
            Menus.open(name);
        }
        function toggle(name: string): void {
            Menus.toggle(name);
        }
        function close(): void {
            Menus.close();
        }
    }

    // Display profiles (Displays.qml, saved by the display menu): `qs ipc call display connected` names the
    // displays connected now, `forget` drops their profile, `apply` puts it back.
    IpcHandler {
        target: "display"

        // The displays connected now, as the profiles key them.
        function connected(): string {
            return Displays.key;
        }
        function forget(): bool {
            return Displays.forget(Displays.key);
        }
        function apply(): void {
            Displays.force = true;
            Displays.check();
        }
    }

    // Screen-share requests from the portal's picker script (hypr/scripts/share-picker.sh); see Share.qml.
    // Answers "ok" so the script knows the menu took it, and falls back to hyprland-share-picker otherwise.
    IpcHandler {
        target: "share"

        function pick(fifo: string, windows: string, allowToken: bool): string {
            Share.request(fifo, windows, allowToken);
            return "ok";
        }
    }

    // Password requests from scripts/askpass.sh (SUDO_ASKPASS); see Askpass.qml. Answers "ok" so the
    // script knows the menu took it.
    IpcHandler {
        target: "askpass"

        function ask(fifo: string, prompt: string): string {
            Askpass.request(fifo, prompt);
            return "ok";
        }
    }

    // Anki review popup (Anki.qml, AnkiPopup.qml; a fullscreen overlay while open): `qs ipc call anki toggle` / `open` / `close`, then
    // `reveal` and `answer <1-4>` (again, hard, good, easy) to review without the mouse. It stays
    // loaded, so it comes back where it was dragged to.
    AnkiPopup {}

    IpcHandler {
        target: "anki"

        function toggle(): void {
            Anki.toggle();
        }
        function open(): void {
            Anki.show();
        }
        function close(): void {
            Anki.hide();
        }
        function next(): void {
            Anki.next();
        }
        function reveal(): void {
            Anki.reveal();
        }
        function answer(ease: int): bool {
            return Anki.answer(ease);
        }
    }

    LazyLoader {
        active: Pet.testerOpen
        CatTester {}
    }

    // Each menu is created when opened and destroyed when closed, so it reloads its data every time like rofi.
    LazyLoader {
        active: Menus.active === "power"
        PowerMenu {}
    }

    LazyLoader {
        active: Menus.active === "launcher"
        StartMenu {}
    }
    // Reads the app list once after startup, so the launcher doesn't wait for DesktopEntries and the sort.
    Timer {
        interval: 3000
        running: true
        onTriggered: Apps.sorted.length
    }
    LazyLoader {
        active: Menus.active === "keybinds"
        KeybindsMenu {}
    }
    LazyLoader {
        active: Menus.active === "clipboard"
        ClipboardMenu {}
    }
    LazyLoader {
        active: Menus.active === "symbols"
        SymbolMenu {}
    }
    LazyLoader {
        active: Menus.active === "wallpaper"
        WallpaperMenu {}
    }
    LazyLoader {
        active: Menus.active === "share"
        ShareMenu {}
    }
    LazyLoader {
        active: Menus.active === "display"
        DisplayMenu {}
    }
    LazyLoader {
        active: Menus.active === "notif-filters"
        NotifManager {}
    }
    LazyLoader {
        active: Menus.active === "askpass"
        AskpassMenu {}
    }
}
