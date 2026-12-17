import QtQuick
import QtQuick.Layouts
import qs

// The voice assistant (Voice.qml) as loose pieces on a transparent window, no card behind them:
//   left:  its face, the cat (VoiceCat.qml; a click on it interrupts), under it three round buttons (new
//          chat, mute, power). The mic lights up and pulses with the level while speech is detected.
//          Voice and language are not set here: the model changes them itself (set_voice, set_language),
//   right: what you said, and below it what it answers, each in a bubble as big as its text.
// There is no state title: the cat shows it (thinking, asleep while muted or loading), and the boxes say it
// while there is nothing to show.
Item {
    id: root

    // for the window's input mask: the pieces, not the empty space around them
    readonly property alias pieces: leftColumn
    readonly property alias chatView: thread
    readonly property alias workingBubble: working

    readonly property bool on: Voice.connected
    readonly property bool muted: Voice.muted
    readonly property string state: Voice.state
    readonly property bool busy: on && (state === "speaking" || state === "thinking")
    // Speech is being picked up (a short hold bridges the gaps between words)
    property bool micActive: false
    readonly property bool listeningNow: micActive && on && !muted

    // What the first bubble says when it isn't what you said: a status, or nothing (then it is hidden)
    readonly property string hint: {
        if (!on || state === "loading")
            return "Loading models…";
        if (state === "error")
            return "Something went wrong";
        if (muted)
            return "The microphone is off.";
        return "";
    }
    // Your words stay in the bubble until two minutes pass without speech, a reply or thinking
    property bool heardShown: false

    implicitWidth: layout.implicitWidth
    implicitHeight: layout.implicitHeight

    Connections {
        target: Voice

        function onHearingChanged() {
            if (Voice.hearing) {
                release.stop();
                root.micActive = true;
            } else {
                release.restart();
            }
        }
    }

    Connections {
        target: Voice

        function onHeardChanged() {
            root.heardShown = Voice.heard !== "";
            if (Voice.heard !== "") {
                chat.append({
                    "mine": true,
                    "text": Voice.heard,
                    "born": Date.now()
                });
                root.trimChat();
            } else {
                chat.clear(); // heard is only emptied by a reset (new chat)
            }
            quiet.restart();
        }
        function onReplyChanged() {
            // the reply of the turn is the last message and grows as it is written
            if (Voice.reply !== "") {
                const last = chat.count - 1;
                if (last >= 0 && !chat.get(last).mine) {
                    chat.setProperty(last, "text", Voice.reply);
                    chat.setProperty(last, "born", Date.now());
                } else {
                    chat.append({
                        "mine": false,
                        "text": Voice.reply,
                        "born": Date.now()
                    });
                    root.trimChat();
                }
            }
            quiet.restart();
        }
        function onConnectedChanged() {
            chat.clear(); // the daemon went away or came back: a new session
        }
        function onStateChanged() {
            if (Voice.state !== "listening")
                quiet.restart();
        }
        function onHearingChanged() {
            if (Voice.hearing)
                quiet.restart();
        }
    }

    Timer {
        id: quiet

        interval: 120000
        onTriggered: root.heardShown = false
    }

    // Every bubble lives for a minute (a reply that is still being written stays)
    Timer {
        interval: 1000
        running: chat.count > 0
        repeat: true
        onTriggered: {
            const now = Date.now();
            for (let i = chat.count - 1; i >= 0; i--)
                if (now - chat.get(i).born > 60000)
                    chat.remove(i);
        }
    }

    // At most five bubbles: the oldest go
    function trimChat() {
        while (chat.count > 5)
            chat.remove(0);
    }

    // The conversation, oldest first; new messages are added at the end
    ListModel {
        id: chat
    }

    Timer {
        id: release

        interval: 350
        onTriggered: root.micActive = false
    }

    RowLayout {
        id: layout

        anchors.fill: parent
        spacing: 14

        // ---- left: the face, the buttons, the voice ------------------------------------------
        ColumnLayout {
            id: leftColumn

            Layout.fillHeight: true
            Layout.preferredWidth: 158
            spacing: 10

            // the cat and the buttons sit at the bottom: they stay put while the chat grows upward
            Item {
                Layout.fillHeight: true
            }

            VoiceCat {
                size: 152
                Layout.alignment: Qt.AlignHCenter

                // a click on the cat cuts the reply off
                MouseArea {
                    anchors.fill: parent
                    enabled: root.busy
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Voice.send("interrupt")
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 10

                FloatButton {
                    glyph: 0xf0709 // restart: a new chat
                    enabled: root.on
                    onClicked: Voice.send("reset")
                }
                // the mic: an outline while it listens, filled and lit, with a halo that follows the level,
                // while speech is detected; red and crossed out when muted
                Item {
                    implicitWidth: 46
                    implicitHeight: 46

                    Rectangle {
                        anchors.centerIn: parent
                        width: 46 + 6 + (root.listeningNow ? Voice.level * 16 : 0)
                        height: width
                        radius: width / 2
                        color: Qt.alpha(Theme.primary, 0.25)
                        opacity: root.listeningNow ? 1 : 0

                        Behavior on width {
                            NumberAnimation {
                                duration: 90
                            }
                        }
                        Behavior on opacity {
                            NumberAnimation {
                                duration: 150
                            }
                        }
                    }
                    FloatButton {
                        anchors.centerIn: parent
                        glyph: root.muted ? 0xf036d : root.listeningNow ? 0xf036c : 0xf036e // mic off / mic / mic outline
                        tint: root.muted ? Theme.error : Theme.primary
                        toggled: root.muted || root.listeningNow
                        enabled: root.on
                        onClicked: Voice.send("toggle_mute")
                    }
                }
                FloatButton {
                    glyph: 0xf0425 // power
                    fg: root.on ? Theme.primary : Theme.on_surface_variant
                    onClicked: Voice.power()
                }
            }
        }

        // ---- right: what you said, what it answers; each bubble is as big as its text -------------
        ColumnLayout {
            Layout.fillHeight: true
            Layout.preferredWidth: 300
            spacing: 10

            Item {
                Layout.fillHeight: true
            }

            Bubble {
                Layout.alignment: Qt.AlignLeft
                visible: chat.count === 0 && root.hint !== ""
                text: root.hint
                textColor: Theme.on_surface_variant
                pixelSize: 16
            }

            // a chat: oldest message on top, the view stays at the newest
            Flickable {
                id: thread

                // `pad` of room around the bubbles, so the clip does not cut their shadows off
                readonly property int pad: 16

                Layout.preferredWidth: 300 + 2 * pad
                Layout.leftMargin: -pad
                Layout.bottomMargin: -pad
                visible: chat.count > 0
                implicitHeight: Math.min(contentHeight, 380 + 2 * pad)
                contentHeight: messages.implicitHeight + 2 * pad
                interactive: contentHeight > height
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                // a bubble is never cut off at the top: the oldest go until the rest fit
                onContentHeightChanged: {
                    if (chat.count > 1 && contentHeight > 380 + 2 * pad)
                        chat.remove(0);
                    contentY = Math.max(0, contentHeight - height);
                }

                Column {
                    id: messages

                    x: thread.pad
                    y: thread.pad
                    width: 300
                    spacing: 10

                    Repeater {
                        model: chat

                        Bubble {
                            // yours on the right, the assistant's on the left, each with its point at the bottom;
                            // the narrower maximum leaves a gap on the other side
                            x: model.mine ? messages.width - width : 0
                            tail: model.mine ? "right" : "left"
                            maxTextWidth: 240
                            text: model.text
                            italic: model.mine
                            pixelSize: 16
                            maxTextHeight: model.mine ? 68 : 320
                            follow: !model.mine
                        }
                    }
                }
            }

            // while it works without a sound: what it is doing (a tool call), or that it is thinking
            Bubble {
                id: working

                Layout.alignment: Qt.AlignLeft
                visible: root.on && (Voice.activity !== "" || (Voice.state === "thinking" && Voice.reply === "") || Voice.state === "compacting")
                text: (Voice.activity !== "" ? Voice.activity : Voice.state === "compacting" ? "Tidying up" : "Thinking") + " …"
                textColor: Theme.on_surface_variant
                pixelSize: 16

                SequentialAnimation on opacity {
                    running: working.visible
                    loops: Animation.Infinite
                    onRunningChanged: if (!running)
                        working.opacity = 1

                    NumberAnimation {
                        to: 0.5
                        duration: 800
                        easing.type: Easing.InOutSine
                    }
                    NumberAnimation {
                        to: 1
                        duration: 800
                        easing.type: Easing.InOutSine
                    }
                }
            }
        }
    }
}
