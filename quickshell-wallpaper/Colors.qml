pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// The matugen theme (the bar's colors.json), so the glyphs follow the current wallpaper palette.
Singleton {
    id: root

    property color background: "#0e1415"
    property color dim: "#324b4e"
    property color mid: "#81d3de"
    property color bright: "#9df0fb"

    FileView {
        path: Quickshell.env("HOME") + "/nix-dots/quickshell/colors.json"
        watchChanges: true
        blockLoading: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const c = JSON.parse(text());
                root.background = c.surface_container_lowest;
                root.dim = c.secondary_container;
                root.mid = c.primary;
                root.bright = c.on_primary_container;
            } catch (e) {}
        }
    }
}
