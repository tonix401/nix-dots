import QtQuick
import QtQuick.Layouts
import qs

// A pill showing one setting's current value: its icon, the value's label and a chevron. A click asks
// the owner to open it (`toggle`), so the owner can keep at most one open. While `open`, the options
// drop down over whatever lies below, and picking one emits `picked(value)`.
Item {
    id: dropdown

    property int icon // nerd-font codepoint
    property var options: [] // {label, value}
    property var value
    property bool open: false
    signal toggle
    signal picked(var value)

    readonly property var current: options.find(o => o.value === value) ?? null

    Layout.fillWidth: true
    Layout.preferredWidth: 1
    implicitHeight: 30
    z: open ? 10 : 0
    opacity: enabled ? 1 : 0.55 // a value shown but not settable

    Rectangle {
        id: pill

        anchors.fill: parent
        radius: 15
        color: dropdown.open ? Qt.alpha(Theme.primary, 0.28) : pillMouse.containsMouse ? Theme.surface_container_highest : Theme.surface_container_high
        border.width: dropdown.open ? 1.5 : 0
        border.color: Theme.primary

        Behavior on color {
            ColorAnimation {
                duration: 120
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 10
            spacing: 8

            Text {
                text: Theme.g(dropdown.icon)
                color: Theme.primary
                font.family: Theme.fontFamily
                font.pixelSize: 15
            }

            Text {
                Layout.fillWidth: true
                text: dropdown.current?.label ?? ""
                elide: Text.ElideRight
                color: Theme.on_surface
                font.family: Theme.uiFont
                font.pixelSize: 12
            }

            Text {
                text: Theme.g(0xf0140) // chevron-down
                rotation: dropdown.open ? 180 : 0
                color: Theme.on_surface_variant
                font.family: Theme.fontFamily
                font.pixelSize: 14

                Behavior on rotation {
                    NumberAnimation {
                        duration: 140
                        easing.type: Easing.OutCubic
                    }
                }
            }
        }

        MouseArea {
            id: pillMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: dropdown.toggle()
        }
    }

    Rectangle {
        visible: dropdown.open
        y: pill.height + 4
        width: parent.width
        height: optionList.implicitHeight + 8
        radius: 12
        color: Theme.surface_container_high
        border.width: 1
        border.color: Theme.outline_variant

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true // keeps hover and clicks off the tiles below
        }

        Column {
            id: optionList // not `options`: an id would shadow the property of that name

            x: 4
            y: 4
            width: parent.width - 8

            Repeater {
                model: dropdown.options

                Rectangle {
                    id: option

                    required property var modelData
                    readonly property bool selected: modelData.value === dropdown.value

                    width: optionList.width
                    height: 28
                    radius: 8
                    color: optionMouse.containsMouse ? Theme.surface_container_highest : "transparent"

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: option.modelData.label
                        color: option.selected ? Theme.primary : Theme.on_surface
                        font.family: Theme.uiFont
                        font.pixelSize: 12
                        font.weight: option.selected ? Font.DemiBold : Font.Normal
                    }

                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        visible: option.selected
                        text: Theme.g(0xf012c) // check
                        color: Theme.primary
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                    }

                    MouseArea {
                        id: optionMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: dropdown.picked(option.modelData.value)
                    }
                }
            }
        }
    }
}
