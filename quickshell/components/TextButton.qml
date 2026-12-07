import QtQuick
import QtQuick.Layouts
import qs

// Pill-shaped text button filling its row.
Rectangle {
    id: button

    property alias text: label.text
    property color fill: Theme.surface_container_high // resting and hovered background
    property color fillHover: Theme.surface_container_highest
    property color textColor: Theme.on_surface
    signal clicked

    Layout.fillWidth: true
    Layout.preferredHeight: 32
    implicitWidth: label.implicitWidth + 32
    radius: 16
    color: buttonMouse.containsMouse ? fillHover : fill

    Text {
        id: label
        anchors.centerIn: parent
        color: button.textColor
        font.family: Theme.uiFont
        font.pixelSize: 12
    }

    MouseArea {
        id: buttonMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: button.clicked()
    }
}
