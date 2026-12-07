pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications

// The notification daemon (org.freedesktop.Notifications), in place of swaync. Keeps every
// notification for the sidebar's history (SidePanel.qml) until it is dismissed, and lists the ones
// currently shown as toasts (NotificationPopups.qml). Rules (menus/NotifManager.qml) keep an app's
// notifications, or ones with some text, from popping up or out of both. Do not disturb, the rules and
// the apps seen so far are remembered across restarts; the history of what arrived is not, since it holds
// message contents.
Singleton {
    id: root

    // newest first; ones a rule added later hides stay tracked but unlisted, so removing it brings them back
    readonly property var list: server.trackedNotifications.values.filter(n => root.ruleFor(n.appName, n.summary, n.body)?.action !== "hide").reverse()
    property var popups: [] // shown as popups, newest first
    property var shownAt: ({}) // notification id -> Date it arrived
    property var left: ({}) // notification id -> ms its popup has left (0: stays until closed)
    property bool hovered: false // pointer on the popups: their time doesn't run out
    property bool dnd: false
    // { id, app, text, action, on }: a notification from `app` ("" = any) whose summary or body contains
    // `text` ("" = any) gets no popup (action "quiet") or is dropped altogether ("hide"). A rule with
    // neither an app nor a text matches nothing.
    property var rules: []
    property var apps: [] // app names that have sent notifications, for the rule editor
    property var history: [] // { nid, app, summary, body, time } of everything that arrived, newest first
    readonly property int historyLength: 200

    function newRule(fields) {
        return Object.assign({
            id: Date.now().toString(36) + Math.random().toString(36).slice(2, 6),
            app: "",
            text: "",
            action: "hide",
            on: true
        }, fields);
    }

    function ruleMatches(rule, app, summary, body) {
        if (!rule.on || (rule.app === "" && rule.text === ""))
            return false;
        return (rule.app === "" || rule.app === app) && (rule.text === "" || `${summary}\n${body}`.toLowerCase().includes(rule.text.toLowerCase()));
    }

    // The rule that applies; hiding wins over quieting when several match.
    function ruleFor(app, summary, body) {
        const hits = root.rules.filter(r => root.ruleMatches(r, app, summary, body));
        return hits.find(r => r.action === "hide") ?? hits[0] ?? null;
    }

    function setRules(next) {
        rules = next;
        popups.filter(n => ruleFor(n.appName, n.summary, n.body)).forEach(hidePopup);
        save();
    }

    function save() {
        state.setText(JSON.stringify({
            dnd: root.dnd,
            rules: root.rules,
            apps: root.apps
        }) + "\n");
    }

    // Same timeouts as the swaync config this replaced: low 5s, normal 10s, critical never.
    function timeout(n) {
        if (n.urgency === NotificationUrgency.Critical)
            return 0;
        if (n.expireTimeout > 0)
            return n.expireTimeout * 1000;
        return n.urgency === NotificationUrgency.Low ? 5000 : 10000;
    }

    function hidePopup(n) {
        popups = popups.filter(p => p !== n);
        // Transient ones are only meant to be seen, not kept in the center.
        if (n.transient && n.tracked)
            n.expire();
    }

    // The default action (clicking the card), then close it like swaync's hide-on-action.
    function activate(n) {
        const action = n.actions.find(a => a.identifier === "default");
        if (action)
            action.invoke();
        if (!n.resident)
            n.dismiss();
        hidePopup(n);
        Sidebar.close();
    }

    function clearAll() {
        for (const n of server.trackedNotifications.values.slice())
            n.dismiss();
    }

    function setDnd(on) {
        dnd = on;
        if (on)
            popups.filter(n => n.urgency !== NotificationUrgency.Critical).forEach(hidePopup);
        save();
    }

    // App icon, or the sender's image. Theme icons resolve to "" when the theme lacks them, so
    // nothing is drawn instead of the missing-image checkerboard.
    function iconFor(n) {
        const themed = name => name.startsWith("/") ? "file://" + name : name.includes("/") ? name : Quickshell.iconPath(name, true);
        if (n.image)
            return n.image.startsWith("image://icon/") ? themed(n.image.slice(13)) : n.image;
        if (n.appIcon)
            return themed(n.appIcon);
        const entry = n.desktopEntry ? DesktopEntries.byId(n.desktopEntry) : null;
        return entry ? themed(entry.icon) : "";
    }

    // The sidebar lists everything, so open toasts step aside while it's out.
    Connections {
        target: Sidebar
        function onOpenChanged() {
            if (Sidebar.open)
                root.popups.slice().forEach(root.hidePopup);
        }
    }

    NotificationServer {
        id: server

        keepOnReload: true
        persistenceSupported: true
        bodyMarkupSupported: true
        bodyHyperlinksSupported: true
        actionsSupported: true
        imageSupported: true

        onNotification: n => {
            if (n.appName && !root.apps.includes(n.appName)) {
                root.apps = root.apps.concat([n.appName]).sort((a, b) => a.localeCompare(b));
                root.save();
            }
            // a replacement (same id) updates its entry instead of adding one
            root.history = [{
                    nid: n.id,
                    app: n.appName,
                    summary: n.summary,
                    body: n.body,
                    time: new Date()
                }].concat(root.history.filter(h => h.nid !== n.id)).slice(0, root.historyLength);
            const rule = root.ruleFor(n.appName, n.summary, n.body);
            // left untracked, the server drops it at once
            if (rule?.action === "hide")
                return;
            n.tracked = true;
            root.shownAt[n.id] = new Date();
            n.closed.connect(() => root.popups = root.popups.filter(p => p !== n));
            if (rule || Sidebar.open || (root.dnd && n.urgency !== NotificationUrgency.Critical)) {
                if (n.transient)
                    n.expire();
                return;
            }
            root.left[n.id] = root.timeout(n);
            // A replacement (same id) takes the old one's place instead of stacking.
            root.popups = [n].concat(root.popups.filter(p => p.id !== n.id));
        }
    }

    Timer {
        interval: 250
        repeat: true
        running: root.popups.length > 0 && !root.hovered
        onTriggered: {
            for (const n of root.popups.slice()) {
                const ms = root.left[n.id];
                if (ms <= 0)
                    continue;
                root.left[n.id] = ms - interval;
                if (ms - interval <= 0)
                    root.hidePopup(n);
            }
        }
    }

    FileView {
        id: state
        path: Quickshell.statePath("notifications.json")
        printErrors: false
        blockLoading: true
        onLoaded: {
            try {
                const s = JSON.parse(text());
                root.dnd = s.dnd ?? false;
                // filters from before rules existed: { app } or { text }
                root.rules = s.rules ?? (s.filters ?? []).map(f => root.newRule({
                            app: f.app ?? "",
                            text: f.text ?? ""
                        }));
                root.apps = s.apps ?? [];
            } catch (e) {}
        }
    }
}
