pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.components

// Network state for the bar's network block and the sidebar: link info from scripts/network.sh.
// Polls every 5 s while the sidebar is open, every 15 s otherwise (for the signal strength); link and
// address changes refresh it right away.
Singleton {
    id: root

    property var info: ({})

    function toggleWifi() {
        net.act(Util.wifiPowerCommand(info.state === "disabled"));
    }

    Poll {
        id: net
        command: [Quickshell.shellDir + "/scripts/network.sh"]
        interval: Sidebar.open ? 5000 : 15000
        onOutputChanged: {
            try {
                root.info = JSON.parse(output);
            } catch (e) {}
        }
    }

    // Connects, disconnects and Wi-Fi power show up as link/address events; they come in bursts.
    Process {
        command: ["ip", "monitor", "link", "address"]
        running: true
        stdout: SplitParser {
            onRead: settle.restart()
        }
    }

    Timer {
        id: settle
        interval: 300
        onTriggered: net.refresh()
    }
}
