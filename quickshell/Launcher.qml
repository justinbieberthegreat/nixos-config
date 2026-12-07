//@ pragma IconTheme MacOS-Like-Dark
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets

// App launcher in the style of macOS Spotlight (Ventura / Sequoia), dark by default.
// Same glass tokens, radii and icon treatment as Dock.qml.
//
//   Toggle it with:   qs ipc call launcher toggle      (also: open / close)
//
// Opens on the focused niri output. Type to search, arrows / Tab to move, Enter to launch, Esc to close.
// Frequently launched apps come first; launch counts live in ~/.cache/qs-launcher/usage.json.
//
// Layout like Spotlight: one wide search field; once you type, a list ("Top Hit", then "Applications")
// on the left and a preview of the selected app on the right.
Scope {
    id: root

    // ---------- size ----------
    // One knob for the whole launcher: 1.0 = compact, 1.2 = current, 1.4 = large.
    readonly property real uiScale: 1.05
    function px(v) { return Math.round(v * uiScale) }

    // ---------- fonts ----------
    // Check what is installed with:  fc-list | grep -i "sf pro"
    readonly property string fontFamily: "SF Pro Display"      // search field
    readonly property string fontFamilyText: "SF Pro Text"     // everything else

    // ---------- layout ----------
    readonly property int columns: 1                 // one result per row (arrow keys move by this)
    readonly property int visibleRows: 6             // PageUp / PageDown step
    readonly property int panelWidth: px(600)
    readonly property int listW: px(262)             // width of the list column (the preview gets the rest)
    readonly property int cellH: px(38)              // one result row
    readonly property int hdrFirst: px(28)           // room above the first row for "Top Hit"
    readonly property int hdrNext: px(34)            // room above the second row for "Applications"
    readonly property int iconSize: px(26)
    readonly property int searchH: px(46)
    readonly property int bodyH: px(356)             // list + preview area
    readonly property int emptyBodyH: px(120)        // "No apps found"
    readonly property int panelRadius: px(16)
    readonly property int fsSearch: px(19)
    readonly property int fsName: px(14)
    readonly property int fsSmall: px(14)
    readonly property int fsInfo: px(14)
    readonly property int fsHeader: px(12)
    readonly property int fsTitle: px(24)
    readonly property int fsKey: px(12)

    // ---------- scrolling ----------
    // Rows moved by one mouse-wheel notch.
    readonly property real wheelRows: 3
    // How fast the glide settles, in ms: every this-many ms the list covers ~63% of the distance still to go.
    // Lower = snappier, higher = floatier. A scroll is visually at rest after roughly 4x this.
    readonly property int scrollGlideMs: 60

    // false = like Spotlight: just the search bar until you type. true = list your frequent apps right away.
    readonly property bool showWhenEmpty: false
    readonly property bool expanded: showWhenEmpty || query !== ""
    // 1px hairline under the search field is part of the body
    readonly property int panelHeight: searchH + (expanded ? (results.length === 0 ? emptyBodyH : bodyH) : 0)

    // Top of a result row inside the list (rows 0 and 1 carry a section title above them).
    function rowTop(i) { return i <= 0 ? 0 : hdrFirst + i * cellH + (i >= 2 ? hdrNext : 0) }
    function rowBottom(i) { return rowTop(i) + (i === 0 ? hdrFirst : (i === 1 ? hdrNext : 0)) + cellH }

    // ---------- theme ----------
    // false = Spotlight in dark mode (default). true = Spotlight in light mode.
    // There is no real backdrop blur here, so the panel is kept opaque. To let the wallpaper shine through,
    // lower the "ff" alpha in panelTop / panelBottom (e.g. "#d6262629"); without blur it gets busy fast.
    readonly property bool light: false

    readonly property color glassBorder:    light ? "#38000000" : "#24ffffff"   // hairline edge
    readonly property color glassHighlight: light ? "#b3ffffff" : "#14ffffff"   // faint top edge
    readonly property color rimInner:       light ? "#99ffffff" : "#06ffffff"

    readonly property color panelTop:       light ? "#fff2f2f4" : "#ff262629"
    readonly property color panelBottom:    light ? "#ffeaeaed" : "#ff212124"

    // Drop shadow: two truly blurred layers (needs Qt 6.7+ for RectangularShadow). A wide, faint ambient
    // shadow plus a tight contact shadow right under the edge. Smooth on white, invisible on dark wallpapers.
    readonly property color shadowAmbient:  light ? "#2e000000" : "#3d000000"
    readonly property color shadowContact:  light ? "#1f000000" : "#33000000"

    readonly property color sheenTop:       light ? "#16ffffff" : "#09ffffff"
    readonly property color sheenMid:       light ? "#06ffffff" : "#03ffffff"

    readonly property color textColor:      light ? "#ff1d1d1f" : "#fff5f5f7"   // label
    readonly property color dimColor:       light ? "#ff56565b" : "#ffa9a9ae"   // secondary label, section titles
    readonly property color searchHintColor:light ? "#ff56565b" : "#ffa9a9ae"   // magnifier
    readonly property color placeholderColor: light ? "#ff6b6b70" : "#ff9d9da3" // "Search"

    // Selected row: the system accent, like Spotlight. Change it to taste (graphite "#ff6b6b70", purple "#ff8e4ec6",
    // pink "#ffd93f7a", orange "#ffe0701a").
    readonly property color accent:         "#ff0a62e8"
    readonly property color accentPressed:  "#ff0953c4"
    readonly property color accentText:       "#ffffffff"
    readonly property color accentClear:    Qt.alpha(accent, 0)   // fully clear, same hue: fades in/out without a dark halo

    readonly property color divider:        light ? "#1f000000" : "#1affffff"
    readonly property color selectionHi:    light ? "#4d0a84ff" : "#40ffffff"
    readonly property color keycapColor:    light ? "#b3ffffff" : "#1fffffff"
    readonly property color keycapBorder:   light ? "#40000000" : "#33ffffff"

    readonly property color thumbIdle:      light ? "#4d3c3c43" : "#40ffffff"
    readonly property color thumbHover:     light ? "#803c3c43" : "#66ffffff"
    readonly property color thumbDrag:      light ? "#b33c3c43" : "#8cffffff"

    // Same overrides the dock uses (lower-cased desktop entry id -> icon name).
    readonly property var iconOverrides: ({
        "chatgpt": "chatgpt",
        "com.anthropic.claude": "claude-desktop",
        "codium": "vscodium",
        "zen-beta": "zen-browser",
        "helium": "helium"
    })

    // Terminal for apps that ask for one (Terminal=true in their .desktop file, e.g. btop, nvim).
    // The app's command is appended, so the last item must be the "run this" flag of your terminal:
    //   ["alacritty", "-e"]   ["foot"]   ["kitty"]   ["ghostty", "-e"]   ["wezterm", "start", "--"]
    // Set it to [] to launch such apps the plain way.
    readonly property var terminal: ["alacritty", "-e"]

    // Entries that never show up in the launcher (lower-cased app NAMES). Add more here.
    readonly property var hiddenNames: ["gnome-gtk-theme-setting"]

    // ---------- state ----------
    property bool open: false
    property string screenName: ""
    property string query: ""
    property int selected: 0
    property bool mouseSel: false      // selection changed by hovering: don't scroll under the cursor
    property var usage: ({})
    // What you actually launched for each typed prefix: { "tel": { "org.telegram.desktop": 3 } }
    property var picks: ({})

    readonly property var apps: DesktopEntries.applications.values.filter(
        e => !e.noDisplay && hiddenNames.indexOf((e.name || "").toLowerCase()) < 0)
    // Lower-cased search keys, built once per app list instead of on every keystroke.
    readonly property var index: apps.map(makeKey)
    readonly property var results: rank(index, query, usage, picks)
    readonly property var selectedEntry: results.length > 0 ? results[Math.min(selected, results.length - 1)] : null

    // What the preview pane lists for the selected app.
    function infoFor(e, use) {
        if (!e) return []
        const out = [{ k: "Kind", v: "Application" }]
        if (e.genericName) out.push({ k: "Category", v: e.genericName })
        const n = use[e.id] || 0
        out.push({ k: "Launched", v: n === 0 ? "Never" : (n === 1 ? "Once" : n + " times") })
        const cmd = (e.execString || "").replace(/\s*%[a-zA-Z%]/g, "")
        if (cmd) out.push({ k: "Command", v: cmd })
        return out
    }
    readonly property var infoRows: infoFor(selectedEntry, usage)

    onQueryChanged: selected = 0
    onResultsChanged: if (selected >= results.length) selected = Math.max(0, results.length - 1)

    // ---------- open / close ----------
    function toggle() { open ? hide() : show() }
    function show() {
        // One screen: no need to ask niri which output is focused, so it opens instantly.
        if (Quickshell.screens.length === 1) {
            screenName = Quickshell.screens[0].name
            reveal()
            return
        }
        if (!focusedOut.running) focusedOut.running = true
    }
    function hide() { open = false }
    function reveal() {
        query = ""
        selected = 0
        open = true
    }

    function move(d) {
        const n = results.length
        if (n === 0) return
        selected = Math.max(0, Math.min(n - 1, selected + d))
    }

    function launch(e) {
        if (!e) return
        const u = Object.assign({}, usage)
        u[e.id] = (u[e.id] || 0) + 1
        usage = u
        usageFile.setText(JSON.stringify(u))
        learn(e)
        hide()
        // Quickshell's execute() ignores Terminal=true, so btop, nvim and friends would do nothing.
        if (e.runInTerminal && terminal.length > 0)
            Quickshell.execDetached({ command: terminal.concat(Array.from(e.command)), workingDirectory: e.workingDirectory })
        else
            e.execute()
    }

    // Remember "typed X, launched Y" for every prefix of what was typed, so "t" already
    // suggests the app you usually reach with t, te, tel...
    function learn(e) {
        const q = normQuery(query)
        if (q === "") return
        const p = Object.assign({}, picks)
        const n = Math.min(q.length, 24)
        for (let i = 1; i <= n; i++) {
            const key = q.substring(0, i)
            if (key.endsWith(" ")) continue
            const m = Object.assign({}, p[key] || {})
            m[e.id] = (m[e.id] || 0) + 1
            p[key] = m
        }
        picks = p
        picksFile.setText(JSON.stringify(p))
    }

    function iconFor(e) {
        const key = (e.id || "").toLowerCase()
        const name = iconOverrides[key] || e.icon || e.id
        if (name && name.startsWith("/")) return "file://" + name
        return Quickshell.iconPath(name, "application-x-executable")
    }

    // "Android Studio (stable)" -> "Android Studio"
    function label(e) {
        const n = (e && e.name) ? e.name : ""
        const short = n.replace(/\s*[\(\[].*?[\)\]]\s*$/, "")
        return short.length > 0 ? short : n
    }

    // ---------- search ----------
    function words(s) {
        return s.split(/[\s\-_.,:;\/()\[\]]+/).filter(w => w.length > 0)
    }

    function normQuery(q) {
        return (q || "").trim().toLowerCase().replace(/\s+/g, " ")
    }

    function makeKey(e) {
        const name = (e.name || "").toLowerCase()
        const nameWords = words(name)
        let kws = []
        const src = e.keywords || []
        for (let i = 0; i < src.length; i++) kws = kws.concat(words(String(src[i]).toLowerCase()))
        const noise = ["org", "com", "io", "net", "dev", "app", "desktop"]
        return {
            e: e,
            name: name,
            nameWords: nameWords,
            initials: nameWords.map(w => w[0]).join(""),
            generic: words((e.genericName || "").toLowerCase()),
            kws: kws,
            idWords: words((e.id || "").toLowerCase()).filter(w => noise.indexOf(w) < 0),
            comment: words((e.comment || "").toLowerCase())
        }
    }

    function hasPrefix(list, t) {
        for (let i = 0; i < list.length; i++) if (list[i].startsWith(t)) return true
        return false
    }

    // True if a and b differ by at most one edit (insert, delete, substitute, or swap of neighbours).
    function near(a, b) {
        if (Math.abs(a.length - b.length) > 1) return false
        let i = 0
        while (i < a.length && i < b.length && a[i] === b[i]) i++
        if (i === a.length && i === b.length) return true
        if (a.length === b.length) {
            if (a.substr(i + 1) === b.substr(i + 1)) return true
            return a[i] === b[i + 1] && a[i + 1] === b[i] && a.substr(i + 2) === b.substr(i + 2)
        }
        const s = a.length < b.length ? a : b
        const l = a.length < b.length ? b : a
        return s.substr(i) === l.substr(i + 1)
    }

    // Typos: "telgram" -> telegram, "firefx" -> firefox. The first letter must be right.
    function typo(list, t) {
        const n = t.length
        for (let i = 0; i < list.length; i++) {
            const w = list[i]
            if (w[0] !== t[0]) continue
            if (near(t, w.substr(0, n)) || near(t, w.substr(0, n + 1)) || near(t, w.substr(0, n - 1))) return true
        }
        return false
    }

    // Abbreviations: "chrm" -> chromium. Letters in order, starting at a word, and close together.
    function tight(text, q) {
        for (let st = 0; st < text.length; st++) {
            if (text[st] !== q[0] || (st > 0 && " -_.".indexOf(text[st - 1]) < 0)) continue
            let ti = st + 1, ok = true
            for (let qi = 1; qi < q.length; qi++) {
                const f = text.indexOf(q[qi], ti)
                if (f < 0) { ok = false; break }
                ti = f + 1
            }
            if (ok && ti - st <= q.length * 2) return true
        }
        return false
    }

    // Best score of one query word against one app. 0 = no match.
    function scoreToken(k, t) {
        const name = k.name
        if (name === t) return 1000
        if (name.startsWith(t)) return 900
        for (let i = 0; i < k.nameWords.length; i++)
            if (k.nameWords[i].startsWith(t)) return 800 - i * 20     // a later word counts a little less
        if (t.length >= 2 && k.initials.startsWith(t)) return 700     // "vsc" -> Visual Studio Code
        let s = 0
        if (t.length >= 3 && name.indexOf(t) >= 0) s = 550            // "gram" -> Telegram
        if (s < 450) {
            if (hasPrefix(k.generic, t)) s = 450
            else if (hasPrefix(k.kws, t)) s = 420
        }
        if (s < 380 && hasPrefix(k.idWords, t)) s = 380
        if (s < 300 && t.length >= 3 && tight(name, t)) s = 300
        if (s < 250 && t.length >= 5 && typo(k.nameWords, t)) s = 250
        if (s < 120 && t.length >= 4 && k.comment.indexOf(t) >= 0) s = 120   // whole word only, last resort
        return s
    }

    function byScore(a, b) {
        return (b.s - a.s) || (a.n < b.n ? -1 : (a.n > b.n ? 1 : 0))
    }

    // Same, but shorter names win ties ("Files" before "Files Manager Pro").
    function byMatch(a, b) {
        return (b.s - a.s) || (a.n.length - b.n.length) || (a.n < b.n ? -1 : (a.n > b.n ? 1 : 0))
    }

    function rank(idx, q, use, picks) {
        const tokens = words((q || "").toLowerCase())
        const learned = (picks || {})[normQuery(q)] || {}
        const out = []

        if (tokens.length === 0) {
            for (const k of idx) out.push({ e: k.e, n: k.name, s: use[k.e.id] || 0 })
            out.sort(byScore)
            return out.map(o => o.e)
        }

        const whole = tokens.join(" ")
        let top = 0
        for (const k of idx) {
            let total = 0, ok = true
            for (const t of tokens) {
                const s = scoreToken(k, t)
                if (s === 0) { ok = false; break }
                total += s
            }
            if (!ok) continue
            let s = total / tokens.length
            if (tokens.length > 1 && k.name.startsWith(whole)) s += 100
            s += Math.min(Math.log(1 + (use[k.e.id] || 0)) * 25, 60)   // favourites win ties, never beat a better match
            // What you launched for this exact text before: one pick is a nudge, a few picks beat a tier.
            // Only apps that already match the query get this, so nothing unrelated appears.
            const lp = learned[k.e.id] || 0
            if (lp > 0) s += Math.min(60 * Math.log(1 + lp) / Math.LN2, 150)
            out.push({ e: k.e, n: k.name, s: s })
            if (s > top) top = s
        }

        // With a strong name match, hide the weak ones entirely.
        const cut = top >= 800 ? 500 : 0
        const kept = out.filter(o => o.s >= cut)
        kept.sort(byMatch)
        return kept.map(o => o.e)
    }

    // ---------- usage persistence ----------
    readonly property string usageDir: (Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache")) + "/qs-launcher"

    Process { command: ["mkdir", "-p", root.usageDir]; running: true }
    FileView {
        id: usageFile
        path: root.usageDir + "/usage.json"
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text())
                if (d && typeof d === "object") root.usage = d
            } catch (e) {}
        }
    }

    FileView {
        id: picksFile
        path: root.usageDir + "/picks.json"
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text())
                if (d && typeof d === "object") root.picks = d
            } catch (e) {}
        }
    }

    // ---------- which screen? the focused niri output (only asked when there are several screens) ----------
    function fallbackReveal() {
        if (!root.screenName && Quickshell.screens.length > 0)
            root.screenName = Quickshell.screens[0].name
        root.reveal()
    }

    Process {
        id: focusedOut
        command: ["niri", "msg", "--json", "focused-output"]
        stdout: StdioCollector {
            onStreamFinished: {
                let name = ""
                try { name = JSON.parse(text).name || "" } catch (e) {}
                if (name) root.screenName = name
                root.fallbackReveal()
            }
        }
        onExited: code => { if (code !== 0) root.fallbackReveal() }
    }

    IpcHandler {
        target: "launcher"
        function toggle(): void { root.toggle() }
        function open(): void { root.show() }
        function close(): void { root.hide() }
    }

    // ---------- launcher window: one per screen, only the focused one is shown ----------
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            readonly property bool here: root.screenName === modelData.name
            // Closing is instant: the window is unmapped the moment the launcher closes.
            visible: here && root.open
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "qs-launcher"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: (here && root.open) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            // Hover only selects after the mouse has had a moment to settle, and only when the pointer
            // has really moved. A cursor resting while the tiles re-layout must not steal the selection.
            property bool hoverOk: false
            property point lastMouse: Qt.point(-1, -1)
            Timer { id: hoverGate; interval: 140; onTriggered: win.hoverOk = true }

            onVisibleChanged: {
                if (visible) {
                    win.hoverOk = false
                    win.lastMouse = Qt.point(-1, -1)
                    hoverGate.restart()
                    card.ready = false
                    card.opacity = 0
                    card.scale = 0.965
                    openAnim.restart()
                    input.forceActiveFocus()
                } else {
                    openAnim.stop()
                    hoverGate.stop()
                    glide.running = false
                    card.ready = false
                }
            }

            // ---------- smooth scrolling ----------
            // Wheel, keyboard and scrollbar clicks only move scrollTarget (where the list is heading).
            // Every frame the list then covers a fixed fraction of the distance that is left (exponential
            // ease-out, independent of the frame rate): it reacts on the very next frame, and quick wheel
            // spins pile up into one long, continuous glide.
            property real scrollTarget: 0

            function clampY(y) {
                const maxY = resultList.originY + Math.max(0, resultList.contentHeight - resultList.height)
                return Math.max(resultList.originY, Math.min(maxY, y))
            }
            // Where the list is heading, or where it is when it is standing still.
            function destination() { return glide.running ? scrollTarget : resultList.contentY }
            function scrollTo(y) {
                scrollTarget = Math.round(clampY(y))
                if (Math.abs(scrollTarget - resultList.contentY) > 0.5) glide.running = true
            }
            function scrollBy(dy) { scrollTo(destination() + dy) }
            // No glide: touchpad fingers and the scrollbar thumb follow the pointer 1:1.
            function setScrollImmediately(y) {
                glide.running = false
                resultList.contentY = clampY(y)
                scrollTarget = resultList.contentY
            }

            FrameAnimation {
                id: glide
                onTriggered: {
                    // grabbing the list with touch hands control back to the Flickable
                    if (resultList.dragging || resultList.flicking) { glide.running = false; return }
                    const target = win.clampY(win.scrollTarget)
                    const dist = target - resultList.contentY
                    if (Math.abs(dist) < 1) {
                        resultList.contentY = target
                        glide.running = false
                        return
                    }
                    const dtMs = Math.min(frameTime, 0.05) * 1000
                    resultList.contentY += dist * (1 - Math.exp(-dtMs / root.scrollGlideMs))
                }
            }

            // Keeps the selected tile in view (glides there, measured from where the list is heading).
            function ensureVisible() {
                if (root.mouseSel) return
                const top = resultList.originY + root.rowTop(root.selected)
                const bottom = resultList.originY + root.rowBottom(root.selected)
                const cur = destination()
                let y = cur
                if (top < y) y = top
                else if (bottom > y + resultList.height) y = bottom - resultList.height
                if (Math.abs(y - cur) > 0.5) scrollTo(y)
            }
            function resetScroll() {
                glide.running = false
                resultList.positionViewAtBeginning()
                scrollTarget = resultList.contentY
            }

            Connections {
                target: root
                function onSelectedChanged() { win.ensureVisible() }
                function onQueryChanged() { win.resetScroll() }
                function onOpenChanged() {
                    if (root.open && win.here) {
                        win.resetScroll()
                        input.forceActiveFocus()
                    }
                }
            }

            // Open: a quick fade and a slight grow from the top edge.
            ParallelAnimation {
                id: openAnim

                NumberAnimation {
                    target: card
                    property: "opacity"
                    from: 0
                    to: 1
                    duration: 110
                    easing.type: Easing.OutCubic
                }

                NumberAnimation {
                    target: card
                    property: "scale"
                    from: 0.965
                    to: 1
                    duration: 190
                    easing.type: Easing.OutCubic
                }

                onFinished: card.ready = true
            }

            Item {
                id: stage
                anchors.fill: parent

                // no dimming (like macOS); this only catches clicks outside the card
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                    onClicked: root.hide()
                }

                Rectangle {
                    id: card
                    // True once the open animation is done; the card only animates its height after that.
                    property bool ready: false
                    // Sized from the screen, not from the window, so it is right on the very first frame.
                    width: root.panelWidth
                    height: Math.min(root.panelHeight, win.modelData.height - 60)
                    x: Math.round((win.modelData.width - width) / 2)
                    y: Math.round(win.modelData.height * 0.2)
                    radius: root.panelRadius
                    antialiasing: true
                    opacity: 0
                    scale: 0.965
                    transformOrigin: Item.Top
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: root.panelTop }
                        GradientStop { position: 1.0; color: root.panelBottom }
                    }
                    border.width: 1
                    border.color: root.glassBorder

                    Behavior on height {
                        enabled: card.ready
                        NumberAnimation { duration: 110; easing.type: Easing.OutCubic }
                    }

                    MouseArea { anchors.fill: parent }

                    // Soft shadow, drawn analytically by one shader per layer (no texture, no per-icon cost).
                    // Wide ambient layer: large blur, pulled in a little and dropped down.
                    RectangularShadow {
                        z: -2
                        anchors.fill: parent
                        radius: card.radius
                        blur: root.px(46)
                        spread: -root.px(8)
                        offset: Qt.vector2d(0, root.px(16))
                        color: root.shadowAmbient
                    }
                    // Tight contact layer: a hairline of depth right under the edge.
                    RectangularShadow {
                        z: -1
                        anchors.fill: parent
                        radius: card.radius
                        blur: root.px(10)
                        spread: -root.px(1)
                        offset: Qt.vector2d(0, root.px(3))
                        color: root.shadowContact
                    }

                    // inner rim + sheen + top highlight
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 1
                        radius: card.radius - 1
                        color: "transparent"
                        border.width: 1
                        border.color: root.rimInner
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 1
                        radius: card.radius - 1
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: root.sheenTop }
                            GradientStop { position: 0.3; color: root.sheenMid }
                            GradientStop { position: 1.0; color: "#00ffffff" }
                        }
                    }
                    Rectangle {
                        anchors.top: parent.top
                        anchors.topMargin: 1
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width - root.panelRadius
                        height: 1
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: "#00ffffff" }
                            GradientStop { position: 0.5; color: root.glassHighlight }
                            GradientStop { position: 1.0; color: "#00ffffff" }
                        }
                    }

                    Item {
                        id: content
                        anchors.fill: parent
                        clip: true

                        // ---------- search field ----------
                        Item {
                            id: searchBox
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            height: root.searchH

                            // magnifier, drawn so it doesn't depend on the icon theme
                            Item {
                                id: glass
                                anchors.left: parent.left
                                anchors.leftMargin: root.px(16)
                                anchors.verticalCenter: parent.verticalCenter
                                width: root.px(16)
                                height: root.px(16)
                                Rectangle {
                                    x: root.px(1); y: root.px(1)
                                    width: root.px(11); height: root.px(11)
                                    radius: width / 2
                                    color: "transparent"
                                    border.width: 2
                                    border.color: root.searchHintColor
                                }
                                Rectangle {
                                    x: root.px(9); y: root.px(10)
                                    width: root.px(2.2); height: root.px(5.5)
                                    radius: width / 2
                                    color: root.searchHintColor
                                    rotation: -45
                                    transformOrigin: Item.Top
                                }
                            }

                            TextInput {
                                id: input
                                anchors.left: glass.right
                                anchors.leftMargin: root.px(12)
                                anchors.right: parent.right
                                anchors.rightMargin: root.px(16)
                                anchors.verticalCenter: parent.verticalCenter
                                clip: true
                                focus: true
                                text: root.query
                                font.family: root.fontFamily
                                font.pixelSize: root.fsSearch
                                font.weight: Font.Light
                                color: root.textColor
                                selectionColor: root.selectionHi
                                selectedTextColor: root.textColor
                                onTextEdited: root.query = text

                                Text {
                                    visible: input.text.length === 0
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Search"
                                    font.family: root.fontFamily
                                    font.pixelSize: root.fsSearch
                                    font.weight: Font.Light
                                    color: root.placeholderColor
                                }

                                Keys.onPressed: event => {
                                    const ctrl = (event.modifiers & Qt.ControlModifier) !== 0
                                    const alt = (event.modifiers & Qt.AltModifier) !== 0
                                    switch (event.key) {
                                    case Qt.Key_Escape: root.hide(); break
                                    case Qt.Key_Return:
                                    case Qt.Key_Enter: root.launch(root.selectedEntry); break
                                    case Qt.Key_Tab: root.move(1); break
                                    case Qt.Key_Backtab: root.move(-1); break
                                    case Qt.Key_Down: root.move(root.columns); break
                                    case Qt.Key_Up: root.move(-root.columns); break
                                    case Qt.Key_PageDown: root.move(root.columns * root.visibleRows); break
                                    case Qt.Key_PageUp: root.move(-root.columns * root.visibleRows); break
                                    default:
                                        // Alt+1 ... Alt+5 launches the 1st ... 5th result.
                                        if (alt && event.key >= Qt.Key_1 && event.key <= Qt.Key_5) {
                                            const r = root.results[event.key - Qt.Key_1]
                                            if (r) root.launch(r)
                                        }
                                        else if (ctrl && (event.key === Qt.Key_N || event.key === Qt.Key_J)) root.move(root.columns)
                                        else if (ctrl && (event.key === Qt.Key_P || event.key === Qt.Key_K)) root.move(-root.columns)
                                        else return
                                    }
                                    event.accepted = true
                                }
                            }
                        }

                        // ---------- body: list on the left, preview on the right ----------
                        Item {
                            id: body
                            visible: root.expanded
                            anchors.top: searchBox.bottom
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom

                            // hairline between the search bar and the body (edge to edge)
                            Rectangle {
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.right: parent.right
                                height: 1
                                color: root.divider
                            }

                            // ---------- result list: "Top Hit", then "Applications" ----------
                            Item {
                                id: listWrap
                                visible: root.results.length > 0
                                anchors.top: parent.top
                                anchors.topMargin: 1 + root.px(6)
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: root.px(8)
                                anchors.left: parent.left
                                anchors.leftMargin: root.px(8)
                                width: root.listW - root.px(16)

                                ListView {
                                    id: resultList
                                    anchors.fill: parent
                                    anchors.rightMargin: bar.visible ? root.px(14) : 0
                                    clip: true
                                    keyNavigationEnabled: false
                                    interactive: contentHeight > height
                                    boundsBehavior: Flickable.StopAtBounds
                                    // No row recycling, no move animations and a plain array model: the list is rebuilt
                                    // on every change, so a stale "ghost" row from the previous query can't survive.
                                    reuseItems: false
                                    // build rows ahead of the view so scrolling never waits on creating them
                                    cacheBuffer: root.cellH * 12
                                    model: root.results

                                    // Zen / Firefox style smooth wheel scrolling.
                                    WheelHandler {
                                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                        onWheel: event => {
                                            if (event.pixelDelta.y !== 0) {
                                                // precision touchpad: the list follows the fingers 1:1
                                                win.setScrollImmediately(resultList.contentY - event.pixelDelta.y)
                                            } else {
                                                // mouse wheel: every notch moves the destination, the glide does the rest
                                                win.scrollBy(-event.angleDelta.y / 120 * root.cellH * root.wheelRows)
                                            }
                                            event.accepted = true
                                        }
                                    }

                                    delegate: Item {
                                        id: cell
                                        required property var modelData
                                        required property int index
                                        readonly property bool sel: index === root.selected
                                        // The first row carries the "Top Hit" title, the second one the "Applications" title.
                                        readonly property int hdrH: index === 0 ? root.hdrFirst : (index === 1 ? root.hdrNext : 0)
                                        width: resultList.width
                                        height: hdrH + root.cellH

                                        Text {
                                            visible: cell.hdrH > 0
                                            anchors.left: parent.left
                                            anchors.leftMargin: root.px(10)
                                            anchors.bottom: tile.top
                                            anchors.bottomMargin: root.px(5)
                                            text: cell.index === 0 ? "Top Hit" : "Applications"
                                            font.family: root.fontFamilyText
                                            font.pixelSize: root.fsHeader
                                            font.weight: Font.DemiBold
                                            color: root.dimColor
                                        }

                                        Rectangle {
                                            id: tile
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            height: root.cellH
                                            radius: root.px(8)
                                            color: area.pressed ? root.accentPressed : (cell.sel ? root.accent : root.accentClear)
                                            Behavior on color { ColorAnimation { duration: 80; easing.type: Easing.OutQuad } }
                                        }

                                        // No per-icon shadow layer: a shader pass per icon was the main cost of the old grid.
                                        IconImage {
                                            id: ico
                                            x: root.px(10)
                                            anchors.verticalCenter: tile.verticalCenter
                                            width: root.iconSize
                                            height: root.iconSize
                                            source: root.iconFor(cell.modelData)
                                            asynchronous: true
                                            mipmap: true
                                        }

                                        // Name: Normal and Medium weight stacked and cross-faded, so the text
                                        // gets its "bolder when selected" emphasis without a hard weight swap.
                                        Item {
                                            id: nameBox
                                            x: ico.x + root.iconSize + root.px(10)
                                            anchors.verticalCenter: tile.verticalCenter
                                            width: parent.width - x - root.px(10)
                                            height: nameNormal.implicitHeight
                                            property real mix: cell.sel ? 1 : 0
                                            Behavior on mix { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                                            Text {
                                                id: nameNormal
                                                width: parent.width
                                                opacity: 1 - nameBox.mix
                                                text: root.label(cell.modelData)
                                                elide: Text.ElideRight
                                                font.family: root.fontFamilyText
                                                font.pixelSize: root.fsName
                                                font.weight: Font.Normal
                                                color: cell.sel ? root.accentText : root.textColor
                                                Behavior on color { ColorAnimation { duration: 110; easing.type: Easing.OutCubic } }
                                            }
                                            Text {
                                                width: parent.width
                                                opacity: nameBox.mix
                                                visible: opacity > 0
                                                text: root.label(cell.modelData)
                                                elide: Text.ElideRight
                                                font.family: root.fontFamilyText
                                                font.pixelSize: root.fsName
                                                font.weight: Font.Medium
                                                color: root.accentText
                                            }
                                        }

                                        MouseArea {
                                            id: area
                                            anchors.fill: tile
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onPositionChanged: m => {
                                                // Ignore events that are not real pointer movement (rows re-laying out under a still cursor).
                                                // lastMouse is an anchor: it only moves once the pointer is 3+ px away from it,
                                                // so slow movement still adds up instead of being thrown away event by event.
                                                const p = area.mapToItem(null, m.x, m.y)
                                                const last = win.lastMouse
                                                if (last.x < 0) { win.lastMouse = p; return }
                                                if (Math.abs(p.x - last.x) < 3 && Math.abs(p.y - last.y) < 3) return
                                                win.lastMouse = p
                                                if (!win.hoverOk) return
                                                root.mouseSel = true
                                                root.selected = cell.index
                                                root.mouseSel = false
                                            }
                                            onClicked: root.launch(cell.modelData)
                                        }
                                    }
                                }

                                // scrollbar: drag the thumb, or click the track to glide there
                                Item {
                                    id: bar
                                    visible: resultList.contentHeight > resultList.height + 1
                                    x: resultList.width + root.px(3)
                                    y: 0
                                    width: root.px(12)
                                    height: resultList.height

                                    readonly property real scrollable: Math.max(1, resultList.contentHeight - resultList.height)
                                    readonly property real thumbH: Math.max(root.px(36), resultList.height * resultList.height / resultList.contentHeight)
                                    readonly property real maxThumbY: height - thumbH
                                    readonly property real frac: Math.max(0, Math.min(1, (resultList.contentY - resultList.originY) / scrollable))

                                    Rectangle {
                                        id: thumb
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        y: bar.frac * bar.maxThumbY
                                        width: drag.pressed ? root.px(6) : (drag.containsMouse ? root.px(5) : root.px(3))
                                        height: bar.thumbH
                                        radius: width / 2
                                        color: drag.pressed ? root.thumbDrag : (drag.containsMouse ? root.thumbHover : root.thumbIdle)
                                        Behavior on width { NumberAnimation { duration: 80; easing.type: Easing.OutQuad } }
                                        Behavior on color { ColorAnimation { duration: 80 } }
                                    }

                                    MouseArea {
                                        id: drag
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        preventStealing: true
                                        cursorShape: Qt.ArrowCursor
                                        property real grab: 0

                                        function yFor(my) {
                                            const t = Math.max(0, Math.min(bar.maxThumbY, my - grab))
                                            const f = bar.maxThumbY > 0 ? t / bar.maxThumbY : 0
                                            return resultList.originY + f * bar.scrollable
                                        }

                                        onPressed: m => {
                                            const onThumb = m.y >= thumb.y && m.y <= thumb.y + thumb.height
                                            grab = onThumb ? m.y - thumb.y : thumb.height / 2
                                            if (onThumb) glide.running = false
                                            else win.scrollTo(yFor(m.y))
                                        }
                                        onPositionChanged: m => {
                                            if (!pressed) return
                                            win.setScrollImmediately(yFor(m.y))
                                        }
                                    }
                                }
                            }

                            // vertical hairline between list and preview
                            Rectangle {
                                id: vdiv
                                visible: root.results.length > 0
                                anchors.top: parent.top
                                anchors.topMargin: 1
                                anchors.bottom: parent.bottom
                                x: root.listW
                                width: 1
                                color: root.divider
                            }

                            // ---------- preview of the selected app ----------
                            Item {
                                id: preview
                                visible: root.selectedEntry !== null
                                anchors.top: parent.top
                                anchors.topMargin: 1
                                anchors.bottom: parent.bottom
                                anchors.left: vdiv.right
                                anchors.right: parent.right

                                IconImage {
                                    id: bigIcon
                                    anchors.top: parent.top
                                    anchors.topMargin: root.px(22)
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: root.px(96)
                                    height: root.px(96)
                                    source: root.selectedEntry ? root.iconFor(root.selectedEntry) : ""
                                    asynchronous: true
                                    mipmap: true
                                }

                                Text {
                                    id: bigName
                                    anchors.top: bigIcon.bottom
                                    anchors.topMargin: root.px(12)
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: parent.width - root.px(48)
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    text: root.selectedEntry ? root.label(root.selectedEntry) : ""
                                    font.family: root.fontFamilyText
                                    font.pixelSize: root.fsTitle
                                    font.weight: Font.DemiBold
                                    color: root.textColor
                                }

                                Text {
                                    id: bigKind
                                    anchors.top: bigName.bottom
                                    anchors.topMargin: root.px(2)
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "Application"
                                    font.family: root.fontFamilyText
                                    font.pixelSize: root.fsSmall
                                    color: root.dimColor
                                }

                                Rectangle {
                                    id: infoLine
                                    anchors.top: bigKind.bottom
                                    anchors.topMargin: root.px(16)
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: root.px(24)
                                    anchors.rightMargin: root.px(24)
                                    height: 1
                                    color: root.divider
                                }

                                Column {
                                    anchors.top: infoLine.bottom
                                    anchors.topMargin: root.px(12)
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: root.px(24)
                                    anchors.rightMargin: root.px(24)
                                    spacing: root.px(8)

                                    Repeater {
                                        model: root.infoRows
                                        delegate: Item {
                                            required property var modelData
                                            width: parent.width
                                            height: root.px(20)

                                            Text {
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: modelData.k
                                                font.family: root.fontFamilyText
                                                font.pixelSize: root.fsInfo
                                                color: root.dimColor
                                            }
                                            Text {
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: parent.width - root.px(96)
                                                horizontalAlignment: Text.AlignRight
                                                elide: Text.ElideMiddle
                                                text: modelData.v
                                                font.family: root.fontFamilyText
                                                font.pixelSize: root.fsInfo
                                                color: root.textColor
                                            }
                                        }
                                    }
                                }

                                // what Enter will launch
                                Row {
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: root.px(16)
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    spacing: root.px(8)
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: root.px(22)
                                        height: root.px(18)
                                        radius: root.px(5)
                                        color: root.keycapColor
                                        border.width: 1
                                        border.color: root.keycapBorder
                                        Text {
                                            anchors.centerIn: parent
                                            text: "↵"
                                            font.family: root.fontFamilyText
                                            font.pixelSize: root.fsKey
                                            font.weight: Font.DemiBold
                                            color: root.dimColor
                                        }
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.min(implicitWidth, root.px(220))
                                        elide: Text.ElideRight
                                        text: "Open " + (root.selectedEntry ? root.label(root.selectedEntry) : "")
                                        font.family: root.fontFamilyText
                                        font.pixelSize: root.fsInfo
                                        color: root.dimColor
                                    }
                                }
                            }

                            // empty state
                            Column {
                                visible: root.results.length === 0
                                anchors.centerIn: parent
                                spacing: 4
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "No apps found"
                                    font.family: root.fontFamily
                                    font.pixelSize: root.px(17)
                                    font.weight: Font.DemiBold
                                    color: root.textColor
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "Nothing matches “" + root.query.trim() + "”"
                                    font.family: root.fontFamilyText
                                    font.pixelSize: root.fsSmall
                                    color: root.dimColor
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
