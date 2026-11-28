pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Notifications

// The island is your notification daemon: disable mako/dunst when using this.
Singleton {
    id: root

    // popup card
    property bool active: false
    property var current: null
    property string appName: ""
    property string summary: ""
    property string body: ""
    property bool critical: false

    // history list (newest first): { key, appName, summary, body, critical, time }
    property var history: []
    property int unread: 0
    property bool listOpen: false
    property int seq: 0

    // notifications older than this are dropped from the history automatically
    readonly property int maxAgeMs: 10 * 60 * 1000

    function prune() {
        const cutoff = Date.now() - maxAgeMs
        const kept = history.filter(h => h.time > cutoff)
        if (kept.length === history.length) return
        history = kept
        unread = Math.min(unread, history.length)
    }

    function dismiss() {
        active = false
        hide.stop()
        if (current) current.dismiss()
    }

    function remove(key) {
        history = history.filter(h => h.key !== key)
        unread = Math.min(unread, history.length)
    }

    function clearAll() {
        history = []
        unread = 0
    }

    function markRead() { unread = 0 }

    NotificationServer {
        keepOnReload: true
        bodySupported: true
        actionsSupported: false
        imageSupported: false

        onNotification: n => {
            n.tracked = true
            root.current = n
            root.appName = n.appName
            root.summary = n.summary
            root.body = n.body
            root.critical = n.urgency === NotificationUrgency.Critical

            root.seq = root.seq + 1
            const entry = {
                key: root.seq,
                desktopEntry: n.desktopEntry || "",
                appName: n.appName,
                summary: n.summary,
                body: n.body,
                critical: root.critical,
                time: Date.now()
            }
            root.history = [entry].concat(root.history).slice(0, 40)
            if (!root.listOpen) root.unread = root.unread + 1

            // Show notifications two seconds less than the app's requested
            // timeout (default 5s when it gives none). Keep a short readable minimum.
            // expireTimeout should be seconds; if it ever arrives as
            // milliseconds (e.g. 2500) convert it, and never keep a popup
            // on screen longer than 30 seconds.
            let t = n.expireTimeout
            if (t > 100) t = t / 1000
            let secs = t > 0 ? Math.max(1, t - 2) : 5
            if (root.critical) secs = Math.max(secs, 11)
            secs = Math.min(secs, 30)
            hide.interval = secs * 1000
            root.active = true
            hide.restart()
        }
    }

    Timer {
        id: hide
        onTriggered: root.active = false
    }

    // sweep expired notifications every 10 seconds
    Timer {
        interval: 10000
        running: true
        repeat: true
        onTriggered: root.prune()
    }
}
