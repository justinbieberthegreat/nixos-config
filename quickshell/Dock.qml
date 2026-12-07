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
    // Always-visible mode: the dock stays up and reserves a strip at the bottom of the screen (like a bar).
    // Toggle with:  qs ipc call dock toggle   (bind it to a key in your compositor). Saved across restarts.
    property bool alwaysShow: false
    // gap kept between the top of the dock and the windows above it while the dock is always shown
    readonly property int reserveGap: 6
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
            root.alwaysShow = adapter.alwaysShow === true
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
            property bool alwaysShow: false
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

    // ---------- always-visible mode ----------
    function setAlwaysShow(on) {
        root.alwaysShow = on
        dockPrefs.adapter.alwaysShow = on
    }

    // Niri:  Mod+Shift+D { spawn "qs" "ipc" "call" "dock" "toggle"; }
    IpcHandler {
        target: "dock"
        function toggle(): void { root.setAlwaysShow(!root.alwaysShow) }
        function enable(): void { root.setAlwaysShow(true) }
        function disable(): void { root.setAlwaysShow(false) }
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
        onTriggered: { root.dropLookups(); root.initTrigger++ }
    }

    // ---------- dock look ----------
    // Light frosted-glass pane with a soft vertical sheen and a 1px light rim on the top and bottom edges
    // (it fades out before the straight sides). Niri blurs the capsule-shaped region behind this pane,
    // so keep the fill translucent. Retune the whole dock by editing this block only.
    // The right-click menu follows darkDock.
    readonly property bool darkDock: true

    // Glass density: lower values let more compositor blur show through.
    readonly property real glassOpacity: 0.5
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
    // divider: one flat, solid-colour line, 1 physical pixel wide. No gradient, no shade line.
    // First two hex digits = opacity (#AARRGGBB).
    readonly property color separatorColor: "#66ffffff"
    readonly property real separatorHeightFrac: 0.75

    // Running indicator: small flat white dot
    readonly property int dotSize: 5
    readonly property color dotColorIdle: "#99ffffff"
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
    readonly property int slotSize: 53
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
    // duration of the icon resize when the dock has to shrink to fit the screen
    readonly property int layoutDuration: 150
    // how long an icon takes to grow in when an app opens, or shrink away when it closes
    readonly property int resizeDuration: 170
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

    // ---------- icons growing in / shrinking away ----------
    // As on macOS: an opening app's icon grows while the dock widens around it, and a closing one does the
    // reverse. Each moving icon has ONE number (0..1) that sets both its size and the room it takes.
    property var shown: []          // the model, plus closed apps that are still shrinking
    property var progress: ({})     // key -> 0..1, only for icons in motion
    property bool warmedUp: false   // no animation while the dock first fills up
    readonly property bool instant: !warmedUp || dragActive || gapSnap
    onModelChanged: Qt.callLater(root.syncShown)
    Timer { interval: 1500; running: true; onTriggered: root.warmedUp = true }

    function presenceOf(key) {
        const t = progress[key]
        return t === undefined ? 1 : 0.5 - 0.5 * Math.cos(Math.PI * t)     // ease in and out
    }

    function settleNow() {
        shown = model.slice()
        progress = ({})
    }

    function syncShown() {
        if (instant) { settleNow(); return }
        const next = model.slice()
        const moving = Object.assign({}, progress)
        const before = {}
        for (const m of shown) before[m.key] = m
        for (const m of next) {
            const old = before[m.key]
            if (!old) moving[m.key] = 0
            else if (old.gone && moving[m.key] === undefined) moving[m.key] = 0
        }
        // keep what has just disappeared in its old place until it has shrunk
        let last = -1
        for (const m of shown) {
            let i = next.findIndex(n => n.key === m.key)
            if (i < 0) {
                i = last + 1
                next.splice(i, 0, Object.assign({}, m, { gone: true }))
                if (moving[m.key] === undefined) moving[m.key] = 1
            }
            last = i
        }
        progress = moving
        shown = next
    }

    function stepIcons(frameTime) {
        // a slow frame (the new app is busy starting) delays the motion instead of making it jump
        const dt = Math.min(frameTime, 1 / 30) * 1000 / resizeDuration
        if (dt <= 0) return
        const gone = {}
        for (const m of shown) if (m.gone) gone[m.key] = true
        const moving = {}
        const finished = {}
        for (const key in progress) {
            const t = progress[key] + (gone[key] ? -dt : dt)
            if (gone[key] && t <= 0) { finished[key] = true; moving[key] = 0 }
            else if (gone[key] || t < 1) moving[key] = t
        }
        progress = moving
        if (Object.keys(finished).length > 0) {
            shown = shown.filter(m => !finished[m.key])
            for (const key in finished) delete moving[key]
            progress = Object.assign({}, moving)
        }
    }

    FrameAnimation {
        id: iconClock
        running: Object.keys(root.progress).length > 0
        onTriggered: root.stepIcons(iconClock.frameTime)
    }

    function beginDrag(item, entry, screenName, size, startScale, offX, offY) {
        settleNow()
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

    // ---------- click feedback ----------
    // Holding the button sinks the icon in; letting go springs it back past its normal size and settles.
    // Icon size while the button is held, as a fraction of its normal size (1 = no squish)
    readonly property real pressScale: 0.82
    // how much the icon dims while held (0 = not at all; 0.35 matches the old fixed 65% opacity)
    readonly property real pressDim: 0.35
    // The press is a spring, not a timed animation: it keeps its speed when the button goes down or up in the
    // middle of a movement, so a quick tap, a long hold and a rapid double-click all move continuously
    // (no jolt when pressing, no kink when releasing).
    // press-in: stiffness in rad/s (bigger = snappier) and damping (1 = no overshoot)
    readonly property real pressInOmega: 46
    readonly property real pressInDamping: 0.9
    // release: stiffness and damping; lower damping = bigger pop past the normal size (0.44 is about +4%)
    readonly property real pressOutOmega: 18
    readonly property real pressOutDamping: 0.44
    // a very quick click still keeps the icon pressed for this long (ms), so the dip is always visible
    readonly property int pressMinHold: 70
    // set to true and a click that focuses an app that is already running makes the icon hop once (the launch
    // bounce is unchanged). Off by default. Height is a fraction of the icon size.
    readonly property bool clickHop: false
    readonly property real clickHopHeight: 0.24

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

    readonly property var iconOverrides: ({
        "chatgpt": "chatgpt",
        "com.anthropic.claude": "claude-desktop",
        "codium": "vscodium",
        "zen-beta": "zen-browser",
        "helium": "helium"
    })

    // DesktopEntries.heuristicLookup is a fuzzy search over every installed app, and every icon asked it once per
    // open window each time the window list changed (about 210 lookups when one window opened on a dock like
    // this one, right when the system is busiest starting that app). Results are now remembered. Whenever the
    // list of installed apps changes the memory is emptied on the spot (so a removed entry is never handed out),
    // and the dock is refreshed once the changes have stopped coming in, so late-loading entries still show up.
    readonly property var lookupCache: ({ entry: Object.create(null), key: Object.create(null), icon: Object.create(null) })

    function dropLookups() {
        lookupCache.entry = Object.create(null)
        lookupCache.key = Object.create(null)
        lookupCache.icon = Object.create(null)
    }

    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() {
            root.dropLookups()
            lookupSettle.restart()
        }
    }
    Timer { id: lookupSettle; interval: 200; onTriggered: root.initTrigger++ }

    function iconFor(appId, entry) {
        const cache = lookupCache.icon
        const ck = (appId || "") + "|" + (entry && entry.icon ? entry.icon : "")
        if (ck in cache) return cache[ck]
        const key = (appId || "").toLowerCase()
        const name = iconOverrides[key] || (entry && entry.icon ? entry.icon : appId)
        const path = Quickshell.iconPath(name, "application-x-executable")
        cache[ck] = path
        return path
    }

    function entryFor(id) {
        const cache = lookupCache.entry
        if (id in cache) return cache[id]
        const e = DesktopEntries.heuristicLookup(id)
        cache[id] = e
        return e
    }

    property var pendingLaunches: []
    property int launchRetryTicks: 0

    function launchApp(appId) {
        const entry = DesktopEntries.heuristicLookup(appId)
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
                const entry = DesktopEntries.heuristicLookup(appId)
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
        const cache = lookupCache.key
        if (id in cache) return cache[id]
        const e = entryFor(id)
        const k = (e ? e.id : id).toLowerCase()
        cache[id] = k
        return k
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
    Component.onCompleted: {
        syncShown()
        fetch.running = true
    }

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
                                        renderType: Text.QtRendering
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
                                            renderType: Text.QtRendering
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
                                            renderType: Text.QtRendering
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
            // Always-visible mode reserves a strip at the bottom so windows stop above the dock;
            // otherwise the dock floats over windows and only appears on hover.
            exclusionMode: root.alwaysShow ? ExclusionMode.Normal : ExclusionMode.Ignore
            exclusiveZone: root.alwaysShow ? root.dockHeight + root.dockMargin + root.reserveGap : 0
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
            Behavior on slotSize { NumberAnimation { duration: root.layoutDuration; easing.type: Easing.OutCubic } }
            readonly property int targetGap: fitScale < 1 ? Math.max(1, Math.floor(root.gap * fitScale)) : root.gap
            property real gap: targetGap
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
            readonly property bool shown: root.alwaysShow || workspaceEmpty || hoverShown || menuHere || dragHere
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
                // while always shown and not hovered, don't capture the 36px strip above the dock (it would block windows)
                height: win.shown ? root.dockHeight + root.dockMargin + ((root.alwaysShow && !win.hoverShown) ? 0 : 36) : 6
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
                // Whole pixels at rest (a fractional edge looks blurry). While icons grow or shrink the exact value
                // is used, so the edges glide with them instead of stepping a pixel at a time.
                function edge(v) { return iconClock.running ? v : Math.round(v) }
                readonly property real leftEdge: edge(row.x - root.dockPadX + row.shiftL)
                anchors.leftMargin: leftEdge
                width: edge(row.x + row.width + root.dockPadX + row.shiftR) - leftEdge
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
                // room taken by the first n slots, each counted by how far it has grown
                function spanOf(n) {
                    let x = 0
                    for (let i = 0; i < n && i < root.shown.length; i++) {
                        const m = root.shown[i]
                        x += ((m.sep ? win.sepW : win.slotSize) + win.gap) * root.presenceOf(m.key)
                    }
                    return x
                }
                readonly property real layoutW: spanOf(root.shown.length) - win.gap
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
                property real pointerX: -10000      // last raw pointer x (row coordinates), updated on every mouse event
                property real cursorX: -10000       // pointerX as of the current frame, with no tracking lag
                property real magnify: 0            // 0..1, fades the whole effect in and out
                property real magnifyVel: 0
                readonly property real magnifyOmega: 23
                readonly property bool magnifyWanted: hover.hovered && !root.dragActive && root.ghostState !== "land"
                onMagnifyWantedChanged: hoverDriver.running = true

                HoverHandler {
                    id: hover
                    onPointChanged: {
                        // Only remembered here. advance() applies it once per frame, so a fast mouse (500-1000
                        // events a second) no longer re-evaluates every icon's bindings, the dock outline and
                        // the blur region for each event. The frame still gets the newest position.
                        row.pointerX = point.position.x
                        hoverDriver.running = true
                    }
                }

                FrameAnimation {
                    id: hoverDriver
                    onTriggered: row.advance(hoverDriver.frameTime)
                }

                function advance(frameTime) {
                    cursorX = pointerX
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
                    model: ScriptModel { values: root.shown; objectProp: "key" }
                    Item {
                        id: slot
                        required property var modelData
                        required property int index
                        readonly property bool sep: modelData.sep === true
                        readonly property bool trash: modelData.trash === true
                        readonly property bool folder: modelData.folder === true
                        readonly property bool app: !sep && !trash && !folder
                        readonly property bool leaving: modelData.gone === true
                        readonly property real presence: root.presenceOf(modelData.key)
                        readonly property var entry: app ? root.entryFor(modelData.appId) : null
                        readonly property var windows: app ? ToplevelManager.toplevels.values.filter(t => t.appId && root.keyOf(t.appId) === modelData.key) : []
                        readonly property bool running: windows.length > 0
                        readonly property bool focused: windows.some(t => t.activated)
                        readonly property int badgeCount: app && root.showBadges ? root.notificationCount(modelData.key, entry ? entry.name : "") : 0
                        readonly property real bx: row.spanOf(index)
                        readonly property real cx: slotX + width / 2
                        readonly property bool hovered: hover.hovered && !sep && row.cursorX >= bx && row.cursorX <= bx + width
                        property real bounceY: 0
                        property bool dragging: false
                        // 0..1 while the button is held down; goes slightly negative during the release spring,
                        // which is what makes the icon pop a little past its normal size. Moved by stepPress().
                        property real pressDepth: 0
                        property real pressVel: 0
                        // pressHold keeps the icon down for a minimum time, so a very quick click still plays the
                        // dip instead of being cut short the moment the button comes up
                        readonly property bool pressHeld: (area.pressed || pressHold.running) && !dragging
                        Timer { id: pressHold; interval: root.pressMinHold }
                        onPressHeldChanged: pressDriver.running = true
                        FrameAnimation {
                            id: pressDriver
                            onTriggered: slot.stepPress(pressDriver.frameTime)
                        }
                        // One frame of a damped spring, from its exact solution, so it looks the same at any
                        // frame rate and a slow frame delays the motion instead of making it jump.
                        function stepPress(frameTime) {
                            const dt = Math.min(frameTime, 0.05)
                            if (dt <= 0) return
                            const target = pressHeld ? 1 : 0
                            const w = pressHeld ? root.pressInOmega : root.pressOutOmega
                            const z = Math.min(pressHeld ? root.pressInDamping : root.pressOutDamping, 0.999)
                            const wd = w * Math.sqrt(1 - z * z)
                            const e0 = pressDepth - target
                            const b = (pressVel + z * w * e0) / wd
                            const k = Math.exp(-z * w * dt)
                            const c = Math.cos(wd * dt)
                            const s = Math.sin(wd * dt)
                            pressDepth = target + k * (e0 * c + b * s)
                            pressVel = k * (pressVel * c - ((z * w * pressVel + w * w * e0) / wd) * s)
                            if (Math.abs(pressDepth - target) < 0.002 && Math.abs(pressVel) < 0.02) {
                                pressDepth = target
                                pressVel = 0
                                pressDriver.running = false
                            }
                        }
                        readonly property real pressZoom: 1 - (1 - root.pressScale) * pressDepth
                        // what the icon is actually drawn at: hover magnification times the press squish
                        readonly property real visualZoom: zoom * pressZoom
                        // 0 while the icon is dragged out / landing (the ghost stands in for it), otherwise 1
                        property real iconShown: (dragging || root.landingKey === modelData.key) ? 0 : 1
                        Behavior on iconShown {
                            enabled: !root.landSnap
                            NumberAnimation { duration: 90 }
                        }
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
                        // one quick hop to confirm the click (used when focusing / opening a window of a running app)
                        function hopOnce() {
                            if (root.clickHop && !launching) hop.restart()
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
                        opacity: sep ? 1 : Math.min(1, presence * 2.5)

                        // centred in the room it has so far, so a growing icon never touches its neighbours
                        readonly property real slotX: bx - (1 - presence) * (width + win.gap) / 2
                        // Pointer position is direct; only magnification is smoothed once per frame by the driver.
                        readonly property real hoverShift: row.shiftFor(cx)
                        x: slotX + hoverShift + gapShift
                        y: row.height - win.slotSize
                        z: hovered ? 1 : 0
                        width: sep ? win.sepW : win.slotSize
                        height: win.slotSize
                        readonly property real dist: Math.abs(row.cursorX - cx)
                        readonly property real zoom: sep ? 1 : 1 + (win.maxZoom - 1) * row.magnify * Math.exp(-(dist * dist) / (2 * win.zoomSpread * win.zoomSpread))

                        // divider: a single flat line, exactly ONE PHYSICAL pixel wide and snapped to the physical
                        // pixel grid (position worked out in window coordinates, rounded, converted back to slot
                        // coordinates) so it never shimmers when the slot moves by fractions of a pixel.
                        // (row sits at the window origin, so window x = row.x + slot.x + line x.)
                        Rectangle {
                            id: sepLine
                            visible: slot.sep
                            antialiasing: false
                            readonly property real px: 1 / win.pxRatio
                            color: root.separatorColor
                            width: px
                            height: win.snapPx(root.dockHeight * root.separatorHeightFrac)
                            x: win.snapPx(row.x + slot.x + (slot.width - width) / 2) - row.x - slot.x
                            y: win.snapPx(row.y + slot.y + (slot.height - height) / 2
                                          + (root.dockPadBottom - root.dockPadTop) / 2) - row.y - slot.y
                            opacity: slot.presence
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
                            scale: slot.visualZoom
                            // grows from its own centre as the app opens; solid for most of the way, like macOS
                            transform: Scale {
                                origin.x: win.slotSize / 2
                                origin.y: win.slotSize / 2
                                xScale: slot.presence
                                yScale: slot.presence
                            }
                            opacity: slot.iconShown * (1 - root.pressDim * Math.max(0, slot.pressDepth))
                        }
                        // Notification badge (see Badge.qml): flat red circle with a dock-coloured ring and a white number.
                        // Created only while the app has notifications, sized by the icon zoom (no layers or effects),
                        // so it costs nothing on idle icons and stays sharp while the icon magnifies.
                        Loader {
                            id: badgeLoader
                            opacity: slot.presence
                            active: slot.badgeCount > 0
                            x: win.slotSize * (0.5 + (0.5 - root.badgeInsetX) * slot.visualZoom) - width / 2
                            y: win.slotSize - slot.bounceY - (1 - root.badgeInsetY) * win.slotSize * slot.visualZoom - height / 2
                            z: 2
                            sourceComponent: Badge {
                                count: slot.badgeCount
                                style: root.badgeStyle
                                zoom: slot.visualZoom
                                slotSize: win.slotSize
                                sizeFraction: root.badgeSize
                                ringColor: root.badgeRingColor
                                fontFamily: Theme.font
                            }
                        }
                        Rectangle {
                            visible: slot.running && slot.app
                            opacity: slot.presence
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.bottom
                            anchors.topMargin: root.dotGap
                            width: root.dotSize
                            height: root.dotSize
                            radius: width / 2
                            color: slot.focused ? root.dotColorFocused : root.dotColorIdle
                            Behavior on color { ColorAnimation { duration: 200; easing.type: Easing.OutCubic } }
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
                        SequentialAnimation {
                            id: hop
                            NumberAnimation { target: slot; property: "bounceY"; to: Math.round(win.slotSize * root.clickHopHeight); duration: 160; easing.type: Easing.OutCubic }
                            NumberAnimation { target: slot; property: "bounceY"; to: 0; duration: 300; easing.type: Easing.OutBounce }
                        }
                        MouseArea {
                            id: area
                            anchors.fill: parent
                            anchors.topMargin: -(row.height - win.slotSize)
                            enabled: !slot.sep && !slot.leaving
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onPressed: mouse => {
                                pressHold.restart()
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
                                    else slot.hopOnce()
                                    root.launchApp(slot.modelData.appId)
                                    return
                                }
                                slot.hopOnce()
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
