import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets

// Standalone dock extracted from the old config. The old control center is intentionally omitted.
Scope {
    id: root

    // ---------- dock config ----------
    property var pinned: [
        "helium", "org.telegram.desktop", "discord", "io.github.amit9838.mousam", "spotify", "anki",
        "brave-origin", "com.stremio.Stremio", "zen-beta", "org.gnome.Papers",
        "com.anthropic.Claude", "codium", "app.drey.Dialect", "org.kde.okular",
        "org.gnome.gitlab.somas.Apostrophe"
    ]
    property int initTrigger: 0
    // Folders shown right next to the Trash. "~" is expanded to $HOME.
    property var folders: ["~/Downloads"]

    // Save pinned applications and their order in Quickshell's state directory.
    Process {
        command: ["mkdir", "-p", Quickshell.statePath(".")]
        running: true
    }

    FileView {
        id: dockPrefs
        path: Quickshell.statePath("dock.json")
        blockLoading: true
        printErrors: true
        onLoaded: {
            const saved = adapter.pinnedApps
            if (saved !== undefined && saved !== null)
                root.pinned = Array.from(saved)
            const savedFolders = adapter.folders
            if (savedFolders !== undefined && savedFolders !== null)
                root.folders = Array.from(savedFolders)
        }
        onAdapterUpdated: writeAdapter()
        JsonAdapter {
            property list<string> pinnedApps: [
                "helium", "org.telegram.desktop", "discord", "io.github.amit9838.mousam", "spotify", "anki",
                "brave-origin", "com.stremio.Stremio", "zen-beta", "org.gnome.Papers",
                "com.anthropic.Claude", "codium", "app.drey.Dialect", "org.kde.okular",
                "org.gnome.gitlab.somas.Apostrophe"
            ]
            property list<string> folders: ["~/Downloads"]
        }
    }

    function savePinned(next) {
        root.pinned = next.slice()
        dockPrefs.adapter.pinnedApps = next.slice()
    }

    function pinApp(appId, targetIndex) {
        const next = root.pinned.slice()
        const key = root.keyOf(appId)
        const existing = next.findIndex(id => root.keyOf(id) === key)
        let insertAt = Math.max(0, Math.min(targetIndex, next.length))
        let value = appId
        if (existing >= 0) {
            value = next[existing]
            next.splice(existing, 1)
            if (existing < insertAt) insertAt--
        }
        insertAt = Math.max(0, Math.min(insertAt, next.length))
        next.splice(insertAt, 0, value)
        root.savePinned(next)
    }

    function unpinApp(appId) {
        const key = root.keyOf(appId)
        const next = root.pinned.filter(id => root.keyOf(id) !== key)
        if (next.length !== root.pinned.length)
            root.savePinned(next)
    }

    // Drag & drop: `index` is the slot among the pinned apps *after* the dragged app is taken out.
    function placeApp(appId, index) {
        const key = root.keyOf(appId)
        let value = appId
        const found = root.pinned.find(id => root.keyOf(id) === key)
        if (found !== undefined) value = found
        const next = root.pinned.filter(id => root.keyOf(id) !== key)
        next.splice(Math.max(0, Math.min(index, next.length)), 0, value)
        if (next.join("\n") !== root.pinned.join("\n"))
            root.savePinned(next)
    }

    // ---------- folders ----------
    readonly property string homeDir: Quickshell.env("HOME") || ""

    function expandPath(p) {
        if (p === "~") return homeDir
        if (p.startsWith("~/")) return homeDir + p.slice(1)
        return p
    }

    function normPath(p) {
        const full = expandPath(p).replace(/\/+$/, "")
        return full === "" ? "/" : full
    }

    function folderName(p) {
        const full = normPath(p)
        if (full === homeDir) return "Home"
        const parts = full.split("/").filter(s => s !== "")
        return parts.length > 0 ? parts[parts.length - 1] : "/"
    }

    function folderIconName(p) {
        const full = normPath(p)
        if (full === homeDir) return "user-home"
        const rel = full.startsWith(homeDir + "/") ? full.slice(homeDir.length + 1) : ""
        switch (rel) {
        case "Downloads": return "folder-download"
        case "Documents": return "folder-documents"
        case "Pictures": return "folder-pictures"
        case "Music": return "folder-music"
        case "Videos": return "folder-videos"
        case "Desktop": return "user-desktop"
        default: return "folder"
        }
    }

    function folderIconSource(p) {
        return Quickshell.iconPath(folderIconName(p), "folder")
    }

    // Tries the same file managers as the Trash, then falls back to xdg-open.
    function openFolder(p) {
        Quickshell.execDetached(["sh", "-c",
            "d=\"$1\"; for fm in nautilus nemo caja thunar pcmanfm-qt pcmanfm dolphin; do " +
            "command -v $fm >/dev/null 2>&1 && exec $fm \"$d\"; done; exec xdg-open \"$d\"",
            "sh", normPath(p)])
    }

    function saveFolders(next) {
        root.folders = next.slice()
        dockPrefs.adapter.folders = next.slice()
    }

    function removeFolder(p) {
        const key = normPath(p)
        const next = root.folders.filter(f => normPath(f) !== key)
        if (next.length !== root.folders.length)
            saveFolders(next)
    }

    Timer {
        interval: 500
        running: true
        repeat: false
        onTriggered: root.initTrigger++
    }

    // ---------- dock look ----------
    // Light frosted-glass pane with a soft vertical sheen and a 1px light rim on the top and bottom edges
    // (it fades out before the straight sides). Niri blurs the capsule-shaped region behind this pane,
    // so keep the fill translucent. Retune the whole dock by editing this block only.
    // The right-click menu follows darkDock.
    readonly property bool darkDock: true

    // Glass density: lower values let more compositor blur show through.
    readonly property real glassOpacity: 0.3
    readonly property color dockFillTop: Qt.rgba(0.37, 0.377, 0.405, Math.min(1, 0.92 * glassOpacity))
    readonly property color dockFillBottom: Qt.rgba(0.32, 0.327, 0.355, Math.min(1, 0.92 * glassOpacity))
    // Rim colours (first two hex digits = opacity). dockRimMid is the colour on the straight sides: transparent.
    readonly property color dockRimTop: "#63ffffff"
    readonly property color dockRimMid: "#00ffffff"
    readonly property color dockRimBottom: "#46ffffff"
    // soft matte glow just inside the rim (what makes the edge look frosted instead of a hard line)
    readonly property color dockGlowTop: "#1cffffff"
    readonly property color dockGlowBottom: "#14ffffff"
    readonly property color dockGlowFade: "#00ffffff"
    readonly property real dockGlowDepth: 6
    // divider: a light 1-physical-pixel line that fades out at both ends, with a fainter dark line right
    // beside it. A light line alone almost vanishes over a bright backdrop and a dark one alone vanishes
    // over a dark backdrop; together the divider stays readable whatever the glass is blurring.
    // First two hex digits = opacity. Set separatorShade to "#00000000" for the light line only.
    // Keep each fade pair the same hue (white->white, black->black): fading towards a different hue would
    // pass through grey and show up as a dirty tint at the ends of the line.
    readonly property color separatorColor: "#59ffffff"
    readonly property color separatorColorFade: "#00ffffff"
    readonly property color separatorShade: "#26000000"
    readonly property color separatorShadeFade: "#00000000"
    readonly property real separatorHeightFrac: 0.75
    // fade-in when a divider appears (e.g. the first unpinned app opens)
    readonly property int separatorFadeMs: 200

    // Running indicator: small flat white dot
    readonly property int dotSize: 5
    readonly property color dotColorIdle: "#ffffff"
    readonly property color dotColorFocused: "#ffffff"
    // centred in the strip between the icon slot and the bottom edge of the dock, so it never pokes out
    readonly property int dotGap: Math.round((dockPadBottom - dotSize) / 2)

    // Right-click menu styling
    readonly property color menuColor: darkDock ? "#26262b" : "#f6f6f8"
    readonly property color menuText: darkDock ? "#f4f4f6" : "#1c1c1e"
    readonly property color menuDim: darkDock ? "#8e8e98" : "#86868b"
    // soft translucent highlight instead of a solid accent block
    readonly property color menuHover: darkDock ? "#24ffffff" : "#14000000"
    readonly property color menuHoverText: menuText
    readonly property color menuAccent: "#0a84ff"
    readonly property color menuDanger: darkDock ? "#ff6961" : "#d70015"
    readonly property color menuSep: darkDock ? "#3a3a42" : "#e2e2e6"
    readonly property color menuBorder: darkDock ? "#3c3c44" : "#d8d8dc"
    readonly property int menuRadius: 16

    // macOS Tahoe dock proportions, measured on Tahoe screenshots scaled to the same icon size as this dock.
    // All ratios are of the VISIBLE icon size V:
    //   padding on all four sides    0.30 V
    //   gap between icons            0.30 V
    //   gap across the divider       0.85 V
    //   corner radius                0.50 V   (a plain circular arc)
    //   dock height                  ~1.6 V
    // Everything is derived from slotSize, so changing that one number scales the whole dock.
    // iconInsetFrac is the transparent margin the icon theme bakes into every icon (WhiteSur: ~6.8% per side,
    // checked against the icon-width / icon-pitch ratio in screenshots); it is subtracted so the padding is
    // measured to the visible edge of the icon.
    readonly property int slotSize: 51
    readonly property int gap: 9
    readonly property int sepW: 17
    readonly property real iconInsetFrac: 3 / 44
    readonly property real iconInset: slotSize * iconInsetFrac
    readonly property real iconVisible: slotSize - 2 * iconInset
    // fraction of the visible icon size; lower = less round (Tahoe measures 0.50)
    readonly property real dockRadiusFrac: 0.50
    readonly property int dockRadius: Math.round(dockRadiusFrac * iconVisible)
    readonly property int dockMargin: 4
    readonly property int hideDelay: 150
    readonly property bool showOnEmptyWorkspace: true
    readonly property real maxZoom: 1.45
    readonly property real zoomSpread: 1.25 * slotSize
    // extra room between the dock's left/right edge and the first/last icon
    readonly property int dockPadXExtra: 2
    readonly property int dockPadX: Math.round(0.30 * iconVisible - iconInset) + dockPadXExtra
    readonly property int dockPadTop: Math.round(0.33 * iconVisible - iconInset)
    readonly property int dockPadBottom: Math.round(0.33 * iconVisible - iconInset)
    readonly property int dockHeight: slotSize + dockPadTop + dockPadBottom
    readonly property real spreadAmp: (slotSize / (slotSize + gap)) * (maxZoom - 1) * zoomSpread * 1.2533

    // ---------- right-click menu ----------
    property bool menuOpen: false
    property string menuScreen: ""
    property real menuCenterX: 0
    property bool menuGutter: false
    // negative = the menu sits further to the left of the clicked icon
    readonly property real menuOffsetX: -60
    property var menuItems: []

    // ---------- drag: reorder / pin inside the dock, drop on the desktop to open ----------
    property bool dragActive: false
    property string dragScreen: ""
    property string dragKey: ""
    property string dragIconSource: ""
    property real dragIconSize: 45
    property real dragX: 0
    property real dragY: 0
    // insertion slot among the pinned apps (dragged app excluded); -1 = pointer is outside the dock
    property int dragTarget: -1
    property string landingKey: ""
    property string ghostState: "idle"      // idle | drag | land | launch
    property real ghostScaleTarget: 1
    property bool ghostSnap: false
    property bool gapSnap: false
    property bool landSnap: false
    // grab offset: the ghost starts on the icon and glides under the cursor
    property real dragOffX: 0
    property real dragOffY: 0
    readonly property int gapDuration: 240
    // duration of the dock re-layout when an app opens or closes (dock edges, centring and icons share it)
    readonly property int layoutDuration: 160
    readonly property int landDuration: 260
    readonly property real dragThreshold: 10
    readonly property real dropMargin: 30

    readonly property int pinnedCount: {
        let n = 0
        for (let i = 0; i < model.length; i++)
            if (model[i].pinned === true) n++
        return n
    }
    readonly property int dragSrc: dragActive ? model.findIndex(m => m.key === dragKey) : -1

    // The landing ends in a single frame: the real icon appears exactly where the ghost was, with no cross-fade.
    Timer {
        id: landClear
        interval: root.landDuration + 20
        onTriggered: {
            root.landSnap = true
            root.landingKey = ""
            if (root.ghostState === "land") root.ghostState = "idle"
            root.landSnap = false
        }
    }
    Timer { id: gapRelease; interval: 60; onTriggered: root.gapSnap = false }
    ParallelAnimation {
        id: pickup
        NumberAnimation { target: root; property: "dragOffX"; to: 0; duration: 180; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "dragOffY"; to: 0; duration: 180; easing.type: Easing.OutCubic }
    }
    Timer { id: launchEnd; interval: 340; onTriggered: if (root.ghostState === "launch") root.ghostState = "idle" }

    function beginDrag(item, entry, screenName, size, startScale, offX, offY) {
        landClear.stop()
        launchEnd.stop()
        gapRelease.stop()
        gapSnap = false
        landSnap = false
        landingKey = ""
        dragKey = item.key
        dragIconSource = iconFor(item.appId, entry)
        dragIconSize = size
        dragScreen = screenName
        dragTarget = -1
        ghostState = "drag"
        ghostSnap = true
        ghostScaleTarget = startScale
        ghostSnap = false
        ghostScaleTarget = 1.12
        pickup.stop()
        dragOffX = offX
        dragOffY = offY
        pickup.restart()
        dragActive = true
    }

    function cancelDrag() {
        pickup.stop()
        dragActive = false
        dragTarget = -1
        ghostState = "idle"
    }

    function openMenu(app, screenName, centerX) {
        const items = []
        items.push({ kind: "header", label: app.name })
        if (app.windows.length > 0) {
            for (let i = 0; i < app.windows.length; i++)
                items.push({ kind: "window", label: app.windows[i].title || app.name, ref: app.windows[i] })
            items.push({ kind: "sep" })
        }
        // "New Window" / "Open" first, then the app's own desktop actions (skipping the duplicate "New Window")
        const newLabel = app.windows.length > 0 ? "New Window" : "Open"
        items.push({ kind: "new", label: newLabel, appId: app.appId })
        if (app.entry && app.entry.actions) {
            for (let i = 0; i < app.entry.actions.length; i++) {
                const a = app.entry.actions[i]
                if ((a.name || "").toLowerCase() === newLabel.toLowerCase()) continue
                items.push({ kind: "action", label: a.name, ref: a })
            }
        }
        items.push({ kind: "sep" })
        items.push({ kind: app.pinned ? "unpin" : "pin", label: app.pinned ? "Remove from Dock" : "Keep in Dock", appId: app.appId })
        if (app.windows.length > 0) {
            items.push({ kind: "sep" })
            items.push({ kind: "closeall", label: "Close All Windows", refs: app.windows })
        }
        menuItems = items
        menuGutter = app.windows.length > 0
        menuScreen = screenName
        menuCenterX = centerX
        menuOpen = true
    }

    function showMenu(items, screenName, centerX) {
        menuItems = items
        menuGutter = false
        menuScreen = screenName
        menuCenterX = centerX
        menuOpen = true
    }

    function openFolderMenu(path, screenName, centerX) {
        showMenu([
            { kind: "header", label: folderName(path) },
            { kind: "openfolder", label: "Open", path: path },
            { kind: "sep" },
            { kind: "removefolder", label: "Remove from Dock", path: path }
        ], screenName, centerX)
    }

    function openTrashMenu(screenName, centerX) {
        showMenu([
            { kind: "header", label: "Trash" },
            { kind: "opentrash", label: "Open Trash" }
        ], screenName, centerX)
    }

    function runMenuItem(item) {
        menuOpen = false
        if (item.kind === "window") item.ref.activate()
        else if (item.kind === "new") launchApp(item.appId)
        else if (item.kind === "pin") pinApp(item.appId, pinned.length)
        else if (item.kind === "unpin") unpinApp(item.appId)
        else if (item.kind === "openfolder") openFolder(item.path)
        else if (item.kind === "removefolder") removeFolder(item.path)
        else if (item.kind === "opentrash") Quickshell.execDetached(trashCommand)
        else if (item.kind === "action") item.ref.execute()
        else if (item.kind === "closeall") {
            for (let i = 0; i < item.refs.length; i++) item.refs[i].close()
        }
    }

    readonly property bool showBadges: true
    readonly property bool clearBadgeOnClick: true
    // 0 flat classic, 1 squircle, 2 magenta, 3 dark chip, 4 minimal dot, 5 macOS (see Badge.qml)
    readonly property int badgeStyle: 5
    // ring that separates the badge from the icon; keep it close to the dock body colour
    readonly property color badgeRingColor: "#4f5157"
    // badge centre, as a fraction of the icon size, measured inward from the icon's top-right corner.
    // Bigger numbers pull the badge further onto the icon, smaller ones push it out past the corner.
    readonly property real badgeInsetX: 0.125
    readonly property real badgeInsetY: 0.125
    // badge diameter as a fraction of the icon size (smaller = smaller badge)
    readonly property real badgeSize: 0.48

    function notificationMatches(h, key, name) {
        const de = (h.desktopEntry || "").toLowerCase()
        const an = (h.appName || "").toLowerCase()
        const nm = (name || "").toLowerCase()
        const byEntry = de.length >= 3 && (de === key || key.startsWith(de) || de.startsWith(key))
        const byName = nm !== "" && an !== "" && (an === nm || an.indexOf(nm) >= 0 || nm.indexOf(an) >= 0)
        return byEntry || byName
    }

    function notificationCount(key, name) {
        let count = 0
        for (const h of Notifs.history)
            if (notificationMatches(h, key, name)) count++
        return count
    }

    function clearBadge(key, name) {
        Notifs.history = Notifs.history.filter(h => !notificationMatches(h, key, name))
        Notifs.unread = Math.min(Notifs.unread, Notifs.history.length)
    }

    function trashIconSource() {
        return Quickshell.iconPath(trashFull ? "user-trash-full" : "user-trash", "user-trash")
    }

    function iconFor(appId, entry) {
        const overrides = {
            "chatgpt": "chatgpt",
            "com.anthropic.claude": "claude-desktop",
            "codium": "vscodium",
            "zen-beta": "zen-browser",
            "helium": "helium"
        }
        const key = (appId || "").toLowerCase()
        const name = overrides[key] || (entry && entry.icon ? entry.icon : appId)
        return Quickshell.iconPath(name, "application-x-executable")
    }

    function entryFor(id) {
        return DesktopEntries.heuristicLookup(id)
    }

    property var pendingLaunches: []
    property int launchRetryTicks: 0

    function launchApp(appId) {
        const entry = entryFor(appId)
        if (entry) {
            entry.execute()
            return
        }
        pendingLaunches = [...pendingLaunches, appId]
        launchRetryTicks = 0
        launchRetryTimer.restart()
    }

    Timer {
        id: launchRetryTimer
        interval: 250
        repeat: true
        onTriggered: {
            const waiting = []
            for (const appId of root.pendingLaunches) {
                const entry = root.entryFor(appId)
                if (entry) entry.execute()
                else waiting.push(appId)
            }
            root.pendingLaunches = waiting
            root.launchRetryTicks++
            if (waiting.length === 0 || root.launchRetryTicks >= 80) {
                stop()
                if (waiting.length > 0)
                    console.warn("Dock: desktop entries unavailable:", waiting.join(", "))
                root.pendingLaunches = []
                root.launchRetryTicks = 0
            }
        }
    }

    function keyOf(id) {
        const e = entryFor(id)
        return (e ? e.id : id).toLowerCase()
    }

    readonly property var model: {
        const _dep1 = DesktopEntries.applications
        const _dep2 = root.initTrigger
        const _dep3 = root.folders
        const out = []
        const extra = []
        const seen = {}
        for (const p of pinned) {
            const k = keyOf(p)
            if (seen[k]) continue
            seen[k] = true
            out.push({ key: k, appId: p, pinned: true })
        }
        for (const t of ToplevelManager.toplevels.values) {
            if (!t.appId) continue
            const k = keyOf(t.appId)
            if (seen[k]) continue
            seen[k] = true
            extra.push({ key: k, appId: t.appId, pinned: false })
        }
        // macOS layout: pinned | divider | running (unpinned) apps | divider | folders, Trash
        // The first divider only exists while there are running apps that are not pinned.
        if (extra.length > 0) {
            out.push({ key: "__sep_running__", sep: true })
            for (const e of extra) out.push(e)
        }
        out.push({ key: "__sep__", sep: true })
        const seenFolders = {}
        for (const f of root.folders) {
            const p = normPath(f)
            if (seenFolders[p]) continue
            seenFolders[p] = true
            out.push({ key: "folder:" + p, folder: true, path: f })
        }
        out.push({ key: "__trash__", trash: true })
        return out
    }

    readonly property int sepCount: {
        let n = 0
        for (let i = 0; i < model.length; i++)
            if (model[i].sep === true) n++
        return n
    }
    readonly property real modelWidth: model.length * slotSize + (model.length - 1) * gap - sepCount * (slotSize - sepW)

    property var trashCommand: ["sh", "-c",
        "d=\"${XDG_DATA_HOME:-$HOME/.local/share}/Trash/files\"; mkdir -p \"$d\"; " +
        "for fm in nautilus nemo caja thunar pcmanfm-qt pcmanfm; do " +
        "command -v $fm >/dev/null 2>&1 && exec $fm trash:///; done; " +
        "command -v dolphin >/dev/null 2>&1 && exec dolphin trash:/; " +
        "exec xdg-open \"$d\""]

    property bool trashFull: false

    // One long-lived shell that prints 1/0 every 4s. The old Timer spawned a new process from the UI
    // thread every 4s, which could cost a frame (a periodic micro-stutter during animations).
    Process {
        id: trashWatch
        running: true
        command: ["sh", "-c",
            "d=\"${XDG_DATA_HOME:-$HOME/.local/share}/Trash/files\"; " +
            "while :; do " +
            "if [ -n \"$(ls -A \"$d\" 2>/dev/null | head -n 1)\" ]; then echo 1; else echo 0; fi; " +
            "sleep 4; done"]
        stdout: SplitParser { onRead: data => root.trashFull = data.trim() === "1" }
    }

    property var emptyOutputs: ({})

    // Each event-stream line is one JSON object whose first key is the event name. Only these events can
    // change "is the active workspace empty?". Everything else (title changes arrive as WindowOpenedOrChanged,
    // resizes as WindowLayoutsChanged, plus focus timestamps, urgency, keyboard layout, overview...) is ignored,
    // so a busy browser no longer spawns `niri msg workspaces` over and over.
    readonly property var relevantEvent: /^\s*\{\s*"(WorkspacesChanged|WorkspaceActivated|WorkspaceActiveWindowChanged|WindowClosed)"/

    Process {
        id: events
        command: ["niri", "msg", "--json", "event-stream"]
        running: true
        stdout: SplitParser { onRead: data => { if (root.relevantEvent.test(data)) refresh.restart() } }
        onExited: restartEvents.start()
    }
    Timer { id: restartEvents; interval: 2000; onTriggered: events.running = true }
    Timer {
        id: refresh
        // short: only a burst of related workspace events needs to be merged into one fetch
        interval: 12
        onTriggered: fetch.running ? refresh.restart() : fetch.running = true
    }
    Process {
        id: fetch
        command: ["niri", "msg", "--json", "workspaces"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const out = {}
                    for (const ws of JSON.parse(text)) {
                        if (ws.is_active && ws.output) out[ws.output] = (ws.active_window_id === null)
                    }
                    root.emptyOutputs = out
                } catch (e) {}
            }
        }
    }
    Component.onCompleted: fetch.running = true

    // ---------- right-click menu overlay ----------
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: menuWin
            required property var modelData
            screen: modelData
            visible: root.menuOpen && root.menuScreen === modelData.name
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "qs-dock-menu"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

            onVisibleChanged: if (visible) popAnim.restart()

            Item {
                anchors.fill: parent
                focus: true
                Keys.onEscapePressed: root.menuOpen = false
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                    onClicked: root.menuOpen = false
                }
                Item {
                    id: menuBox
                    property real pop: 1
                    width: 248
                    height: menuCol.implicitHeight + 12
                    // whole pixels only: a fractional position makes the text blurry
                    x: Math.round(Math.max(10, Math.min(parent.width - width - 10, root.menuCenterX - width / 2 + root.menuOffsetX)))
                    y: Math.round(parent.height - root.dockMargin - root.dockHeight - height - 16)
                    opacity: Math.min(1, pop * 1.4)
                    // pops in from the clicked icon
                    transform: Scale {
                        origin.x: Math.max(0, Math.min(menuBox.width, root.menuCenterX - menuBox.x))
                        origin.y: menuBox.height
                        xScale: 0.9 + 0.1 * menuBox.pop
                        yScale: 0.9 + 0.1 * menuBox.pop
                    }
                    NumberAnimation {
                        id: popAnim
                        target: menuBox
                        property: "pop"
                        from: 0
                        to: 1
                        duration: 170
                        easing.type: Easing.OutCubic
                    }
                    // The shadow gets its own layer, so the menu text is never rendered through a texture.
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 1
                        radius: root.menuRadius
                        color: root.menuColor
                        layer.enabled: true
                        layer.smooth: true
                        layer.effect: MultiEffect {
                            shadowEnabled: true
                            shadowColor: "#000000"
                            shadowOpacity: 0.3
                            shadowBlur: 0.9
                            shadowVerticalOffset: 6
                            shadowHorizontalOffset: 0
                        }
                    }
                    Rectangle {
                        id: menuBody
                        anchors.fill: parent
                        radius: root.menuRadius
                        color: root.menuColor
                        border.width: 1
                        border.color: root.menuBorder
                        MouseArea { anchors.fill: parent }
                        Column {
                            id: menuCol
                            x: 6
                            y: 6
                            width: parent.width - 12
                            Repeater {
                                model: root.menuItems
                                delegate: Item {
                                    id: mi
                                    required property var modelData
                                    readonly property bool isSep: modelData.kind === "sep"
                                    readonly property bool isHeader: modelData.kind === "header"
                                    readonly property bool isDanger: modelData.kind === "closeall"
                                    readonly property bool isActiveWindow: modelData.kind === "window" && !!modelData.ref && modelData.ref.activated === true
                                    readonly property int gutter: root.menuGutter ? 20 : 0
                                    width: menuCol.width
                                    height: isSep ? 11 : (isHeader ? 28 : 30)
                                    Rectangle {
                                        visible: mi.isSep
                                        x: 8
                                        y: 5
                                        width: parent.width - 16
                                        height: 1
                                        color: root.menuSep
                                    }
                                    Text {
                                        visible: mi.isHeader
                                        y: Math.round((parent.height - height) / 2) + 1
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.leftMargin: 12 + mi.gutter
                                        anchors.rightMargin: 12
                                        text: mi.isHeader ? mi.modelData.label : ""
                                        elide: Text.ElideRight
                                        renderType: Text.NativeRendering
                                        font.family: Theme.font
                                        font.pixelSize: 12
                                        font.bold: true
                                        color: root.menuDim
                                    }
                                    Rectangle {
                                        visible: !mi.isSep && !mi.isHeader
                                        anchors.fill: parent
                                        radius: 9
                                        color: itemMouse.containsMouse ? root.menuHover : "transparent"
                                        Text {
                                            visible: mi.isActiveWindow
                                            x: 10
                                            y: Math.round((parent.height - height) / 2)
                                            text: "✓"
                                            renderType: Text.NativeRendering
                                            font.family: Theme.font
                                            font.pixelSize: 12
                                            font.bold: true
                                            color: root.menuAccent
                                        }
                                        Text {
                                            y: Math.round((parent.height - height) / 2)
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.leftMargin: 12 + mi.gutter
                                            anchors.rightMargin: 12
                                            text: (mi.isSep || mi.isHeader) ? "" : mi.modelData.label
                                            elide: Text.ElideRight
                                            renderType: Text.NativeRendering
                                            font.family: Theme.font
                                            font.pixelSize: 14
                                            color: mi.isDanger ? root.menuDanger : (itemMouse.containsMouse ? root.menuHoverText : root.menuText)
                                        }
                                        MouseArea {
                                            id: itemMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: root.runMenuItem(mi.modelData)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ---------- drag ghost overlay ----------
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: ghostWin
            required property var modelData
            screen: modelData
            visible: root.ghostState !== "idle" && root.dragScreen === modelData.name
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "qs-dock-drag"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            mask: Region {}

            IconImage {
                width: root.dragIconSize
                height: root.dragIconSize
                x: root.dragX + root.dragOffX - width / 2
                y: root.dragY + root.dragOffY - height / 2
                source: root.dragIconSource
                scale: root.ghostScaleTarget
                opacity: root.ghostState === "launch" ? 0 : 1

                // glides only while landing in its slot; while dragging it sticks to the cursor
                Behavior on x {
                    enabled: root.ghostState === "land"
                    NumberAnimation { duration: root.landDuration; easing.type: Easing.OutCubic }
                }
                Behavior on y {
                    enabled: root.ghostState === "land"
                    NumberAnimation { duration: root.landDuration; easing.type: Easing.OutCubic }
                }
                // springy only on pick-up; landing and launching ease out without wobble
                Behavior on scale {
                    enabled: !root.ghostSnap
                    NumberAnimation {
                        duration: root.ghostState === "land" ? root.landDuration : (root.ghostState === "launch" ? 320 : 240)
                        easing.type: root.ghostState === "drag" ? Easing.OutBack : Easing.OutCubic
                        easing.overshoot: 1.4
                    }
                }
                Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutQuad } }
            }
        }
    }

    // ---------- dock window ----------
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            anchors { bottom: true; left: true; right: true }
            margins.bottom: 0
            implicitHeight: 160
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.namespace: "dock"
            // Ask Niri to blur only the visible dock capsule, not the full-width panel.
            BackgroundEffect.blurRegion: Region {
                item: dock
                radius: root.dockRadius
            }
            readonly property real availableModelWidth: Math.max(1, width - 2 * root.dockPadX - root.spreadAmp - 16)
            readonly property real fitScale: root.modelWidth > availableModelWidth ? availableModelWidth / root.modelWidth : 1
            readonly property int targetSlotSize: fitScale < 1 ? Math.max(18, Math.floor(root.slotSize * fitScale)) : root.slotSize
            property real slotSize: targetSlotSize
            onTargetSlotSizeChanged: { fitResizing = true; fitResizeTimer.restart() }
            Behavior on slotSize { NumberAnimation { duration: root.layoutDuration; easing.type: Easing.OutCubic } }
            readonly property int targetGap: fitScale < 1 ? Math.max(1, Math.floor(root.gap * fitScale)) : root.gap
            property real gap: targetGap
            onTargetGapChanged: { fitResizing = true; fitResizeTimer.restart() }
            Behavior on gap { NumberAnimation { duration: root.layoutDuration; easing.type: Easing.OutCubic } }
            readonly property real sepW: root.sepW * (slotSize / root.slotSize)
            readonly property real modelWidth: root.model.length * slotSize + (root.model.length - 1) * gap - root.sepCount * (slotSize - sepW)
            readonly property real zoomSpread: root.zoomSpread * (slotSize / root.slotSize)
            readonly property real maxZoom: 1 + (root.maxZoom - 1) * (slotSize / root.slotSize)
            readonly property real spreadAmp: (slotSize / (slotSize + gap)) * (maxZoom - 1) * zoomSpread * 1.2533

            readonly property real step: slotSize + gap
            // Physical pixels per logical pixel on this screen (1.25 / 1.5 with fractional scaling).
            // Falls back to 1 if the property is unavailable.
            readonly property real pxRatio: win.devicePixelRatio || modelData.devicePixelRatio || 1
            // Round a window coordinate to the physical pixel grid.
            function snapPx(v) { return Math.round(v * pxRatio) / pxRatio }
            readonly property real baseRowX: (width - modelWidth) / 2
            property bool fitResizing: false
            Timer {
                id: fitResizeTimer
                interval: root.layoutDuration
                onTriggered: win.fitResizing = false
            }
            readonly property bool dragLocal: root.dragActive && root.dragScreen === modelData.name
            // while dragging: the dragged icon leaves its slot (-step), and the dock opens a gap under the pointer (+step)
            readonly property real dragDeltaTarget: dragLocal ? ((root.dragTarget >= 0 ? step : 0) - (root.dragSrc >= 0 ? step : 0)) : 0

            function insideDock(px, py) {
                const left = baseRowX - root.dockPadX - root.dropMargin
                const right = baseRowX + modelWidth + root.dockPadX + root.dropMargin
                const top = height - root.dockMargin - root.dockHeight - root.dropMargin
                return px >= left && px <= right && py >= top
            }

            function updateDragTarget(px, py) {
                if (!insideDock(px, py)) {
                    root.dragTarget = -1
                    return
                }
                const src = root.dragSrc
                const n = root.pinnedCount - ((src >= 0 && src < root.pinnedCount) ? 1 : 0)
                let t = 0
                for (let k = 0; k < n; k++) {
                    if (px > baseRowX + k * step + slotSize / 2) t = k + 1
                    else break
                }
                root.dragTarget = t
            }

            // released over the dock: the icon glides into the open gap and gets pinned / reordered
            function dropOnDock(item, tgt) {
                const landX = baseRowX + tgt * step + slotSize / 2
                const landY = row.y + row.height - slotSize / 2 + (modelData.height - height)
                pickup.stop()
                root.landingKey = item.key
                root.ghostState = "land"
                root.ghostScaleTarget = 1
                root.dragOffX = 0
                root.dragOffY = 0
                root.dragX = landX
                root.dragY = landY
                landClear.restart()
                // the slots jump straight to their final layout while the ghost glides into its place
                root.gapSnap = true
                root.dragActive = false
                root.dragTarget = -1
                root.placeApp(item.appId, tgt)
                gapRelease.restart()
            }

            // released anywhere else: open the app (zoom-and-fade)
            function dropOnDesktop(dragSlot) {
                pickup.stop()
                root.ghostState = "launch"
                root.ghostScaleTarget = 1.9
                launchEnd.restart()
                root.dragActive = false
                root.dragTarget = -1
                dragSlot.openApp()
            }

            property bool hoverShown: false
            readonly property bool workspaceEmpty: root.showOnEmptyWorkspace && root.emptyOutputs[modelData.name] === true
            readonly property bool menuHere: root.menuOpen && root.menuScreen === modelData.name
            readonly property bool dragHere: root.dragActive && root.dragScreen === modelData.name
            readonly property bool shown: workspaceEmpty || hoverShown || menuHere || dragHere
            readonly property bool anyHover: zoneArea.containsMouse || hover.hovered

            onAnyHoverChanged: {
                if (anyHover) { hideTimer.stop(); hoverShown = true }
                else hideTimer.restart()
            }
            Timer { id: hideTimer; interval: root.hideDelay; onTriggered: win.hoverShown = false }
            mask: Region { item: zone }

            Item {
                id: zone
                x: dock.x - 30
                width: dock.width + 60
                anchors.bottom: parent.bottom
                height: win.shown ? root.dockHeight + root.dockMargin + 36 : 6
                MouseArea {
                    id: zoneArea
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.NoButton
                }
            }

            Rectangle {
                id: dock
                anchors.bottom: parent.bottom
                anchors.bottomMargin: win.shown ? root.dockMargin : -(height + 16)
                Behavior on anchors.bottomMargin { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                anchors.left: parent.left
                // whole pixels only: a fractional edge makes the outline look blurry / uneven
                anchors.leftMargin: Math.round(row.x - root.dockPadX + row.shiftL)
                width: Math.round(row.x + row.width + root.dockPadX + row.shiftR) - Math.round(row.x - root.dockPadX + row.shiftL)
                height: root.dockHeight
                color: "transparent"
                // Glass body + rim are drawn by ONE Shape from the same outline, so the pane and the rim can never
                // disagree at the edges or the corners (no seams, no double edges, no jagged gradient rectangle).
                Shape {
                    id: glass
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    readonly property real w: width
                    readonly property real h: height
                    readonly property real r: Math.min(root.dockRadius, h / 2, w / 2)
                    readonly property real ri: Math.max(0, r - 1)

                    // 1) the pane: full dock outline, soft vertical sheen
                    ShapePath {
                        strokeWidth: -1
                        strokeColor: "transparent"
                        fillGradient: LinearGradient {
                            x1: 0; y1: 0
                            x2: 0; y2: glass.h
                            GradientStop { position: 0.0; color: root.dockFillTop }
                            GradientStop { position: 1.0; color: root.dockFillBottom }
                        }
                        startX: glass.r; startY: 0
                        PathLine { x: glass.w - glass.r; y: 0 }
                        PathArc { x: glass.w; y: glass.r; radiusX: glass.r; radiusY: glass.r; direction: PathArc.Clockwise }
                        PathLine { x: glass.w; y: glass.h - glass.r }
                        PathArc { x: glass.w - glass.r; y: glass.h; radiusX: glass.r; radiusY: glass.r; direction: PathArc.Clockwise }
                        PathLine { x: glass.r; y: glass.h }
                        PathArc { x: 0; y: glass.h - glass.r; radiusX: glass.r; radiusY: glass.r; direction: PathArc.Clockwise }
                        PathLine { x: 0; y: glass.r }
                        PathArc { x: glass.r; y: 0; radiusX: glass.r; radiusY: glass.r; direction: PathArc.Clockwise }
                    }

                    // 2) matte glow: same outline, so the corners clip it; strongest at the edge, gone after a few px
                    ShapePath {
                        strokeWidth: -1
                        strokeColor: "transparent"
                        fillGradient: LinearGradient {
                            x1: 0; y1: 0
                            x2: 0; y2: glass.h
                            GradientStop { position: 0.0; color: root.dockGlowTop }
                            GradientStop { position: Math.min(0.45, root.dockGlowDepth / glass.h); color: root.dockGlowFade }
                            GradientStop { position: Math.max(0.55, 1 - root.dockGlowDepth / glass.h); color: root.dockGlowFade }
                            GradientStop { position: 1.0; color: root.dockGlowBottom }
                        }
                        startX: glass.r; startY: 0
                        PathLine { x: glass.w - glass.r; y: 0 }
                        PathArc { x: glass.w; y: glass.r; radiusX: glass.r; radiusY: glass.r; direction: PathArc.Clockwise }
                        PathLine { x: glass.w; y: glass.h - glass.r }
                        PathArc { x: glass.w - glass.r; y: glass.h; radiusX: glass.r; radiusY: glass.r; direction: PathArc.Clockwise }
                        PathLine { x: glass.r; y: glass.h }
                        PathArc { x: 0; y: glass.h - glass.r; radiusX: glass.r; radiusY: glass.r; direction: PathArc.Clockwise }
                        PathLine { x: 0; y: glass.r }
                        PathArc { x: glass.r; y: 0; radiusX: glass.r; radiusY: glass.r; direction: PathArc.Clockwise }
                    }

                    // 3) the rim: a 1px ring (outer outline minus the same outline inset by 1px) with a smooth
                    //    three-stop gradient, so the line is continuous around the corners
                    ShapePath {
                        strokeWidth: -1
                        strokeColor: "transparent"
                        fillRule: ShapePath.OddEvenFill
                        fillGradient: LinearGradient {
                            x1: 0; y1: 0
                            x2: 0; y2: glass.h
                            GradientStop { position: 0.0; color: root.dockRimTop }
                            GradientStop { position: 0.30; color: root.dockRimMid }
                            GradientStop { position: 0.70; color: root.dockRimMid }
                            GradientStop { position: 1.0; color: root.dockRimBottom }
                        }
                        // outer outline
                        startX: glass.r; startY: 0
                        PathLine { x: glass.w - glass.r; y: 0 }
                        PathArc { x: glass.w; y: glass.r; radiusX: glass.r; radiusY: glass.r; direction: PathArc.Clockwise }
                        PathLine { x: glass.w; y: glass.h - glass.r }
                        PathArc { x: glass.w - glass.r; y: glass.h; radiusX: glass.r; radiusY: glass.r; direction: PathArc.Clockwise }
                        PathLine { x: glass.r; y: glass.h }
                        PathArc { x: 0; y: glass.h - glass.r; radiusX: glass.r; radiusY: glass.r; direction: PathArc.Clockwise }
                        PathLine { x: 0; y: glass.r }
                        PathArc { x: glass.r; y: 0; radiusX: glass.r; radiusY: glass.r; direction: PathArc.Clockwise }
                        // inner outline, inset by 1px
                        PathMove { x: 1 + glass.ri; y: 1 }
                        PathLine { x: glass.w - 1 - glass.ri; y: 1 }
                        PathArc { x: glass.w - 1; y: 1 + glass.ri; radiusX: glass.ri; radiusY: glass.ri; direction: PathArc.Clockwise }
                        PathLine { x: glass.w - 1; y: glass.h - 1 - glass.ri }
                        PathArc { x: glass.w - 1 - glass.ri; y: glass.h - 1; radiusX: glass.ri; radiusY: glass.ri; direction: PathArc.Clockwise }
                        PathLine { x: 1 + glass.ri; y: glass.h - 1 }
                        PathArc { x: 1; y: glass.h - 1 - glass.ri; radiusX: glass.ri; radiusY: glass.ri; direction: PathArc.Clockwise }
                        PathLine { x: 1; y: 1 + glass.ri }
                        PathArc { x: 1 + glass.ri; y: 1; radiusX: glass.ri; radiusY: glass.ri; direction: PathArc.Clockwise }
                    }
                }
            }

            Item {
                id: row
                width: layoutW + dragDelta
                height: win.slotSize + 26
                x: baseX - dragDelta / 2
                y: dock.y + root.dockHeight - root.dockPadBottom - height
                // The row width is eased ONCE here, and the dock edges, the centring and every icon slot follow it
                // with the same curve and duration. Before, the dock width jumped instantly while the centring and
                // the slots animated at different speeds, so the icons jumped when an app opened or closed.
                property real layoutW: win.modelWidth
                Behavior on layoutW {
                    enabled: !root.dragActive && !root.gapSnap && !win.fitResizing
                    NumberAnimation { duration: root.layoutDuration; easing.type: Easing.OutCubic }
                }
                readonly property real baseX: (win.width - layoutW) / 2
                // the dock grows / shrinks while an icon is being dragged
                property real dragDelta: win.dragDeltaTarget
                Behavior on dragDelta { NumberAnimation { duration: root.gapDuration; easing.type: Easing.OutCubic } }
                // ---- hover magnification driver ----
                // Everything that reacts to the pointer (icon zoom, the neighbours spreading apart, the dock
                // edges) follows the current pointer position and one smoothed magnification value. A single
                // FrameAnimation advances magnification once per frame with a critically damped spring, so
                //  - there are no per-property Behaviors that restart on every mouse event (the old cause of
                //    the jitter: each restart re-launched an OutCubic with a fresh velocity), and
                //  - the icons and the dock edges can never go out of sync with each other.
                property real pointerX: -10000      // last raw pointer x (row coordinates)
                property real cursorX: -10000       // current pointer x, with no tracking lag
                property real magnify: 0            // 0..1, fades the whole effect in and out
                property real magnifyVel: 0
                readonly property real magnifyOmega: 23
                readonly property bool magnifyWanted: hover.hovered && !root.dragActive && root.ghostState !== "land"
                onMagnifyWantedChanged: hoverDriver.running = true

                HoverHandler {
                    id: hover
                    onPointChanged: {
                        row.pointerX = point.position.x
                        row.cursorX = row.pointerX
                        hoverDriver.running = true
                    }
                }

                FrameAnimation {
                    id: hoverDriver
                    onTriggered: row.advance(hoverDriver.frameTime)
                }

                function advance(frameTime) {
                    const dt = Math.min(frameTime, 0.05)
                    if (dt <= 0) return

                    // Ease magnification only; cursor position tracks input directly to prevent a trailing dock.
                    const target = magnifyWanted ? 1 : 0
                    const w = magnifyOmega
                    const k = Math.exp(-w * dt)
                    const e = magnify - target
                    const c = magnifyVel + w * e
                    magnify = Math.max(0, Math.min(1, target + (e + c * dt) * k))
                    magnifyVel = (magnifyVel - w * c * dt) * k

                    if (Math.abs(magnify - target) < 0.002 && Math.abs(magnifyVel) < 0.01) {
                        magnify = target
                        magnifyVel = 0
                        hoverDriver.running = false
                    }
                }

                function shiftFor(c) {
                    if (magnify <= 0) return 0
                    const d = c - cursorX
                    const s = magnify * win.spreadAmp * Math.tanh(1.25 * Math.abs(d) / (win.zoomSpread * 1.4142))
                    return d < 0 ? -s : s
                }
                readonly property real shiftL: shiftFor(win.slotSize / 2)
                readonly property real shiftR: shiftFor(layoutW - win.slotSize / 2)

                Repeater {
                    model: ScriptModel { values: root.model; objectProp: "key" }
                    Item {
                        id: slot
                        required property var modelData
                        required property int index
                        readonly property bool sep: modelData.sep === true
                        readonly property bool trash: modelData.trash === true
                        readonly property bool folder: modelData.folder === true
                        readonly property bool app: !sep && !trash && !folder
                        readonly property var entry: app ? root.entryFor(modelData.appId) : null
                        readonly property var windows: app ? ToplevelManager.toplevels.values.filter(t => t.appId && root.keyOf(t.appId) === modelData.key) : []
                        readonly property bool running: windows.length > 0
                        readonly property bool focused: windows.some(t => t.activated)
                        readonly property int badgeCount: app && root.showBadges ? root.notificationCount(modelData.key, entry ? entry.name : "") : 0
                        readonly property int sepsBefore: {
                            let n = 0
                            for (let i = 0; i < index; i++)
                                if (root.model[i] && root.model[i].sep === true) n++
                            return n
                        }
                        readonly property real bx: index * (win.slotSize + win.gap) - sepsBefore * (win.slotSize - win.sepW)
                        readonly property real cx: slotX + width / 2
                        readonly property bool hovered: hover.hovered && !sep && row.pointerX >= bx && row.pointerX <= bx + width
                        property real bounceY: 0
                        property bool dragging: false
                        property bool suppressClick: false
                        property real pressX: 0
                        property real pressY: 0
                        property bool launching: false
                        property int prevBadge: 0
                        onBadgeCountChanged: {
                            if (badgeCount > prevBadge && prevBadge > 0 && badgeLoader.item) badgeLoader.item.pulse()
                            prevBadge = badgeCount
                        }
                        onRunningChanged: if (running) launching = false
                        Timer { id: launchTimeout; interval: 12000; onTriggered: slot.launching = false }
                        function startLaunch() {
                            launching = true
                            launchTimeout.restart()
                        }
                        // Focus the app if it is running, otherwise start it (used by drop-on-desktop).
                        function openApp() {
                            if (running) {
                                const w = windows.find(t => !t.activated) ?? windows[0]
                                if (w) w.activate()
                            } else {
                                startLaunch()
                                root.launchApp(modelData.appId)
                            }
                        }
                        // slots slide aside to free a place for the dragged icon, and close the place it left
                        property real gapShift: {
                            if (!win.dragLocal || slot.modelData.key === root.dragKey) return 0
                            const src = root.dragSrc
                            const after = src >= 0 && index > src
                            let s = after ? -win.step : 0
                            if (root.dragTarget >= 0 && (after ? index - 1 : index) >= root.dragTarget) s += win.step
                            return s
                        }
                        Behavior on gapShift {
                            enabled: !root.gapSnap
                            NumberAnimation { duration: root.gapDuration; easing.type: Easing.OutCubic }
                        }
                        Component.onDestruction: if (dragging) root.cancelDrag()

                        // x is the sum of three separately eased parts. The gap shift is eased only once
                        // (same curve and length as the dock body), so the slots can never lag behind the
                        // dock edges and push the Trash out of the dock while an icon is dragged.
                        property real slotX: bx
                        Behavior on slotX {
                            enabled: !root.dragActive && !root.gapSnap && !win.fitResizing
                            NumberAnimation { duration: root.layoutDuration; easing.type: Easing.OutCubic }
                        }
                        // Pointer position is direct; only magnification is smoothed once per frame by the driver.
                        readonly property real hoverShift: row.shiftFor(cx)
                        x: slotX + hoverShift + gapShift
                        y: row.height - win.slotSize
                        z: hovered ? 1 : 0
                        width: sep ? win.sepW : win.slotSize
                        height: win.slotSize
                        readonly property real dist: Math.abs(row.cursorX - cx)
                        readonly property real zoom: sep ? 1 : 1 + (win.maxZoom - 1) * row.magnify * Math.exp(-(dist * dist) / (2 * win.zoomSpread * win.zoomSpread))

                        // divider: a light line plus a fainter dark line beside it, each exactly ONE PHYSICAL pixel
                        // wide and snapped to the physical pixel grid.
                        // The slot x moves by fractions of a pixel (hover magnification, layout easing, centring),
                        // and a 1px line on a fractional position is smeared over two pixel columns that change
                        // brightness from frame to frame: that was the shimmer. So the position is worked out in
                        // WINDOW coordinates, rounded to physical pixels, and converted back to slot coordinates.
                        // (row sits at the window origin, so window x = row.x + slot.x + line x.)
                        Loader {
                            id: sepLine
                            active: slot.sep
                            readonly property real px: 1 / win.pxRatio
                            width: 2 * px
                            height: win.snapPx(root.dockHeight * root.separatorHeightFrac)
                            x: win.snapPx(row.x + slot.x + (slot.width - width) / 2) - row.x - slot.x
                            y: win.snapPx(row.y + slot.y + (slot.height - height) / 2
                                          + (root.dockPadBottom - root.dockPadTop) / 2) - row.y - slot.y
                            // fade in instead of popping in at full strength
                            NumberAnimation on opacity {
                                from: 0; to: 1
                                duration: root.separatorFadeMs
                                easing.type: Easing.OutQuad
                            }
                            sourceComponent: Item {
                                // dark companion, left of the light line
                                Rectangle {
                                    visible: root.separatorShade.a > 0
                                    antialiasing: false
                                    x: 0
                                    width: sepLine.px
                                    height: parent.height
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: root.separatorShadeFade }
                                        GradientStop { position: 0.12; color: root.separatorShade }
                                        GradientStop { position: 0.88; color: root.separatorShade }
                                        GradientStop { position: 1.0; color: root.separatorShadeFade }
                                    }
                                }
                                // light core, right of the dark line
                                Rectangle {
                                    antialiasing: false
                                    x: sepLine.px
                                    width: sepLine.px
                                    height: parent.height
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: root.separatorColorFade }
                                        GradientStop { position: 0.12; color: root.separatorColor }
                                        GradientStop { position: 0.88; color: root.separatorColor }
                                        GradientStop { position: 1.0; color: root.separatorColorFade }
                                    }
                                }
                            }
                        }
                        IconImage {
                            visible: !slot.sep
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: slot.bounceY
                            width: win.slotSize
                            height: win.slotSize
                            source: slot.trash ? root.trashIconSource() : (slot.folder ? root.folderIconSource(slot.modelData.path) : root.iconFor(slot.modelData.appId, slot.entry))
                            transformOrigin: Item.Bottom
                            scale: slot.zoom
                            opacity: ((slot.dragging || root.landingKey === slot.modelData.key) ? 0 : (area.pressed ? 0.65 : 1))
                            Behavior on opacity {
                                enabled: !root.landSnap
                                NumberAnimation { duration: 90 }
                            }
                        }
                        // Notification badge (see Badge.qml): flat red circle with a dock-coloured ring and a white number.
                        // Created only while the app has notifications, sized by the icon zoom (no layers or effects),
                        // so it costs nothing on idle icons and stays sharp while the icon magnifies.
                        Loader {
                            id: badgeLoader
                            active: slot.badgeCount > 0
                            x: win.slotSize * (0.5 + (0.5 - root.badgeInsetX) * slot.zoom) - width / 2
                            y: win.slotSize - slot.bounceY - (1 - root.badgeInsetY) * win.slotSize * slot.zoom - height / 2
                            z: 2
                            sourceComponent: Badge {
                                count: slot.badgeCount
                                style: root.badgeStyle
                                zoom: slot.zoom
                                slotSize: win.slotSize
                                sizeFraction: root.badgeSize
                                ringColor: root.badgeRingColor
                                fontFamily: Theme.font
                            }
                        }
                        Rectangle {
                            visible: slot.running && slot.app
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.bottom
                            anchors.topMargin: root.dotGap
                            width: root.dotSize
                            height: root.dotSize
                            radius: width / 2
                            color: slot.focused ? root.dotColorFocused : root.dotColorIdle
                            Behavior on color { ColorAnimation { duration: 150 } }
                        }
                        SequentialAnimation {
                            id: bounce
                            running: slot.launching
                            loops: Animation.Infinite
                            NumberAnimation { target: slot; property: "bounceY"; to: Math.round(win.slotSize * 0.55); duration: 240; easing.type: Easing.OutCubic }
                            NumberAnimation { target: slot; property: "bounceY"; to: 0; duration: 240; easing.type: Easing.InCubic }
                            PauseAnimation { duration: 90 }
                            onRunningChanged: if (!running) settle.restart()
                        }
                        NumberAnimation { id: settle; target: slot; property: "bounceY"; to: 0; duration: 140; easing.type: Easing.InQuad }
                        MouseArea {
                            id: area
                            anchors.fill: parent
                            anchors.topMargin: -(row.height - win.slotSize)
                            enabled: !slot.sep
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onPressed: mouse => {
                                slot.suppressClick = false
                                slot.pressX = mouse.x
                                slot.pressY = mouse.y
                            }
                            onPositionChanged: mouse => {
                                if (!area.pressed || slot.sep || slot.trash || slot.folder) return
                                if (!(mouse.buttons & Qt.LeftButton)) return
                                const p = area.mapToItem(win.contentItem, mouse.x, mouse.y)
                                if (!slot.dragging) {
                                    const dx = mouse.x - slot.pressX
                                    const dy = mouse.y - slot.pressY
                                    if (Math.sqrt(dx * dx + dy * dy) < root.dragThreshold) return
                                    slot.dragging = true
                                    slot.suppressClick = true
                                    const ib = slot.mapToItem(win.contentItem, slot.width / 2, slot.height)
                                    const ox = ib.x - p.x
                                    const oy = (ib.y - slot.bounceY - slot.zoom * win.slotSize / 2) - p.y
                                    root.beginDrag(slot.modelData, slot.entry, win.modelData.name, win.slotSize, slot.zoom, ox, oy)
                                }
                                root.dragX = p.x
                                root.dragY = p.y + (win.modelData.height - win.height)
                                win.updateDragTarget(p.x, p.y)
                            }
                            onReleased: mouse => {
                                if (!slot.dragging) return
                                const p = area.mapToItem(win.contentItem, mouse.x, mouse.y)
                                slot.dragging = false
                                win.updateDragTarget(p.x, p.y)
                                const tgt = root.dragTarget
                                if (tgt >= 0) win.dropOnDock(slot.modelData, tgt)
                                else win.dropOnDesktop(slot)
                            }
                            onCanceled: {
                                if (!slot.dragging) return
                                slot.dragging = false
                                root.cancelDrag()
                            }
                            onClicked: mouse => {
                                if (slot.suppressClick) {
                                    slot.suppressClick = false
                                    return
                                }
                                if (slot.trash) {
                                    if (mouse.button === Qt.RightButton)
                                        root.openTrashMenu(win.modelData.name, slot.mapToItem(win.contentItem, slot.width / 2, 0).x)
                                    else if (mouse.button === Qt.LeftButton)
                                        Quickshell.execDetached(root.trashCommand)
                                    return
                                }
                                if (slot.folder) {
                                    if (mouse.button === Qt.RightButton)
                                        root.openFolderMenu(slot.modelData.path, win.modelData.name, slot.mapToItem(win.contentItem, slot.width / 2, 0).x)
                                    else
                                        root.openFolder(slot.modelData.path)
                                    return
                                }
                                if (mouse.button === Qt.RightButton) {
                                    root.openMenu({
                                        appId: slot.modelData.appId,
                                        name: (slot.entry && slot.entry.name) ? slot.entry.name : slot.modelData.appId,
                                        entry: slot.entry,
                                        windows: slot.windows,
                                        pinned: slot.modelData.pinned === true
                                    }, win.modelData.name, slot.mapToItem(win.contentItem, slot.width / 2, 0).x)
                                    return
                                }
                                if (root.clearBadgeOnClick && slot.badgeCount > 0)
                                    root.clearBadge(slot.modelData.key, slot.entry ? slot.entry.name : "")
                                if (mouse.button === Qt.MiddleButton || !slot.running) {
                                    if (!slot.running) slot.startLaunch()
                                    root.launchApp(slot.modelData.appId)
                                    return
                                }
                                const next = slot.windows.find(t => !t.activated) ?? slot.windows[0]
                                if (next) next.activate()
                            }
                        }
                    }
                }
            }
        }
    }
}
