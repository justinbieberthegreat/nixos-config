pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Backlight: read from sysfs, written with brightnessctl.
Singleton {
    id: root

    property string dev: ""
    property real max: 0
    property real value: 0              // 0..1
    readonly property bool available: dev !== "" && max > 0

    property real pending: -1
    property real lastSet: 0

    function set(frac) {
        const f = Math.max(0.01, Math.min(1, frac))
        value = f
        pending = f
        lastSet = Date.now()
        if (!sendT.running) sendT.start()
    }

    // throttle: at most one brightnessctl call per 60 ms while dragging
    Timer {
        id: sendT
        interval: 60
        onTriggered: {
            if (root.pending < 0) return
            Quickshell.execDetached(["brightnessctl", "-d", root.dev, "set", Math.round(root.pending * 100) + "%"])
            root.pending = -1
        }
    }

    Process {
        id: find
        running: true
        command: ["sh", "-c", `for d in /sys/class/backlight/*; do [ -r "$d/max_brightness" ] && echo "$(basename "$d") $(cat "$d/max_brightness")" && break; done`]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim().split(/\s+/)
                if (p.length >= 2) {
                    root.dev = p[0]
                    root.max = parseFloat(p[1])
                }
            }
        }
    }

    FileView {
        id: cur
        path: root.available ? "/sys/class/backlight/" + root.dev + "/brightness" : ""
        onLoaded: {
            if (Date.now() - root.lastSet < 500) return
            const v = parseFloat(text())
            if (!isNaN(v) && root.max > 0) root.value = Math.max(0, Math.min(1, v / root.max))
        }
    }

    // Hardware brightness keys update sysfs outside Quickshell. Poll at 100 ms
    // so the notch OSD responds promptly (instead of waiting up to 400 ms).
    Timer {
        interval: 100
        repeat: true
        running: root.available
        triggeredOnStart: true
        onTriggered: cur.reload()
    }
}
