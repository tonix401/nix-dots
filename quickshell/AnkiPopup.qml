import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.components

// The review card for Anki.qml: a dark backdrop over every screen and the card in its middle, on the
// screen that was focused when it opened. The backdrop takes the pointer and the card the keyboard,
// so nothing else can be used until the card is graded.
// Space / Return reveal, then grade Good; 1-4 grade, R replays the audio. Esc closes after
// Anki.freeAfter cards, or at once when there is no card (nothing due, or Anki not reachable).
// The deck name in the header opens a menu to pick the deck to learn from.
Scope {
    id: root

    property string screenName: ""

    Connections {
        target: Anki
        function onOpenChanged() {
            if (Anki.open)
                root.screenName = Hyprland.focusedMonitor?.name ?? "";
        }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: backdrop

            required property var modelData
            readonly property bool hasCard: modelData.name === root.screenName || !Quickshell.screens.some(s => s.name === root.screenName)

            screen: modelData
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            exclusionMode: ExclusionMode.Ignore
            visible: Anki.open
            color: Qt.rgba(0, 0, 0, 0.75)
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "quickshell-anki"
            WlrLayershell.keyboardFocus: hasCard ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            onVisibleChanged: {
                if (visible && hasCard)
                    panel.forceActiveFocus();
            }

            // Swallows clicks on the backdrop.
            MouseArea {
                anchors.fill: parent
            }

            Rectangle {
                id: panel
                visible: backdrop.hasCard
                anchors.centerIn: parent
                width: 520
                height: 400
                radius: 12
                clip: true
                color: Theme.surface
                focus: true

                Keys.onPressed: event => {
                    event.accepted = true;
                    if (event.key === Qt.Key_Escape) {
                        if (menu.visible)
                            menu.visible = false;
                        else if (Anki.canClose)
                            Anki.hide();
                    } else if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (Anki.revealed)
                            Anki.answer(3);
                        else
                            Anki.reveal();
                    } else if (event.key === Qt.Key_R)
                        Anki.play();
                    else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_4)
                        Anki.answer(event.key - Qt.Key_0);
                    else
                        event.accepted = false;
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 0
                    spacing: 0

                    // Header: deck, due count, replay.
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 34
                        color: Theme.surface_container_high

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: due.left
                            anchors.leftMargin: 14
                            anchors.rightMargin: 8
                            text: (Anki.deck === "" ? "All decks" : Anki.deck.split("::").pop()) + " ▾"
                            elide: Text.ElideRight
                            color: deckMouse.containsMouse ? Theme.primary : Theme.on_surface_variant
                            font.family: Theme.uiFont
                            font.pixelSize: 12

                            MouseArea {
                                id: deckMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: menu.visible = !menu.visible
                            }
                        }

                        Text {
                            id: due
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: replay.visible ? replay.left : parent.right
                            anchors.rightMargin: 8
                            text: Anki.dueCount + " due"
                            color: Theme.on_surface_variant
                            font.family: Theme.uiFont
                            font.pixelSize: 12
                        }

                        // Replays the side's audio.
                        Text {
                            id: replay
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.right
                            anchors.rightMargin: 14
                            visible: Anki.sounds.length > 0
                            text: "▶"
                            color: replayMouse.containsMouse ? Theme.primary : Theme.on_surface_variant
                            font.family: Theme.uiFont
                            font.pixelSize: 13

                            MouseArea {
                                id: replayMouse
                                anchors.fill: parent
                                anchors.margins: -8
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Anki.play()
                            }
                        }
                    }

                    // The card.
                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.margins: 16
                        contentHeight: Math.max(height, body.implicitHeight)
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        Text {
                            id: body

                            readonly property string content: {
                                if (Anki.error !== "")
                                    return Anki.error;
                                if (Anki.card)
                                    return Anki.revealed ? Anki.card.answer : Anki.card.question;
                                return Anki.busy ? "…" : "Nothing due";
                            }

                            width: parent.width
                            height: Math.max(implicitHeight, parent.height)
                            verticalAlignment: Text.AlignVCenter
                            horizontalAlignment: /<table/.test(content) ? Text.AlignLeft : Text.AlignHCenter
                            wrapMode: Text.Wrap
                            // Cards are HTML; a side without any tags is plain text, shown as Markdown.
                            textFormat: /<[a-z!\/][^>]*>/i.test(content) ? Text.RichText : Text.MarkdownText
                            color: Anki.error !== "" ? Theme.error : Theme.on_surface
                            font.family: Theme.uiFont
                            font.pixelSize: Anki.card ? (/<table/.test(content) ? 18 : 26) : 15
                            text: content
                            // The ▶ links Anki.clean() put in place of the sound markers.
                            onLinkActivated: link => {
                                if (link.startsWith("play:"))
                                    Anki.playFiles([decodeURIComponent(link.slice(5))]);
                            }
                            linkColor: Theme.primary

                            HoverHandler {
                                cursorShape: body.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor
                            }
                        }
                    }

                    // Show answer, then the grades.
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 14
                        Layout.rightMargin: 14
                        Layout.bottomMargin: 14
                        spacing: 8
                        visible: Anki.card !== null

                        TextButton {
                            visible: !Anki.revealed
                            text: "Show answer"
                            onClicked: Anki.reveal()
                        }

                        Repeater {
                            // Anki's own colors for the grades: red, orange, green, blue.
                            model: Anki.revealed ? [
                                {
                                    name: "Again",
                                    color: "#e5484d"
                                },
                                {
                                    name: "Hard",
                                    color: "#f08c00"
                                },
                                {
                                    name: "Good",
                                    color: "#30a46c"
                                },
                                {
                                    name: "Easy",
                                    color: "#3e8ee8"
                                }
                            ] : []

                            TextButton {
                                required property var modelData
                                required property int index
                                text: (index + 1) + "  " + modelData.name
                                fill: Qt.alpha(modelData.color, 0.25)
                                fillHover: Qt.alpha(modelData.color, 0.5)
                                textColor: modelData.color
                                onClicked: Anki.answer(index + 1)
                            }
                        }
                    }
                }

                Rectangle {
                    id: menu
                    visible: false
                    x: 8
                    y: 38
                    width: 260
                    height: Math.min(list.contentHeight, 220) + 8
                    radius: 8
                    color: Theme.surface_container_high
                    border.color: Theme.outline_variant
                    z: 10

                    ListView {
                        id: list
                        anchors.fill: parent
                        anchors.margins: 4
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: ["", ...Anki.decks]

                        delegate: Rectangle {
                            required property string modelData
                            width: list.width
                            height: 28
                            radius: 6
                            color: itemMouse.containsMouse ? Qt.alpha(Theme.primary, 0.2) : "transparent"

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.margins: 8
                                text: parent.modelData === "" ? "All decks" : parent.modelData.replace(/::/g, " › ")
                                elide: Text.ElideRight
                                color: parent.modelData === Anki.deck ? Theme.primary : Theme.on_surface
                                font.family: Theme.uiFont
                                font.pixelSize: 12
                            }

                            MouseArea {
                                id: itemMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    menu.visible = false;
                                    Anki.setDeck(parent.modelData);
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
