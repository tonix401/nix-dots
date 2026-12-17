import QtQuick
import qs

// A round button that floats on its own (the voice card has no background). `toggled` lays an overlay of
// `tint` over it, like a switch that is on; the button stays fully opaque.
Rectangle {
    id: button

    property int glyph
    property bool toggled: false
    property color tint: Theme.primary
    property color fg: Theme.on_surface
    signal clicked

    implicitWidth: 46
    implicitHeight: 46
    radius: width / 2
    color: toggled ? Qt.tint(Theme.surface_container, Qt.alpha(tint, 0.42)) : buttonMouse.containsMouse && enabled ? Theme.surface_container_high : Theme.surface_container
    border.width: 1
    border.color: toggled ? Qt.alpha(tint, 0.6) : Theme.outline_variant
    opacity: enabled ? 1 : 0.4
    layer.enabled: true
    layer.effect: SoftShadow {}
    scale: buttonMouse.pressed && enabled ? 0.92 : 1

    Behavior on scale {
        NumberAnimation {
            duration: 80
        }
    }

    Text {
        anchors.centerIn: parent
        text: Theme.g(button.glyph)
        color: button.toggled ? button.tint : button.fg
        font.family: Theme.fontFamily
        font.pixelSize: 22
    }

    MouseArea {
        id: buttonMouse

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: button.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (button.enabled)
            button.clicked()
    }
}
