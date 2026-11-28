//@ pragma IconTheme MacOS-Like-Dark
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets

// Compact glass app launcher, styled to match Dock.qml (same glass tokens, radii and icon treatment).
//
//   Toggle it with:   qs ipc call launcher toggle      (also: open / close)
//
// Opens on the focused niri output. Type to search, arrows / Tab to move, Enter to launch, Esc to close.
// Frequently launched apps come first; launch counts live in ~/.cache/qs-launcher/usage.json.
//
// The panel is top-anchored like Spotlight and grows / shrinks with the number of results.
Scope {
    id: root

    // ---------- size ----------
    // One knob for the whole launcher: 1.0 = compact, 1.2 = current, 1.4 = large.
    readonly property real uiScale: 1
    function px(v) { return Math.round(v * uiScale) }

    // ---------- fonts ----------
    // Check what is installed with:  fc-list | grep -i "sf pro"
    readonly property string fontFamily: "SF Pro Display"      // search field
    readonly property string fontFamilyText: "SF Pro Text"     // everything else

    // ---------- layout ----------
    // Spotlight style: one wide search bar, results as a vertical list underneath.
    readonly property int columns: 1                 // one result per row (arrow keys move by this)
    readonly property int visibleRows: 7
    readonly property int panelWidth: px(640)
    readonly property int cellH: px(42)              // one result row
    readonly property int iconSize: px(28)
    readonly property int padding: px(6)
    readonly property int searchH: px(38)
    readonly property int sectionH: px(24)
    readonly property int bottomPad: px(10)          // extra air under the last result
    readonly property int panelRadius: px(30)
    readonly property int fsSearch: px(18)
    readonly property int fsName: px(15)
    readonly property int fsSmall: px(13)
    readonly property int fsKey: px(11)
    // false = like Spotlight: just the search bar until you type. true = list your frequent apps right away.
    readonly property bool showWhenEmpty: false
    readonly property bool expanded: showWhenEmpty || query !== ""
    // Shrink / grow the panel with the result count. Set to false for a fixed-height panel.
    readonly property bool fitHeight: true
    readonly property int rowsShown: fitHeight
        ? Math.max(1, Math.min(visibleRows, results.length))
        : visibleRows
    // padding + search (+ gap + section row + list) + padding
    readonly property int panelHeight: 2 * padding + searchH
        + (expanded ? px(8) + sectionH + px(2) + rowsShown * cellH + bottomPad : 0)

    // ---------- theme ----------
    // false = quiet, neutral dark (default). true = the macOS Light look.
    // There is no real backdrop blur here, so the panel is kept opaque.
    readonly property bool light: false

    readonly property color glassBorder:    light ? "#3a000000" : "#1fffffff"   // hairline edge
    readonly property color glassHighlight: light ? "#b3ffffff" : "#14ffffff"   // faint top edge
    readonly property color rimInner:       light ? "#c8ffffff" : "#06ffffff"

    readonly property color panelTop:       light ? "#fbf7f9fd" : "#ff161618"
    readonly property color panelBottom:    light ? "#f9eef3fb" : "#ff111113"

    // Drop shadow: two truly blurred layers (needs Qt 6.7+ for RectangularShadow). A wide, faint ambient
    // shadow plus a tight contact shadow right under the edge. Smooth on white, invisible on dark wallpapers.
    readonly property color shadowAmbient:  light ? "#2e000000" : "#3d000000"
    readonly property color shadowContact:  light ? "#1f000000" : "#33000000"

    readonly property color sheenTop:       light ? "#16ffffff" : "#09ffffff"
    readonly property color sheenMid:       light ? "#06ffffff" : "#03ffffff"

    readonly property color textColor:      light ? "#d9000000" : "#fff2f2f4"   // label
    readonly property color textSoft:       light ? "#d9000000" : "#ffc9c9ce"   // label of rows that are not selected
    readonly property color dimColor:       light ? "#993c3c43" : "#ff8d8d94"   // secondary label
    readonly property color faintColor:     light ? "#993c3c43" : "#ff66666c"   // hints on rows that are not selected
    readonly property color searchHintColor:light ? "#8c3c3c43" : "#ff6f6f76"

    readonly property color tileSelected:   light ? "#2e3c3c43" : "#17ffffff"   // selected row: neutral, no accent
    readonly property color tilePressed:    light ? "#453c3c43" : "#26ffffff"
    readonly property color tileEdge:       light ? "#00000000" : "#0fffffff"   // hairline around the selected row

    readonly property color divider:        light ? "#2e3c3c43" : "#14ffffff"
    readonly property color selectionHi:    light ? "#4d0a84ff" : "#40ffffff"
    readonly property color keycapColor:    light ? "#b8ffffff" : "#12ffffff"
    readonly property color keycapBorder:   light ? "#1f000000" : "#1affffff"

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
                    card.ready = false
                }
            }

            // Keeps the selected tile in view with a short glide instead of a hard jump.
            function ensureVisible() {
                if (root.mouseSel) return
                const row = Math.floor(root.selected / root.columns)
                const top = resultList.originY + row * root.cellH
                const bottom = top + root.cellH
                const cur = scrollAnim.running ? scrollAnim.to : resultList.contentY
                let y = cur
                if (top < y) y = top
                else if (bottom > y + resultList.height) y = bottom - resultList.height
                if (Math.abs(y - cur) > 0.5) win.scrollTo(y, 140)
            }
            function resetScroll() {
                scrollAnim.stop()
                resultList.positionViewAtBeginning()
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

            NumberAnimation {
                id: scrollAnim
                target: resultList
                property: "contentY"
                duration: 200
                easing.type: Easing.OutCubic
            }

            // Smooth scroll to y. Calling it again while it runs retargets from the current position,
            // so quick wheel spins accumulate into one long glide instead of stuttering.
            function scrollTo(y, ms) {
                const maxY = resultList.originY + Math.max(0, resultList.contentHeight - resultList.height)
                const to = Math.max(resultList.originY, Math.min(maxY, y))
                if (!scrollAnim.running && Math.abs(to - resultList.contentY) < 0.5) return
                scrollAnim.stop()
                scrollAnim.from = resultList.contentY
                scrollAnim.to = to
                scrollAnim.duration = ms
                scrollAnim.start()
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
                    // Fully round (a pill) while it is only the search bar, like Spotlight.
                    radius: root.expanded ? Math.min(root.panelRadius, height / 2) : height / 2
                    Behavior on radius {
                        enabled: card.ready
                        NumberAnimation { duration: 110; easing.type: Easing.OutCubic }
                    }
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

                    // inner rim + liquid-glass sheen + top highlight (as on the dock)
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
                        anchors.margins: root.padding

                        // ---------- search field ----------
                        Rectangle {
                            id: searchBox
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            height: root.searchH
                            radius: root.px(15)
                            color: "transparent"

                            // magnifier, drawn so it doesn't depend on the icon theme
                            Item {
                                id: glass
                                anchors.left: parent.left
                                anchors.leftMargin: root.px(12)
                                anchors.verticalCenter: parent.verticalCenter
                                width: root.px(20)
                                height: root.px(20)
                                Rectangle {
                                    x: root.px(1); y: root.px(1)
                                    width: root.px(13); height: root.px(13)
                                    radius: width / 2
                                    color: "transparent"
                                    border.width: 2
                                    border.color: root.searchHintColor
                                }
                                Rectangle {
                                    x: root.px(10.9); y: root.px(12.1)
                                    width: root.px(2.4); height: root.px(7)
                                    radius: width / 2
                                    color: root.searchHintColor
                                    rotation: -45
                                    transformOrigin: Item.Top
                                }
                            }

                            TextInput {
                                id: input
                                anchors.left: glass.right
                                anchors.leftMargin: root.px(14)
                                anchors.right: parent.right
                                anchors.rightMargin: root.px(11)
                                anchors.verticalCenter: parent.verticalCenter
                                clip: true
                                focus: true
                                text: root.query
                                font.family: root.fontFamily
                                font.pixelSize: root.fsSearch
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
                                    color: root.dimColor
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

                        // hairline between the search bar and the results (edge to edge)
                        Rectangle {
                            visible: root.expanded
                            anchors.top: searchBox.bottom
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: -root.padding
                            anchors.rightMargin: -root.padding
                            height: 1
                            color: root.divider
                        }

                        // ---------- section title + what Enter will launch ----------
                        Item {
                            id: sectionRow
                            visible: root.expanded
                            anchors.top: searchBox.bottom
                            anchors.topMargin: root.px(8)
                            anchors.left: parent.left
                            anchors.right: parent.right
                            height: root.sectionH

                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: root.px(10)
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Applications"
                                font.family: root.fontFamilyText
                                font.pixelSize: root.fsSmall - 1
                                font.weight: Font.DemiBold
                                font.letterSpacing: 0.4
                                color: root.faintColor
                            }


                            Row {
                                visible: root.selectedEntry !== null
                                anchors.right: parent.right
                                anchors.rightMargin: root.px(10)
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: root.px(6)
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: root.px(22)
                                    height: root.px(18)
                                    radius: root.px(6)
                                    color: root.keycapColor
                                    border.width: 1
                                    border.color: root.keycapBorder
                                    Text {
                                        anchors.centerIn: parent
                                        text: "↵"
                                        font.family: root.fontFamilyText
                                        font.pixelSize: root.fsKey
                                        font.bold: true
                                        color: root.dimColor
                                    }
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(implicitWidth, root.px(240))
                                    elide: Text.ElideRight
                                    text: "Open " + (root.selectedEntry ? root.label(root.selectedEntry) : "")
                                    font.family: root.fontFamilyText
                                    font.pixelSize: root.fsSmall
                                    color: root.dimColor
                                }
                            }
                        }

                        // ---------- app list ----------
                        Item {
                            id: listWrap
                            visible: root.expanded
                            anchors.top: sectionRow.bottom
                            anchors.topMargin: root.px(2)
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: root.bottomPad
                            anchors.left: parent.left
                            anchors.right: parent.right

                            ListView {
                                id: resultList
                                anchors.fill: parent
                                anchors.rightMargin: bar.visible ? root.px(14) : 0
                                clip: true
                                keyNavigationEnabled: false
                                interactive: contentHeight > height
                                boundsBehavior: Flickable.StopAtBounds
                                // No row recycling, no move animations and a plain array model: the list is rebuilt
                                // on every change, so a stale "ghost" tile from the previous query can't survive.
                                reuseItems: false
                                model: root.results

                                // Zen / Firefox style smooth wheel scrolling.
                                WheelHandler {
                                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                    onWheel: event => {
                                        if (event.pixelDelta.y !== 0) {
                                            // Precision touchpad: follow the pixel movement directly.
                                            scrollAnim.stop()
                                            const maxY = resultList.originY + Math.max(0, resultList.contentHeight - resultList.height)
                                            resultList.contentY = Math.max(resultList.originY, Math.min(maxY, resultList.contentY - event.pixelDelta.y))
                                        } else {
                                            // Mouse wheel: smooth animated steps.
                                            const cur = scrollAnim.running ? scrollAnim.to : resultList.contentY
                                            win.scrollTo(cur - event.angleDelta.y / 120 * root.cellH * 0.6, 220)
                                        }
                                        event.accepted = true
                                    }
                                }

                                delegate: Item {
                                    id: cell
                                    required property var modelData
                                    required property int index
                                    readonly property bool sel: index === root.selected
                                    width: resultList.width
                                    height: root.cellH

                                    Rectangle {
                                        id: tile
                                        anchors.fill: parent
                                        anchors.topMargin: 1
                                        anchors.bottomMargin: 1
                                        radius: root.px(13)
                                        color: area.pressed ? root.tilePressed : (cell.sel ? root.tileSelected : "transparent")
                                        border.width: cell.sel ? 1 : 0
                                        border.color: root.tileEdge
                                        Behavior on color { ColorAnimation { duration: 60 } }
                                    }

                                    // No per-icon shadow layer: a shader pass per icon was the main cost of the old grid.
                                    IconImage {
                                        id: ico
                                        x: root.px(10)
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: root.iconSize
                                        height: root.iconSize
                                        source: root.iconFor(cell.modelData)
                                        asynchronous: true
                                        mipmap: true
                                    }

                                    Text {
                                        x: ico.x + root.iconSize + root.px(12)
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - x - root.px(110)
                                        text: root.label(cell.modelData)
                                        elide: Text.ElideRight
                                        font.family: root.fontFamilyText
                                        font.pixelSize: root.fsName
                                        color: cell.sel ? root.textColor : root.textSoft
                                    }

                                    Text {
                                        anchors.right: parent.right
                                        anchors.rightMargin: root.px(14)
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Application"
                                        font.family: root.fontFamilyText
                                        font.pixelSize: root.fsSmall + 1
                                        color: cell.sel ? root.dimColor : root.faintColor
                                    }

                                    MouseArea {
                                        id: area
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onPositionChanged: m => {
                                            // Ignore events that are not real pointer movement (tiles re-laying out under a still cursor).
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
                                        if (onThumb) scrollAnim.stop()
                                        else win.scrollTo(yFor(m.y), 160)
                                    }
                                    onPositionChanged: m => {
                                        if (!pressed) return
                                        scrollAnim.stop()
                                        resultList.contentY = yFor(m.y)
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
                                    font.bold: true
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
