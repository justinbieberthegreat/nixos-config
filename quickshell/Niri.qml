pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Minimal niri IPC: listen to the event stream, and on any event re-query
// workspaces + focused window (debounced). Simple and robust across niri versions.
Singleton {
    id: root

    // [{ id, idx, name, output, is_active, is_focused, active_window_id }]
    property var workspaces: []
    // { id, title, app_id, ... } or null
    property var focused: null

    // Update the UI right away; the real state arrives a few ms later and replaces this.
    function activateLocal(idx) {
        const f = workspaces.find(w => w.is_focused)
        if (!f) return
        workspaces = workspaces.map(w => w.output !== f.output ? w
            : Object.assign({}, w, { is_active: w.idx === idx, is_focused: w.idx === idx }))
    }

    function focusWorkspace(idx) {
        activateLocal(idx)
        Quickshell.execDetached(["niri", "msg", "action", "focus-workspace", String(idx)])
    }

    function scrollWorkspace(up) {
        const f = workspaces.find(w => w.is_focused)
        if (f) {
            const target = f.idx + (up ? -1 : 1)
            if (workspaces.some(w => w.output === f.output && w.idx === target))
                activateLocal(target)
        }
        Quickshell.execDetached(["niri", "msg", "action", up ? "focus-workspace-up" : "focus-workspace-down"])
    }

    Process {
        command: ["niri", "msg", "--json", "event-stream"]
        running: true
        stdout: SplitParser {
            onRead: debounce.restart()
        }
    }

    Timer {
        id: debounce
        interval: 15
        onTriggered: {
            if (wsProc.running || winProc.running) {
                debounce.restart()
                return
            }
            wsProc.running = true
            winProc.running = true
        }
    }

    Process {
        id: wsProc
        command: ["niri", "msg", "--json", "workspaces"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.workspaces = JSON.parse(text) } catch (e) {}
            }
        }
    }

    Process {
        id: winProc
        command: ["niri", "msg", "--json", "focused-window"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.focused = JSON.parse(text) } catch (e) { root.focused = null }
            }
        }
    }

    Component.onCompleted: debounce.start()
}
