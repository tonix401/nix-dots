import QtQuick
import QtQuick.Layouts
import qs

// Controls for the voice assistant (Voice.qml): power, mic mute, cut off the reply, new conversation.
// Under them the last thing it heard and what it answers, with the live mic level above.
ColumnLayout {
    id: root

    readonly property bool on: Voice.connected
    readonly property color stateColor: Voice.state === "error" ? Theme.error : Voice.state === "speaking" ? Theme.tertiary : Voice.state === "thinking" || Voice.state === "loading" ? Theme.secondary : Theme.primary

    spacing: 8

    RowLayout {
        Layout.fillWidth: true
        spacing: 6

        GlyphButton {
            glyph: 0xf0425 // power
            size: 34
            fg: root.on || Voice.starting ? Theme.primary : Theme.on_surface
            onClicked: Voice.power()
        }

        // state dot with the mic level pulsing in it
        Item {
            Layout.preferredWidth: 22
            Layout.preferredHeight: 22
            visible: root.on || Voice.starting

            Rectangle {
                anchors.centerIn: parent
                width: 10 + (Voice.state === "listening" && !Voice.muted ? Voice.level * 12 : 0)
                height: width
                radius: width / 2
                color: Qt.alpha(root.stateColor, Voice.muted ? 0.25 : 0.9)

                Behavior on width {
                    NumberAnimation {
                        duration: 90
                    }
                }
            }
        }

        Text {
            Layout.fillWidth: true
            text: Voice.starting && !root.on ? "loading" : root.on ? (Voice.muted ? "muted" : Voice.state) : "voice off"
            color: Theme.on_surface_variant
            font.family: Theme.uiFont
            font.pixelSize: 12
        }

        GlyphButton {
            visible: root.on
            glyph: Voice.muted ? 0xf036d : 0xf036c // mic off / mic
            fg: Voice.muted ? Theme.error : Theme.on_surface
            onClicked: Voice.send("toggle_mute")
        }
        GlyphButton {
            visible: root.on
            glyph: 0xf04db // stop
            enabled: Voice.state === "speaking" || Voice.state === "thinking"
            onClicked: Voice.send("interrupt")
        }
        GlyphButton {
            visible: root.on
            glyph: 0xf0709 // restart: forget the conversation
            onClicked: Voice.send("reset")
        }
    }

    Text {
        Layout.fillWidth: true
        visible: root.on && Voice.heard !== ""
        text: Voice.heard
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        color: Theme.on_surface_variant
        font.family: Theme.uiFont
        font.pixelSize: 12
        font.italic: true
    }

    Text {
        Layout.fillWidth: true
        visible: root.on && Voice.reply !== ""
        text: Voice.reply
        wrapMode: Text.Wrap
        maximumLineCount: 5
        elide: Text.ElideRight
        color: Theme.on_surface
        font.family: Theme.uiFont
        font.pixelSize: 13
    }
}
