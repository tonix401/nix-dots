pragma Singleton

import Quickshell

// Which rofi-replacement menu is open ("" = none). Driven by the `menu` IPC target in shell.qml.
Singleton {
    property string active: ""
    // Text the launcher starts with: "calculator" is the launcher with the "=" prefix typed.
    property string query: ""

    function open(name) {
        query = name === "calculator" ? "=" : "";
        active = name === "calculator" ? "launcher" : name;
    }

    function toggle(name) {
        const target = name === "calculator" ? "launcher" : name;
        const q = name === "calculator" ? "=" : "";
        if (active === target && query === q)
            close();
        else
            open(name);
    }

    function close() {
        active = "";
    }
}
