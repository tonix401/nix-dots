import QtQuick
import QtQuick.Layouts
import qs

// The voice assistant's card (Voice.qml), top to bottom:
//   1. what it is doing now (orb, state, language and voice) and the power button,
//   2. the conversation: what it heard and what it answers,
//   3. the three things you do during a chat, as labelled buttons,
//   4. settings: language, and the voice (a click lists them all).
ColumnLayout {
    id: root

    readonly property bool on: Voice.connected
    readonly property bool muted: Voice.muted
    readonly property string state: Voice.state
    property bool picking: false

    readonly property color stateColor: {
        if (!on)
            return Theme.outline;
        if (state === "error")
            return Theme.error;
        if (muted)
            return Theme.outline;
        if (state === "speaking")
            return Theme.tertiary;
        if (state === "thinking" || state === "compacting" || state === "loading")
            return Theme.secondary;
        return Theme.primary;
    }
    readonly property string stateTitle: {
        if (!on)
            return "Loading models…";
        if (state === "error")
            return "Something went wrong";
        if (state === "loading")
            return "Loading models…";
        if (muted)
            return "Muted";
        return ({
                listening: "Listening",
                thinking: "Thinking…",
                speaking: "Speaking",
                compacting: "Compacting…"
            })[state] ?? state;
    }

    readonly property var accents: ({
            a: "US",
            b: "UK",
            d: "DE",
            z: "中文"
        })
    readonly property var languages: [
        {
            code: "en",
            name: "English"
        },
        {
            code: "zh",
            name: "中文"
        },
        {
            code: "de",
            name: "Deutsch"
        }
    ]

    function languageName(code) {
        return languages.find(l => l.code === code)?.name ?? code;
    }

    // "af_heart" -> "Heart"
    function voiceName(id) {
        if (!id)
            return "";
        const name = id.slice(3);
        return name[0].toUpperCase() + name.slice(1);
    }

    // "af_heart" -> "Heart · US · female"
    function label(id) {
        if (!id)
            return "";
        return voiceName(id) + "  ·  " + (accents[id[0]] ?? "") + "  ·  " + (id[1] === "f" ? "female" : "male");
    }

    spacing: 14

    onOnChanged: if (!on)
        picking = false

    // ---- 1. status ----------------------------------------------------------------------------
    RowLayout {
        Layout.fillWidth: true
        spacing: 14

        // The orb: the mic level while listening, a slow pulse while speaking or thinking.
        Item {
            Layout.preferredWidth: 56
            Layout.preferredHeight: 56

            Rectangle {
                id: halo

                anchors.centerIn: parent
                width: 26 + (root.state === "listening" && !root.muted ? Voice.level * 30 : 0)
                height: width
                radius: width / 2
                color: Qt.alpha(root.stateColor, 0.28)
                scale: 1

                Behavior on width {
                    NumberAnimation {
                        duration: 90
                    }
                }

                SequentialAnimation on scale {
                    running: root.on && root.state === "speaking"
                    loops: Animation.Infinite
                    onRunningChanged: if (!running)
                        halo.scale = 1

                    NumberAnimation {
                        to: 1.45
                        duration: 520
                        easing.type: Easing.InOutSine
                    }
                    NumberAnimation {
                        to: 1
                        duration: 520
                        easing.type: Easing.InOutSine
                    }
                }
            }

            Rectangle {
                id: core

                anchors.centerIn: parent
                width: 26
                height: 26
                radius: 13
                color: root.stateColor

                SequentialAnimation on opacity {
                    running: root.on && (root.state === "thinking" || root.state === "compacting" || root.state === "loading") || !root.on
                    loops: Animation.Infinite
                    onRunningChanged: if (!running)
                        core.opacity = 1

                    NumberAnimation {
                        to: 0.35
                        duration: 650
                        easing.type: Easing.InOutSine
                    }
                    NumberAnimation {
                        to: 1
                        duration: 650
                        easing.type: Easing.InOutSine
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
                Layout.fillWidth: true
                text: root.stateTitle
                elide: Text.ElideRight
                color: Theme.on_surface
                font.family: Theme.uiFont
                font.pixelSize: 20
                font.weight: Font.Medium
            }
            // the current voice; a click lists them all
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: subtitle.implicitHeight + 6
                visible: root.on

                Row {
                    id: subtitle

                    spacing: 6

                    Text {
                        text: root.voiceName(Voice.voice)
                        color: subtitleMouse.containsMouse || root.picking ? Theme.primary : Theme.on_surface_variant
                        font.family: Theme.uiFont
                        font.pixelSize: 14
                    }
                    Text {
                        text: Theme.g(root.picking ? 0xf0143 : 0xf0140)
                        color: subtitleMouse.containsMouse || root.picking ? Theme.primary : Theme.on_surface_variant
                        font.family: Theme.fontFamily
                        font.pixelSize: 14
                    }
                }

                MouseArea {
                    id: subtitleMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.picking = !root.picking
                }
            }
        }

        // the language it listens and speaks, small; the switch for it is below
        Rectangle {
            visible: root.on && Voice.language !== ""
            implicitWidth: languageTag.implicitWidth + 14
            implicitHeight: 22
            radius: 11
            color: Theme.surface_container_highest

            Text {
                id: languageTag

                anchors.centerIn: parent
                text: ({
                        en: "EN",
                        zh: "中文",
                        de: "DE"
                    })[Voice.language] ?? Voice.language.toUpperCase()
                color: Theme.on_surface_variant
                font.family: Theme.uiFont
                font.pixelSize: 12
                font.weight: Font.Medium
            }

            // a click switches to the next language
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                enabled: Voice.state !== "loading"
                onClicked: {
                    const i = root.languages.findIndex(l => l.code === Voice.language);
                    Voice.send("language " + root.languages[(i + 1) % root.languages.length].code);
                }
            }
        }

        GlyphButton {
            glyph: 0xf0425 // power
            size: 40
            fg: root.on ? Theme.primary : Theme.on_surface_variant
            onClicked: Voice.power()
        }
    }

    // the voices, opened by a click on the subtitle
    ListView {
        id: voiceList

        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(contentHeight, 220)
        Layout.topMargin: -4
        visible: root.picking
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: Voice.voices

        // the current voice is in view when the list opens
        onVisibleChanged: if (visible)
            positionViewAtIndex(Math.max(0, Voice.voices.indexOf(Voice.voice)), ListView.Contain)

        delegate: Rectangle {
            id: choice

            required property string modelData
            readonly property bool selected: modelData === Voice.voice

            width: ListView.view.width
            height: 36
            radius: 10
            color: selected ? Qt.alpha(Theme.primary, 0.16) : choiceMouse.containsMouse ? Theme.surface_container_high : "transparent"

            Text {
                anchors.verticalCenter: parent.verticalCenter
                x: 12
                text: root.label(choice.modelData)
                color: choice.selected ? Theme.primary : Theme.on_surface
                font.family: Theme.uiFont
                font.pixelSize: 15
                font.weight: choice.selected ? Font.Medium : Font.Normal
            }

            MouseArea {
                id: choiceMouse

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Voice.send("voice " + choice.modelData);
                    root.picking = false;
                }
            }
        }
    }

    // ---- 2. conversation ----------------------------------------------------------------------
    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(talk.implicitHeight, 200) + 24
        visible: root.on
        radius: 14
        color: Theme.surface_container

        Flickable {
            id: scroller

            anchors.fill: parent
            anchors.margins: 12
            contentHeight: talk.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            // a long reply scrolls along as it is written
            onContentHeightChanged: if (contentHeight > height)
                contentY = contentHeight - height

            ColumnLayout {
                id: talk

                width: scroller.width
                spacing: 10

                Text {
                    Layout.fillWidth: true
                    visible: Voice.heard === "" && Voice.reply === ""
                    text: root.muted ? "The microphone is off." : "Say something…"
                    color: Theme.on_surface_variant
                    font.family: Theme.uiFont
                    font.pixelSize: 16
                }
                Text {
                    Layout.fillWidth: true
                    visible: Voice.heard !== ""
                    text: Voice.heard
                    wrapMode: Text.Wrap
                    color: Theme.on_surface_variant
                    font.family: Theme.uiFont
                    font.pixelSize: 15
                    font.italic: true
                }
                Text {
                    Layout.fillWidth: true
                    visible: Voice.reply !== ""
                    text: Voice.reply
                    wrapMode: Text.Wrap
                    color: Theme.on_surface
                    font.family: Theme.uiFont
                    font.pixelSize: 17
                    lineHeight: 1.15
                }
            }
        }
    }

    // ---- 3. actions ---------------------------------------------------------------------------
    RowLayout {
        Layout.fillWidth: true
        visible: root.on
        spacing: 8

        ActionButton {
            glyph: root.muted ? 0xf036d : 0xf036c // mic off / mic
            text: root.muted ? "Unmute" : "Mute"
            tint: Theme.error
            toggled: root.muted
            onClicked: Voice.send("toggle_mute")
        }
        ActionButton {
            glyph: 0xf04db // stop
            text: "Stop"
            enabled: root.state === "speaking" || root.state === "thinking"
            onClicked: Voice.send("interrupt")
        }
        ActionButton {
            glyph: 0xf0709 // restart
            text: "New chat"
            onClicked: Voice.send("reset")
        }
    }
}
