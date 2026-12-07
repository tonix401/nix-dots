import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.components

// Notification rules (the filter button in the sidebar's notification header), in two tabs:
// - History: everything that arrived since the shell started, the ones a rule caught dimmed and tagged
//   with it. Clicking one opens quick actions that turn it into a rule.
// - Rules: one card per rule (Notifs.rules) that unfolds like the sidebar's device picker, to pick the
//   app, the text, what happens (no popup / hide fully), switch it off or delete it.
// Keys: typing searches the open tab, Ctrl+Tab switches tabs, Ctrl+Z undoes a rule change, Esc closes.
PanelWindow {
    id: root

    property int tab: 0 // 0 history, 1 rules
    property string openRule: "" // id of the unfolded rule card
    property int openEntry: -1 // nid of the unfolded history card
    property var undoStack: [] // earlier rule lists, newest last
    readonly property string search: searchField.text.trim().toLowerCase()

    readonly property var historyShown: Notifs.history.filter(h => search === "" || `${h.app}\n${h.summary}\n${plain(h.body)}`.toLowerCase().includes(search))
    readonly property var rulesShown: Notifs.rules.filter(r => search === "" || title(r).toLowerCase().includes(search))

    function change(next) {
        undoStack = undoStack.concat([Notifs.rules]);
        Notifs.setRules(next);
    }

    function undo() {
        if (undoStack.length === 0)
            return;
        Notifs.setRules(undoStack[undoStack.length - 1]);
        undoStack = undoStack.slice(0, -1);
    }

    function update(id, fields) {
        change(Notifs.rules.map(r => r.id === id ? Object.assign({}, r, fields) : r));
    }

    // A new rule opens unfolded in the rules tab, ready to adjust.
    function add(fields) {
        const rule = Notifs.newRule(fields);
        change(Notifs.rules.concat([rule]));
        showRule(rule.id);
    }

    function showRule(id) {
        searchField.text = "";
        tab = 1;
        openRule = id;
    }

    function title(r) {
        if (r.app !== "" && r.text !== "")
            return `${r.app} · “${r.text}”`;
        return r.app !== "" ? r.app : r.text !== "" ? `“${r.text}”` : "New rule";
    }

    function caught(r) {
        return Notifs.history.filter(h => Notifs.ruleMatches(r, h.app, h.summary, h.body)).length;
    }

    // bodies may carry markup (bodyMarkupSupported)
    function plain(s) {
        return (s ?? "").replace(/<[^>]*>/g, "").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, "\"").replace(/&#39;/g, "'").replace(/&amp;/g, "&");
    }

    function short(s, n) {
        s = s.replace(/\s+/g, " ").trim();
        return s.length > n ? s.slice(0, n - 1) + "…" : s;
    }

    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? null
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusiveZone: 0
    exclusionMode: ExclusionMode.Normal
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-menu"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    MouseArea {
        anchors.fill: parent
        onClicked: Menus.close()
    }

    Item {
        anchors.fill: parent
        focus: true

        Keys.onPressed: event => {
            const ctrl = event.modifiers & Qt.ControlModifier;
            if (event.key === Qt.Key_Escape)
                Menus.close();
            else if (ctrl && event.key === Qt.Key_Z)
                root.undo();
            else if (ctrl && (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab))
                root.tab = 1 - root.tab;
            else if (!ctrl && event.text.length === 1 && event.text >= " ") {
                // typing anywhere searches
                searchField.input.forceActiveFocus();
                searchField.text += event.text;
            } else
                return;
            event.accepted = true;
        }

        Rectangle {
            id: box

            anchors.centerIn: parent
            scale: Theme.popoutScale // laid out at full size, smaller on small screens
            width: 620
            height: 660
            radius: 12
            color: Theme.surface
            border.width: 2
            border.color: Theme.primary

            MouseArea {
                anchors.fill: parent // swallow clicks so they don't close the menu
                onClicked: box.forceActiveFocus()
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 2 + 14
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Tabs {}

                    Field {
                        id: searchField
                        implicitHeight: 36
                        radius: 18
                        glyph: 0xf0349 // magnify
                        placeholder: root.tab === 0 ? "Search history" : "Search rules"
                        onCancelled: {
                            if (text !== "")
                                text = "";
                            else
                                Menus.close();
                        }
                    }

                    GlyphButton {
                        glyph: 0xf054c // undo
                        size: 34
                        enabled: root.undoStack.length > 0
                        onClicked: root.undo()
                    }
                }

                StackLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    currentIndex: root.tab

                    // ── history ──
                    Item {
                        ListView {
                            id: historyList
                            anchors.fill: parent
                            clip: true
                            spacing: 6
                            boundsBehavior: Flickable.StopAtBounds
                            model: ScriptModel {
                                values: root.historyShown
                            }
                            delegate: HistoryCard {}
                        }

                        Empty {
                            visible: root.historyShown.length === 0
                            glyph: 0xf02da // history
                            text: root.search !== "" ? "Nothing matches" : "Nothing has arrived since the shell started"
                        }
                    }

                    // ── rules ──
                    Flickable {
                        clip: true
                        contentHeight: rulesColumn.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds

                        ColumnLayout {
                            id: rulesColumn
                            width: parent.width
                            spacing: 6

                            Repeater {
                                model: ScriptModel {
                                    values: root.rulesShown
                                }
                                delegate: RuleCard {}
                            }

                            // add a rule, as an outlined slot under the cards
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 48
                                radius: 12
                                color: newMouse.containsMouse ? Theme.surface_container : "transparent"
                                border.width: 1
                                border.color: newMouse.containsMouse ? Theme.primary : Theme.outline_variant

                                Row {
                                    anchors.centerIn: parent
                                    spacing: 8

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: Theme.g(0xf0415) // plus
                                        color: Theme.primary
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 16
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "New rule"
                                        color: Theme.on_surface
                                        font.family: Theme.uiFont
                                        font.pixelSize: 13
                                    }
                                }

                                MouseArea {
                                    id: newMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.add({})
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Two tabs on one track, the active one under a highlight that slides between them.
    component Tabs: Rectangle {
        id: tabs

        // where the active tab is, reported by it; the first report places the highlight without sliding
        property real hx
        property real hw
        property bool placed: false

        implicitWidth: tabRow.implicitWidth + 8
        implicitHeight: 36

        Timer {
            interval: 50
            running: true
            onTriggered: tabs.placed = true
        }
        radius: height / 2
        color: Theme.surface_container_high

        Rectangle {
            x: 4 + tabs.hx
            y: 4
            width: tabs.hw
            height: parent.height - 8
            radius: height / 2
            color: Theme.primary

            Behavior on x {
                enabled: tabs.placed
                NumberAnimation {
                    duration: 180
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on width {
                enabled: tabs.placed
                NumberAnimation {
                    duration: 180
                    easing.type: Easing.OutCubic
                }
            }
        }

        Row {
            id: tabRow
            x: 4
            y: 4
            height: parent.height - 8

            Repeater {
                model: [[0xf02da, "History", Notifs.history.length], [0xf0233, "Rules", Notifs.rules.length]]

                Item {
                    id: tabItem
                    required property var modelData
                    required property int index
                    readonly property bool active: root.tab === index
                    readonly property color fg: active ? Theme.on_primary : Theme.on_surface

                    function report() {
                        if (!active)
                            return;
                        tabs.hx = x;
                        tabs.hw = width;
                    }

                    onActiveChanged: report()
                    onXChanged: report()
                    onWidthChanged: report()
                    Component.onCompleted: report()

                    width: tabContent.implicitWidth + 28
                    height: parent.height

                    Row {
                        id: tabContent
                        anchors.centerIn: parent
                        spacing: 7

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Theme.g(tabItem.modelData[0])
                            color: tabItem.fg
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: tabItem.modelData[1]
                            color: tabItem.fg
                            font.family: Theme.uiFont
                            font.pixelSize: 13
                            font.weight: Font.Medium
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: tabItem.modelData[2] > 0
                            text: tabItem.modelData[2]
                            color: Qt.alpha(tabItem.fg, 0.65)
                            font.family: Theme.uiFont
                            font.pixelSize: 11
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.tab = tabItem.index
                    }
                }
            }
        }
    }

    // A notification from the history; caught ones are dimmed and tagged with their rule.
    component HistoryCard: Rectangle {
        id: card

        required property var modelData
        readonly property var rule: Notifs.ruleFor(modelData.app, modelData.summary, modelData.body)
        readonly property bool open: root.openEntry === modelData.nid
        readonly property string app: modelData.app || "Unknown app"

        width: ListView.view.width
        implicitHeight: cardColumn.implicitHeight + 24
        radius: 12
        color: open || cardMouse.containsMouse ? Theme.surface_container : Theme.surface_container_low

        Behavior on implicitHeight {
            NumberAnimation {
                duration: 160
                easing.type: Easing.OutCubic
            }
        }

        MouseArea {
            id: cardMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openEntry = card.open ? -1 : card.modelData.nid
        }

        ColumnLayout {
            id: cardColumn

            x: 14
            y: 12
            width: parent.width - 28
            spacing: 3

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    text: `${card.app} · ${Qt.formatTime(card.modelData.time, "HH:mm")}`
                    elide: Text.ElideRight
                    color: Theme.on_surface_variant
                    font.family: Theme.uiFont
                    font.pixelSize: 11
                }

                // the rule that caught it; a click opens that rule
                Rectangle {
                    visible: card.rule !== null
                    Layout.preferredHeight: 22
                    Layout.preferredWidth: tagRow.implicitWidth + 16
                    radius: 11
                    color: tagMouse.containsMouse ? Theme.surface_container_highest : Qt.alpha(Theme.primary, 0.14)

                    Row {
                        id: tagRow
                        anchors.centerIn: parent
                        spacing: 5

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Theme.g(card.rule?.action === "quiet" ? 0xf009b : 0xf0209)
                            color: Theme.primary
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: card.rule?.action === "quiet" ? "No popup" : "Hidden"
                            color: Theme.primary
                            font.family: Theme.uiFont
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                    }

                    MouseArea {
                        id: tagMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.showRule(card.rule.id)
                    }
                }

                Chevron {
                    open: card.open
                }
            }

            Text {
                Layout.fillWidth: true
                visible: text !== ""
                text: card.modelData.summary
                elide: Text.ElideRight
                color: Theme.on_surface
                opacity: card.rule?.action === "hide" ? 0.55 : 1
                font.family: Theme.uiFont
                font.pixelSize: 13
                font.weight: Font.Medium
            }
            Text {
                Layout.fillWidth: true
                visible: text !== ""
                text: root.plain(card.modelData.body)
                wrapMode: Text.Wrap
                maximumLineCount: card.open ? 6 : 1
                elide: Text.ElideRight
                color: Theme.on_surface_variant
                opacity: card.rule?.action === "hide" ? 0.55 : 1
                font.family: Theme.uiFont
                font.pixelSize: 12
            }

            // quick rules from this notification
            Flow {
                Layout.fillWidth: true
                Layout.topMargin: 8
                visible: card.open
                spacing: 6

                Pill {
                    visible: card.modelData.app !== ""
                    glyph: 0xf0209
                    text: `Hide ${root.short(card.app, 20)}`
                    onClicked: root.add({
                        app: card.modelData.app
                    })
                }
                Pill {
                    visible: card.modelData.app !== ""
                    glyph: 0xf009b
                    text: `No popups from ${root.short(card.app, 20)}`
                    onClicked: root.add({
                        app: card.modelData.app,
                        action: "quiet"
                    })
                }
                Pill {
                    visible: card.modelData.summary !== ""
                    glyph: 0xf0233
                    text: `Hide “${root.short(card.modelData.summary, 24)}”`
                    onClicked: root.add({
                        text: card.modelData.summary.trim()
                    })
                }
            }
        }
    }

    // A rule: its summary on top, unfolding into its settings.
    component RuleCard: Rectangle {
        id: rule

        required property var modelData
        readonly property bool open: root.openRule === modelData.id
        readonly property int count: root.caught(modelData)
        readonly property bool empty: modelData.app === "" && modelData.text === ""
        property bool picking: false

        Layout.fillWidth: true
        implicitHeight: head.height + (open ? settings.implicitHeight + 14 : 0)
        clip: true
        radius: 12
        color: open ? Theme.surface_container : headMouse.containsMouse ? Theme.surface_container : Theme.surface_container_low

        onOpenChanged: if (!open)
            picking = false

        Behavior on implicitHeight {
            NumberAnimation {
                duration: 180
                easing.type: Easing.OutCubic
            }
        }

        Item {
            id: head
            width: parent.width
            height: 60

            MouseArea {
                id: headMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.openRule = rule.open ? "" : rule.modelData.id
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 14
                spacing: 12

                // what it does, as a round badge; dimmed while the rule is off
                Rectangle {
                    Layout.preferredWidth: 36
                    Layout.preferredHeight: 36
                    radius: 18
                    color: rule.modelData.on ? Qt.alpha(Theme.primary, 0.16) : Theme.surface_container_high

                    Text {
                        anchors.centerIn: parent
                        text: Theme.g(rule.modelData.action === "quiet" ? 0xf009b : 0xf0209)
                        color: rule.modelData.on ? Theme.primary : Theme.outline
                        font.family: Theme.fontFamily
                        font.pixelSize: 17
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        Layout.fillWidth: true
                        text: root.title(rule.modelData)
                        elide: Text.ElideRight
                        color: rule.modelData.on ? Theme.on_surface : Theme.on_surface_variant
                        font.family: Theme.uiFont
                        font.pixelSize: 13
                        font.weight: Font.Medium
                    }
                    Text {
                        Layout.fillWidth: true
                        text: rule.empty ? "Matches nothing" : !rule.modelData.on ? "Off" : `${rule.modelData.action === "quiet" ? "No popup" : "Hidden fully"} · ${rule.count} in history`
                        elide: Text.ElideRight
                        color: rule.empty ? Theme.primary : Theme.on_surface_variant
                        font.family: Theme.uiFont
                        font.pixelSize: 11
                    }
                }

                Chevron {
                    open: rule.open
                }
            }
        }

        ColumnLayout {
            id: settings

            y: head.height
            x: 14
            width: parent.width - 28
            spacing: 10
            opacity: rule.open ? 1 : 0

            Behavior on opacity {
                NumberAnimation {
                    duration: 140
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Theme.outline_variant
                opacity: 0.6
            }

            // the app, picked from the ones seen, like the sidebar's device picker
            Setting {
                label: "App"

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    radius: 8
                    color: appMouse.containsMouse || rule.picking ? Theme.surface_container_highest : Theme.surface_container_high

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8

                        Text {
                            Layout.fillWidth: true
                            text: rule.modelData.app || "Any app"
                            elide: Text.ElideRight
                            color: rule.modelData.app ? Theme.on_surface : Theme.on_surface_variant
                            font.family: Theme.uiFont
                            font.pixelSize: 12
                        }
                        Text {
                            text: Theme.g(rule.picking ? 0xf0143 : 0xf0140)
                            color: Theme.on_surface_variant
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                        }
                    }

                    MouseArea {
                        id: appMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: rule.picking = !rule.picking
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 84
                Layout.topMargin: -6
                visible: rule.picking
                spacing: 0

                Repeater {
                    model: rule.picking ? [""].concat(Notifs.apps.includes(rule.modelData.app) || rule.modelData.app === "" ? Notifs.apps : Notifs.apps.concat([rule.modelData.app])) : []

                    Rectangle {
                        id: choice
                        required property string modelData
                        readonly property bool selected: modelData === rule.modelData.app

                        Layout.fillWidth: true
                        Layout.preferredHeight: 30
                        radius: 8
                        color: choiceMouse.containsMouse ? Theme.surface_container_high : "transparent"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8

                            Text {
                                Layout.fillWidth: true
                                text: choice.modelData || "Any app"
                                elide: Text.ElideRight
                                color: choice.selected ? Theme.primary : Theme.on_surface
                                font.family: Theme.uiFont
                                font.pixelSize: 12
                                font.weight: choice.selected ? Font.Medium : Font.Normal
                            }
                            Text {
                                visible: choice.selected
                                text: Theme.g(0xf012c) // check
                                color: Theme.primary
                                font.family: Theme.fontFamily
                                font.pixelSize: 14
                            }
                        }

                        MouseArea {
                            id: choiceMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                rule.picking = false;
                                if (!choice.selected)
                                    root.update(rule.modelData.id, {
                                        app: choice.modelData
                                    });
                            }
                        }
                    }
                }
            }

            // text in the summary or body; saved when the field loses focus or on Enter
            Setting {
                label: "Contains"

                Field {
                    id: textField
                    implicitHeight: 32
                    placeholder: "Any text"
                    text: rule.modelData.text
                    onAccepted: box.forceActiveFocus()
                    onCancelled: {
                        text = rule.modelData.text;
                        box.forceActiveFocus();
                    }

                    Connections {
                        target: textField.input
                        function onEditingFinished() {
                            if (textField.text.trim() !== rule.modelData.text)
                                root.update(rule.modelData.id, {
                                    text: textField.text.trim()
                                });
                        }
                    }
                }
            }

            Setting {
                label: "Action"

                Row {
                    spacing: 6

                    Pill {
                        glyph: 0xf009b
                        text: "No popup"
                        active: rule.modelData.action === "quiet"
                        onClicked: if (!active)
                            root.update(rule.modelData.id, {
                                action: "quiet"
                            })
                    }
                    Pill {
                        glyph: 0xf0209
                        text: "Hide fully"
                        active: rule.modelData.action === "hide"
                        onClicked: if (!active)
                            root.update(rule.modelData.id, {
                                action: "hide"
                            })
                    }
                }
                Item {
                    Layout.fillWidth: true
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Switch {
                    on: rule.modelData.on
                    onToggled: root.update(rule.modelData.id, {
                        on: !rule.modelData.on
                    })
                }
                Text {
                    Layout.fillWidth: true
                    text: rule.modelData.on ? "On" : "Off"
                    color: Theme.on_surface_variant
                    font.family: Theme.uiFont
                    font.pixelSize: 12
                }
                GlyphButton {
                    glyph: 0xf0a7a // bin
                    fg: Theme.error
                    onClicked: root.change(Notifs.rules.filter(r => r.id !== rule.modelData.id))
                }
            }
        }
    }

    // a labelled row in a rule's settings
    component Setting: RowLayout {
        property string label

        Layout.fillWidth: true
        spacing: 12

        Text {
            Layout.preferredWidth: 72
            text: parent.label
            color: Theme.on_surface_variant
            font.family: Theme.uiFont
            font.pixelSize: 12
        }
    }

    component Switch: Rectangle {
        id: toggle

        property bool on
        signal toggled

        implicitWidth: 38
        implicitHeight: 22
        radius: height / 2
        color: on ? Theme.primary : Theme.surface_container_highest

        Behavior on color {
            ColorAnimation {
                duration: 150
            }
        }

        Rectangle {
            x: toggle.on ? parent.width - width - 3 : 3
            anchors.verticalCenter: parent.verticalCenter
            width: 16
            height: 16
            radius: 8
            color: toggle.on ? Theme.on_primary : Theme.outline

            Behavior on x {
                NumberAnimation {
                    duration: 150
                    easing.type: Easing.OutCubic
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: toggle.toggled()
        }
    }

    component Chevron: Text {
        property bool open

        text: Theme.g(0xf0140)
        rotation: open ? 180 : 0
        color: Theme.on_surface_variant
        font.family: Theme.fontFamily
        font.pixelSize: 16

        Behavior on rotation {
            NumberAnimation {
                duration: 160
                easing.type: Easing.OutCubic
            }
        }
    }

    component Empty: Column {
        property int glyph
        property string text

        anchors.centerIn: parent
        spacing: 8

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Theme.g(parent.glyph)
            color: Theme.outline
            font.family: Theme.fontFamily
            font.pixelSize: 28
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: parent.text
            color: Theme.on_surface_variant
            font.family: Theme.uiFont
            font.pixelSize: 12
        }
    }
}
