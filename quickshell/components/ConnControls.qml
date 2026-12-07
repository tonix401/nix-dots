import QtQuick
import QtQuick.Layouts
import Quickshell.Bluetooth
import qs

// Wi-Fi, Bluetooth and Tailscale toggles in one row and the paired bluetooth devices. Network state
// comes from Net.
ColumnLayout {
    id: root

    readonly property var info: Net.info
    readonly property BluetoothAdapter adapter: Bluetooth.defaultAdapter
    readonly property bool btOn: adapter?.enabled ?? false
    readonly property var devices: (adapter?.devices.values ?? []).filter(d => d.paired || d.connected).sort((a, b) => b.connected - a.connected || a.name.localeCompare(b.name))
    readonly property int btConnected: devices.filter(d => d.connected).length

    spacing: 8

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Toggle {
            readonly property bool on: root.info.state === "wifi" || root.info.state === "ethernet"
            glyph: root.info.state === "ethernet" ? 0xef09 : on ? Util.bucket([0xf092f, 0xf091f, 0xf0922, 0xf0925, 0xf0928], root.info.signal) : 0xf092e
            label: {
                switch (root.info.state) {
                case "wifi":
                    return Privacy.mask(root.info.ssid);
                case "ethernet":
                    return "Ethernet";
                case "disconnected":
                    return "Not connected";
                default:
                    return "Wi-Fi off";
                }
            }
            active: on
            onClicked: Net.toggleWifi()
        }
        Toggle {
            glyph: root.btConnected > 0 ? 0xf00b1 : root.btOn ? 0xf00af : 0xf00b2
            label: !root.btOn ? "Bluetooth off" : root.btConnected > 0 ? `${root.btConnected} connected` : "Bluetooth on"
            active: root.btOn
            onClicked: Util.run("rfkill toggle bluetooth")
        }
        Toggle {
            glyph: 0xeb53
            label: Tailscale.up ? "Tailnet up" : "Tailnet down"
            active: Tailscale.up
            onClicked: Tailscale.toggle()
        }
    }

    Repeater {
        model: root.devices

        DeviceRow {
            required property BluetoothDevice modelData
            device: modelData
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        TextButton {
            text: "Wi-Fi settings"
            onClicked: Util.run("iwgtk")
        }
        TextButton {
            text: "Bluetooth settings"
            onClicked: Util.run("blueman-manager")
        }
    }

    component DeviceRow: Rectangle {
        id: row

        property BluetoothDevice device
        readonly property bool busy: device.state === BluetoothDeviceState.Connecting || device.state === BluetoothDeviceState.Disconnecting

        Layout.fillWidth: true
        Layout.preferredHeight: 34
        radius: 10
        color: rowMouse.containsMouse ? Theme.surface_container_high : "transparent"

        MouseArea {
            id: rowMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            enabled: root.btOn && !row.busy
            onClicked: row.device.connected = !row.device.connected
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 10
            spacing: 10

            Text {
                text: Theme.g(/audio|head/.test(row.device.icon) ? 0xf02cb : 0xf00af)
                color: row.device.connected ? Theme.primary : Theme.on_surface_variant
                font.family: Theme.fontFamily
                font.pixelSize: 18
            }
            Text {
                Layout.fillWidth: true
                text: Privacy.mask(row.device.name)
                elide: Text.ElideRight
                color: Theme.on_surface
                font.family: Theme.uiFont
                font.pixelSize: 13
                font.weight: row.device.connected ? Font.Medium : Font.Normal
            }
            // battery as a small bar instead of a number
            Rectangle {
                visible: row.device.batteryAvailable && row.device.connected
                Layout.preferredWidth: 24
                Layout.preferredHeight: 10
                radius: 3
                color: "transparent"
                border.width: 1
                border.color: Theme.on_surface_variant

                Rectangle {
                    x: 2
                    y: 2
                    width: (parent.width - 4) * row.device.battery
                    height: parent.height - 4
                    radius: 1
                    color: row.device.battery < 0.2 ? Theme.error : Theme.primary
                }
            }
            // Hi-Fi (A2DP) vs call mode (HSP/HFP); call mode is what makes a headset sound hollow
            Rectangle {
                readonly property var card: BtAudio.card(row.device.address)
                readonly property bool call: BtAudio.isCall(row.device.address)

                visible: row.device.connected && card !== null && card.hifi !== "" && card.call !== ""
                Layout.preferredWidth: modeText.implicitWidth + 14
                Layout.preferredHeight: 20
                radius: 10
                color: call ? Theme.error_container : modeMouse.containsMouse ? Theme.surface_container_highest : Theme.surface_container_high

                Text {
                    id: modeText
                    anchors.centerIn: parent
                    text: parent.call ? "Call" : "Hi-Fi"
                    color: parent.call ? Theme.on_error_container : Theme.on_surface_variant
                    font.family: Theme.uiFont
                    font.pixelSize: 11
                    font.weight: Font.Medium
                }
                MouseArea {
                    id: modeMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: BtAudio.setCall(row.device.address, !parent.call)
                }
            }
            Text {
                text: row.busy ? "…" : row.device.connected ? "Disconnect" : "Connect"
                color: Theme.primary
                font.family: Theme.uiFont
                font.pixelSize: 12
                font.weight: Font.Medium
            }
        }
    }
}
