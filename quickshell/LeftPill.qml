import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

// Left pill: workspace dots + the app on the active workspace, in a black capsule
// that matches Island.qml. Hover to turn the dots into numbers, scroll to change
// workspace, click a dot to jump to it.
//
// shell.qml:
//     Variants { model: Quickshell.screens; delegate: LeftPill {} }
PanelWindow {
    id: win

    required property var modelData
    screen: modelData

    // ───────────── knobs ─────────────
    readonly property real topGap: 8.5       // same as Island.qml's topGap
    readonly property real pillH: 32         // same as Island.qml's idleH
    readonly property real minW: 58          // same as Island.qml's idleW
    readonly property real padX: 12          // content → capsule edge, per side
    readonly property real edgeGap: 10       // screen's left edge → pill
    readonly property real dotSize: 8
    readonly property real barW: 16          // width of the active workspace's bar
    readonly property real dotGap: 5
    readonly property real dotBig: 20        // numbered circles while hovered
    readonly property real nameGap: 9        // dots → app name
    readonly property real maxNameW: 200     // longer names are elided
    // app_id (lower case) → name, for apps that don't prettify well
    readonly property var appNames: ({
        "brave-browser": "Brave",
        "code": "VS Code",
        "dev.zed.zed": "Zed"
    })

    anchors { top: true; left: true }
    margins.left: edgeGap
    implicitWidth: 520
    implicitHeight: Math.ceil(topGap + pillH) + 1
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore      // the island already reserves the top strip
    mask: Region { item: pill }              // everything outside the pill is click-through
    WlrLayershell.namespace: "island-left"

    // ───────────── niri ─────────────
    // Talks to niri's socket directly, so no `niri msg` processes are spawned.
    readonly property string socketPath: Quickshell.env("NIRI_SOCKET") || ""
    property var wsById: ({})       // workspace id → niri workspace (all screens)
    property var nameById: ({})     // window id → app name
    property var dots: []           // this screen's workspaces, in order
    property string appName: ""     // app on this screen's active workspace

    function nameOf(w) {
        const appId = w.app_id || ""
        if (!appId) return w.title || ""
        const known = appNames[appId.toLowerCase()]
        if (known) return known
        const parts = appId.split(".")
        let name = parts.pop()
        // org.telegram.desktop → Telegram, not "Desktop"
        if (parts.length > 1 && /^(desktop|client|app)$/i.test(name)) name = parts.pop()
        name = name.replace(/[-_]+/g, " ")
        return name.charAt(0).toUpperCase() + name.slice(1)
    }

    function handle(line) {
        // The event's name is the first key. Check it before parsing, so the events
        // we ignore (window layouts, keyboard layouts, ...) cost next to nothing.
        const kind = line.slice(2, line.indexOf('"', 2))
        if (!/^(Workspace(sChanged|Activated|ActiveWindowChanged)|Window(sChanged|OpenedOrChanged|Closed))$/.test(kind))
            return
        const d = JSON.parse(line)[kind]

        if (kind === "WorkspacesChanged") {
            const map = {}
            for (const w of d.workspaces) map[w.id] = w
            wsById = map
        } else if (kind === "WorkspaceActivated") {
            const target = wsById[d.id]
            if (!target) return
            for (const k in wsById) {
                const w = wsById[k]
                if (w.output === target.output) w.is_active = w.id === d.id
            }
        } else if (kind === "WorkspaceActiveWindowChanged") {
            if (!wsById[d.workspace_id]) return
            wsById[d.workspace_id].active_window_id = d.active_window_id
        } else if (kind === "WindowsChanged") {
            const map = {}
            for (const w of d.windows) map[w.id] = nameOf(w)
            nameById = map
        } else if (kind === "WindowOpenedOrChanged") {
            const name = nameOf(d.window)
            if (nameById[d.window.id] === name) return    // just a new title, a move, ...
            nameById[d.window.id] = name
        } else {                                          // WindowClosed
            delete nameById[d.id]
            return    // niri reports the workspace's new active window separately
        }
        refresh()
    }

    function refresh() {
        const out = screen ? screen.name : ""
        const list = []
        for (const k in wsById)
            if (wsById[k].output === out) list.push(wsById[k])
        list.sort((a, b) => a.idx - b.idx)

        dots = list.map(w => ({
            id: w.id, idx: w.idx,
            active: w.is_active,
            busy: w.active_window_id !== null       // has at least one window
        }))

        const current = list.find(w => w.is_active)
        const winId = current ? current.active_window_id : null
        if (winId === null) appName = ""
        else if (nameById[winId] !== undefined) appName = nameById[winId]
        // otherwise it's a brand-new window niri describes in its next message:
        // keep the old name for that instant instead of flashing empty
    }

    function focusWorkspace(id) {
        actions.write(JSON.stringify({ Action: { FocusWorkspace: { reference: { Id: id } } } }) + "\n")
        actions.flush()
    }

    // dir: -1 = previous workspace, +1 = next (on this screen)
    function step(dir) {
        const next = dots[dots.findIndex(w => w.active) + dir]
        if (next) focusWorkspace(next.id)
    }

    onScreenChanged: refresh()

    Socket {
        id: events
        path: win.socketPath
        parser: SplitParser { onRead: line => win.handle(line) }
        onConnectedChanged: if (connected) { write('"EventStream"\n'); flush() }
        Component.onCompleted: connected = true
    }
    Socket {
        id: actions
        path: win.socketPath
        parser: SplitParser {}          // reads and discards niri's replies
        Component.onCompleted: connected = true
    }
    // reconnect if either socket drops
    Timer {
        interval: 2000
        repeat: true
        running: !events.connected || !actions.connected
        onTriggered: {
            if (!events.connected) events.connected = true
            if (!actions.connected) actions.connected = true
        }
    }

    // ───────────── animation state ─────────────
    // 0 = dots, 1 = numbered circles. One animation drives every dot.
    property real reveal: hit.containsMouse ? 1 : 0
    Behavior on reveal { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    // The name on screen trails `appName` by one quick fade, so it never pops.
    property string shownName: ""
    onAppNameChanged: {
        nameSwap.stop()
        fadeOut.duration = shownName === "" ? 0 : 60     // nothing to fade out: start at once
        nameSwap.start()
    }
    SequentialAnimation {
        id: nameSwap
        // Keep both targets constant. A target bound to appName is read before it
        // updates, which is what used to leave the new name invisible.
        NumberAnimation { id: fadeOut; target: label; property: "opacity"; to: 0 }
        ScriptAction { script: win.shownName = win.appName }
        NumberAnimation { target: label; property: "opacity"; to: 1; duration: 160; easing.type: Easing.OutCubic }
    }

    // ───────────── the pill ─────────────
    Rectangle {
        id: pill
        y: win.topGap
        width: Math.max(win.minW, Math.round(content.width) + 2 * win.padX)
        height: win.pillH
        radius: height / 2
        color: "#000000"
        visible: win.dots.length > 0      // appears once niri has reported in

        Item {
            id: content
            x: Math.max(win.padX, (pill.width - width) / 2)
            width: dotRow.width + nameBox.width
            height: parent.height

            Row {
                id: dotRow
                height: parent.height
                spacing: win.dotGap

                Repeater {
                    model: win.dots.length

                    Rectangle {
                        id: dot
                        required property int index
                        readonly property var ws: win.dots[index] || ({})

                        // eased, so switching workspace glides
                        property real act: ws.active ? 1 : 0
                        Behavior on act { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                        readonly property real restW: win.dotSize + (win.barW - win.dotSize) * act
                        // active solid, in use half lit, empty faint (dimmer once opened up)
                        readonly property real idle: (ws.busy ? 0.5 : 0.22) * (1 - 0.6 * win.reveal)

                        y: (parent.height - height) / 2
                        width: restW + (win.dotBig - restW) * win.reveal
                        height: win.dotSize + (win.dotBig - win.dotSize) * win.reveal
                        radius: height / 2
                        color: Qt.alpha(Theme.fg, act + (1 - act) * idle)

                        Label {
                            anchors.centerIn: parent
                            visible: opacity > 0
                            opacity: Math.max(0, 2 * win.reveal - 1)
                            text: dot.ws.idx || ""
                            color: dot.ws.active ? "#000000" : Qt.alpha(Theme.fg, dot.ws.busy ? 0.95 : 0.55)
                            font.family: Theme.font
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                    }
                }
            }

            // opens and closes to fit the name
            Item {
                id: nameBox
                x: dotRow.width
                height: parent.height
                width: win.shownName === "" ? 0
                     : win.nameGap + Math.min(Math.ceil(label.implicitWidth), win.maxNameW)
                Behavior on width { NumberAnimation { id: resize; duration: 200; easing.type: Easing.OutCubic } }

                // clips only while resizing, with some slack into the right padding
                Item {
                    width: parent.width + win.padX * 0.6
                    height: parent.height
                    clip: resize.running

                    Label {
                        id: label
                        x: win.nameGap
                        y: (parent.height - height) / 2 + 4 * (1 - opacity)    // rises into place
                        width: Math.min(Math.ceil(implicitWidth), win.maxNameW)
                        opacity: 0
                        text: win.shownName
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        color: Theme.time                  // same type as the island's clock
                        font.family: Theme.font
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                    }
                }
            }
        }

        // One area over the whole pill: hover, scroll and click.
        MouseArea {
            id: hit
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor

            // Scrolling adds up to one wheel notch (120), so a notch and a touchpad
            // swipe both move one workspace; the cooldown swallows touchpad inertia.
            property real acc: 0
            property double last: 0
            onWheel: e => {
                acc += e.angleDelta.y
                if (Math.abs(acc) < 120) return
                const dir = acc > 0 ? -1 : 1       // wheel up = previous
                acc = 0
                const now = Date.now()
                if (now - last < 180) return
                last = now
                win.step(dir)
            }

            // click a dot to jump to that workspace (with a few px of slack)
            onClicked: e => {
                const x = mapToItem(dotRow, e.x, e.y).x
                for (const dx of [0, -3, 3]) {
                    const item = dotRow.childAt(x + dx, dotRow.height / 2)
                    if (item && item.ws) { win.focusWorkspace(item.ws.id); return }
                }
            }
        }
    }
}
