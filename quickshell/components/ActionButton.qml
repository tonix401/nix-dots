import QtQuick
import QtQuick.Layouts
import qs

// A labelled button: icon over a caption. `toggled` lights it up (a switch that is on).
Rectangle {
    id: action

    property int glyph
    property string text
    property bool toggled: false
    property color tint: Theme.primary
    signal clicked

    Layout.fillWidth: true
    Layout.preferredWidth: 1 // all four equally wide
    Layout.preferredHeight: 64
    radius: 14
    color: toggled ? Qt.alpha(tint, 0.2) : actionMouse.containsMouse && enabled ? Theme.surface_container_high : Theme.surface_container
    opacity: enabled ? 1 : 0.4

    ColumnLayout {
        anchors.centerIn: parent
        spacing: 4

        Text {
            Layout.alignment: Qt.AlignHCenter
            text: Theme.g(action.glyph)
            color: action.toggled ? action.tint : Theme.on_surface
            font.family: Theme.fontFamily
            font.pixelSize: 22
        }
        Text {
            Layout.alignment: Qt.AlignHCenter
            text: action.text
            color: action.toggled ? action.tint : Theme.on_surface_variant
            font.family: Theme.uiFont
            font.pixelSize: 13
        }
    }

    MouseArea {
        id: actionMouse

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: action.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (action.enabled)
            action.clicked()
    }
}
