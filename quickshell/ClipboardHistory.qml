import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets

// Clipboard history popup in the Spotlight style of Launcher.qml: same glass tokens, sizes,
// fonts, search field, keycaps, accent selection and open animation.
//
//   Toggle it with:   qs ipc call clipboard toggle      (also: open / close)
//
// Type to filter, arrows / Tab to move, Enter (or click) to copy the entry and paste it into the window
// you came from, Ctrl+D to delete it from history, Alt+1 ... Alt+9 to pick one of the first nine, Esc to close.
// Image entries show a small preview instead of a plain tile.
//
// Needs `cliphist` and `wl-clipboard` (plus `wtype` for the auto-paste, see autoPaste), Qt 6.7+,
// and the watchers running with your session, e.g. in niri's config.kdl:
//   spawn-at-startup "wl-paste" "--type" "text"  "--watch" "cliphist" "store"
//   spawn-at-startup "wl-paste" "--type" "image" "--watch" "cliphist" "store"
//   Mod+Ctrl+V { spawn "qs" "ipc" "call" "clipboard" "toggle"; }
Scope {
    id: root

    // ---------- size ----------
    // Keep this equal to the launcher's uiScale so both popups match.
    readonly property real uiScale: 1.1
    function px(v) { return Math.round(v * uiScale) }

    // ---------- fonts ----------
    readonly property string fontFamily: "SF Pro Display"      // search field
    readonly property string fontFamilyText: "SF Pro Text"     // everything else

    // ---------- behaviour ----------
    // true = after picking an entry, press Ctrl+V in the window you came from (needs wtype).
    // false = only put it on the clipboard.
    readonly property bool autoPaste: true
    // How long to wait (ms) for focus to return to that window before pasting.
    // If the paste sometimes lands nowhere, raise this.
    readonly property int pasteDelay: 15
    // Image previews are decoded once into this folder (a tmpfs, so it is gone after logout).
    readonly property string thumbDir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/qs-clipboard"

    // ---------- scrolling ----------
    // Rows moved by one mouse-wheel notch.
    readonly property real wheelRows: 3
    // How fast the glide settles, in ms: every this-many ms the list covers ~63% of the distance still to go.
    // Lower = snappier, higher = floatier. A scroll is visually at rest after roughly 4x this.
    readonly property int scrollGlideMs: 60

    // ---------- layout (same Spotlight proportions as Launcher.qml) ----------
    readonly property int visibleRows: 7
    readonly property int maxItems: 30            // newest N history entries are loaded
    readonly property int rowH: px(46)            // two-line result row
    readonly property int iconSize: px(30)
    readonly property int searchH: px(46)
    readonly property int panelRadius: px(16)
    readonly property int fsSearch: px(19)
    readonly property int fsName: px(14)
    readonly property int fsSub: px(12)
    readonly property int fsSmall: px(14)
    readonly property int fsKey: px(12)
    readonly property int panelWidth: px(600)
    readonly property int rowsShown: Math.max(2, Math.min(visibleRows, results.length))
    // search + hairline + gap + list + air under the list
    readonly property int panelHeight: searchH + 1 + px(6) + rowsShown * rowH + px(8)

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

    // clipboard-only: the round copy button, and the url / image kind tiles (muted in the dark theme)
    readonly property color accentSub:      "#d9ffffff"   // secondary label on the selected (blue) row
    readonly property color accentButton:   "#ff3b81ed"   // copy button on the selected row
    readonly property color accentTileEdge: "#59ffffff"   // hairline around kind tiles on the selected row
    readonly property color copyBtnColor:   light ? "#dfe2e9" : "#2e2e32"
    readonly property color urlTop:         light ? "#ff4fb0ff" : "#ff5b8fd6"
    readonly property color urlBottom:      light ? "#ff0a6cff" : "#ff3b6cb8"
    readonly property color imgTop:         light ? "#ff5ee08a" : "#ff5fae7e"
    readonly property color imgBottom:      light ? "#ff1fae55" : "#ff3d8a5b"

    // ---------- state ----------
    property bool open: false
    property string screenName: ""
    property string query: ""
    property string pendingCopyId: ""
    property int thumbRevision: 0
    property int selected: 0
    property bool mouseSel: false      // selection changed by hovering: don't scroll under the cursor
    property bool loaded: false
    property var items: []             // [{ id, line, text, lower, binary }]

    // Every word you type must appear somewhere in the entry (case-insensitive).
    readonly property var results: {
        const q = (query || "").trim().toLowerCase().replace(/\s+/g, " ")
        if (q === "") return items
        const toks = q.split(" ")
        return items.filter(c => toks.every(t => c.lower.indexOf(t) >= 0))
    }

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
        if (!clipList.running) clipList.running = true
        open = true
    }

    function move(d) {
        const n = results.length
        if (n === 0) return
        selected = Math.max(0, Math.min(n - 1, selected + d))
    }

    // Put an entry back on the clipboard, close the popup and (if autoPaste) paste it.
    function copy(c) {
        if (!c) return
        pendingCopyId = String(c.id)
        hide()
        clipboardCopy.running = true
    }

    // Remove an entry from cliphist's history (and from the list right away).
    function remove(c) {
        if (!c) return
        items = items.filter(i => i.id !== c.id)
        Quickshell.execDetached(["sh", "-c", 'printf "%s\\n" "$1" | cliphist delete', "sh", c.line])
    }

    // Turns one cliphist line into what the row shows: a kind (text / url / image / binary),
    // a title and a small grey subtitle, e.g. "URL · en.wikipedia.org".
    //   "[[ binary data 12 KiB png 800x600 ]]" -> Image / "PNG 800x600 · 12 KiB"
    function describe(body, binary) {
        if (binary) {
            const m = body.match(/^\[\[ binary data (\d+ \w+) (\w+)(?: (\d+x\d+))? \]\]$/)
            if (!m) return { kind: "binary", title: body, sub: "Binary" }
            const img = /png|jpe?g|bmp|gif|webp|tiff?/i.test(m[2])
            return {
                kind: img ? "image" : "binary",
                title: img ? "Image" : "Binary data",
                sub: m[2].toUpperCase() + (m[3] ? " " + m[3] : "") + " · " + m[1]
            }
        }
        const t = body.trim()
        const u = t.match(/^[a-z][a-z0-9+.\-]*:\/\/([^\/\s:?#]+)\S*$/i)
        if (u) return { kind: "url", title: t, sub: "URL · " + u[1] }
        // cliphist cuts long previews with an ellipsis, so only count what is complete.
        const n = body.length
        return {
            kind: "text",
            title: body,
            sub: body.endsWith("…") ? "Text" : "Text · " + n + (n === 1 ? " character" : " characters")
        }
    }

    function applyListOutput(lines) {
        const out = []
        for (let i = 0; i < lines.length && out.length < maxItems; i++) {
            const l = lines[i]
            const tab = l.indexOf("\t")
            if (tab <= 0) continue
            const body = l.substring(tab + 1)
            const bin = body.startsWith("[[ binary data")
            const d = describe(body, bin)
            out.push({
                id: l.substring(0, tab),
                line: l,
                text: body,
                lower: body.toLowerCase(),
                binary: bin,
                kind: d.kind,
                title: d.title,
                sub: d.sub
            })
        }
        items = out
        loaded = true
    }

    // ---------- history from cliphist ----------
    // Prints the newest entries as soon as they are listed, then cleans and decodes image thumbnails.
    // $1 = folder, $2 = how many entries
    readonly property string listScript: `
        d="$1"; n="$2"
        mkdir -p "$d"
        l=$(cliphist list | head -n "$n")
        printf '%s\\n' "$l"
        printf '%s\\n' '__QS_CLIP_LIST_READY__'
        ids=$(printf '%s\\n' "$l" | grep -F "[[ binary data" | grep -Ei " (png|jpe?g|bmp|gif|webp|tiff?) " | cut -f1)
        for f in "$d"/*; do
            [ -e "$f" ] || continue
            printf '%s\\n' "$ids" | grep -qx "$(basename "$f")" || rm -f "$f"
        done
        thumbs_changed=0
        for id in $ids; do
            [ -s "$d/$id" ] && continue
            if cliphist decode "$id" > "$d/$id" 2>/dev/null && [ -s "$d/$id" ]; then
                thumbs_changed=1
            else
                rm -f "$d/$id"
            fi
        done
        if [ "$thumbs_changed" -eq 1 ]; then
            printf '%s\\n' '__QS_CLIP_THUMBS_READY__'
        fi
    `

    Process {
        id: clipList
        property var pendingLines: []
        command: ["sh", "-c", root.listScript, "sh", root.thumbDir, String(root.maxItems)]
        onRunningChanged: if (running) pendingLines = []
        stdout: SplitParser {
            onRead: data => {
                if (data === "__QS_CLIP_LIST_READY__") {
                    root.applyListOutput(clipList.pendingLines)
                    clipList.pendingLines = []
                } else if (data === "__QS_CLIP_THUMBS_READY__") {
                    root.thumbRevision++
                } else {
                    clipList.pendingLines.push(data)
                }
            }
        }
    }

    // ---------- copy back + paste ----------
    Process {
        id: clipboardCopy
        command: ["sh", "-c", 'cliphist decode "$1" | wl-copy', "sh", root.pendingCopyId]
        onExited: code => { if (code === 0 && root.autoPaste) pasteTimer.start() }
    }

    Timer {
        id: pasteTimer
        interval: root.pasteDelay
        repeat: false
        onTriggered: Quickshell.execDetached(["wtype", "-M", "ctrl", "v", "-m", "ctrl"])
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
        target: "clipboard"
        function toggle(): void { root.toggle() }
        function open(): void { root.show() }
        function close(): void { root.hide() }
    }

    // ---------- window: one per screen, only the focused one is shown ----------
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            readonly property bool here: root.screenName === modelData.name
            visible: here && root.open
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "qs-clipboard"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: (here && root.open) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            // Hover only selects after the mouse has settled, and only when the pointer really moved.
            property bool hoverOk: false
            property point lastMouse: Qt.point(-1, -1)
            Timer { id: hoverGate; interval: 60; onTriggered: win.hoverOk = true }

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
                const maxY = view.originY + Math.max(0, view.contentHeight - view.height)
                return Math.max(view.originY, Math.min(maxY, y))
            }
            // Where the list is heading, or where it is when it is standing still.
            function destination() { return glide.running ? scrollTarget : view.contentY }
            function scrollTo(y) {
                scrollTarget = Math.round(clampY(y))
                if (Math.abs(scrollTarget - view.contentY) > 0.5) glide.running = true
            }
            function scrollBy(dy) { scrollTo(destination() + dy) }
            // No glide: touchpad fingers and the scrollbar thumb follow the pointer 1:1.
            function setScrollImmediately(y) {
                glide.running = false
                view.contentY = clampY(y)
                scrollTarget = view.contentY
            }

            FrameAnimation {
                id: glide
                onTriggered: {
                    // grabbing the list with touch hands control back to the Flickable
                    if (view.dragging || view.flicking) { glide.running = false; return }
                    const target = win.clampY(win.scrollTarget)
                    const dist = target - view.contentY
                    if (Math.abs(dist) < 1) {
                        view.contentY = target
                        glide.running = false
                        return
                    }
                    const dtMs = Math.min(frameTime, 0.05) * 1000
                    view.contentY += dist * (1 - Math.exp(-dtMs / root.scrollGlideMs))
                }
            }

            // Keeps the selected row in view (glides there, measured from where the list is heading).
            function ensureVisible() {
                if (root.mouseSel) return
                const top = view.originY + root.selected * root.rowH
                const bottom = top + root.rowH
                const cur = destination()
                let y = cur
                if (top < y) y = top
                else if (bottom > y + view.height) y = bottom - view.height
                if (Math.abs(y - cur) > 0.5) scrollTo(y)
            }
            function resetScroll() {
                glide.running = false
                view.positionViewAtBeginning()
                scrollTarget = view.contentY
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

                // no dimming; this only catches clicks outside the card
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                    onClicked: root.hide()
                }

                Rectangle {
                    id: card
                    // True once the open animation is done; the card only animates its height after that.
                    property bool ready: false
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

                    // Soft shadow, drawn analytically by one shader per layer (same as the launcher).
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

                    // inner rim + liquid-glass sheen + top highlight (as on the launcher and dock)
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

                        // ---------- search bar (no box: the card itself is the bar) ----------
                        Item {
                            id: searchBox
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            height: root.searchH

                            // clipboard glyph: a smooth vector outline (no icon theme needed), same box and
                            // line weight as the launcher's magnifier
                            Item {
                                id: glass
                                anchors.left: parent.left
                                anchors.leftMargin: root.px(16)
                                anchors.verticalCenter: parent.verticalCenter
                                width: root.px(16)
                                height: root.px(16)

                                Shape {
                                    // drawn on a 16 x 16 grid, scaled with uiScale
                                    width: 16
                                    height: 16
                                    scale: root.uiScale
                                    transformOrigin: Item.TopLeft
                                    preferredRendererType: Shape.CurveRenderer

                                    ShapePath {
                                        strokeColor: root.searchHintColor
                                        strokeWidth: 1.6
                                        fillColor: "transparent"
                                        capStyle: ShapePath.RoundCap
                                        joinStyle: ShapePath.RoundJoin
                                        // board (open at the top where the clip sits), clip, two text lines
                                        PathSvg {
                                            path: "M 5.25 3 H 4.75 A 2.25 2.25 0 0 0 2.5 5.25 V 12.5 A 2.25 2.25 0 0 0 4.75 14.75 H 11.25 A 2.25 2.25 0 0 0 13.5 12.5 V 5.25 A 2.25 2.25 0 0 0 11.25 3 H 10.75 "
                                                + "M 6.65 1.25 H 9.35 A 1.4 1.4 0 0 1 10.75 2.65 V 3.1 A 1.4 1.4 0 0 1 9.35 4.5 H 6.65 A 1.4 1.4 0 0 1 5.25 3.1 V 2.65 A 1.4 1.4 0 0 1 6.65 1.25 Z "
                                                + "M 5.5 7.6 H 10.5 "
                                                + "M 5.5 10.8 H 8.5"
                                        }
                                    }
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
                                    text: "Clipboard"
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
                                    case Qt.Key_Enter: root.copy(root.results[root.selected]); break
                                    case Qt.Key_Tab:
                                    case Qt.Key_Down: root.move(1); break
                                    case Qt.Key_Backtab:
                                    case Qt.Key_Up: root.move(-1); break
                                    case Qt.Key_PageDown: root.move(root.visibleRows); break
                                    case Qt.Key_PageUp: root.move(-root.visibleRows); break
                                    default:
                                        // Alt+1 ... Alt+9 copies the 1st ... 9th entry.
                                        if (alt && event.key >= Qt.Key_1 && event.key <= Qt.Key_9)
                                            root.copy(root.results[event.key - Qt.Key_1])
                                        else if (ctrl && event.key === Qt.Key_D) root.remove(root.results[root.selected])
                                        else if (ctrl && (event.key === Qt.Key_N || event.key === Qt.Key_J)) root.move(1)
                                        else if (ctrl && (event.key === Qt.Key_P || event.key === Qt.Key_K)) root.move(-1)
                                        else return
                                    }
                                    event.accepted = true
                                }
                            }
                        }

                        // hairline between the search bar and the results (edge to edge)
                        Rectangle {
                            anchors.top: searchBox.bottom
                            anchors.left: parent.left
                            anchors.right: parent.right
                            height: 1
                            color: root.divider
                        }

                        // ---------- history list ----------
                        Item {
                            id: listWrap
                            anchors.top: searchBox.bottom
                            anchors.topMargin: 1 + root.px(6)
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: root.px(8)
                            anchors.left: parent.left
                            anchors.leftMargin: root.px(8)
                            anchors.right: parent.right
                            anchors.rightMargin: root.px(8)

                            ListView {
                                id: view
                                anchors.fill: parent
                                anchors.rightMargin: bar.visible ? root.px(14) : 0
                                clip: true
                                reuseItems: false
                                // build rows ahead of the view so scrolling never waits on creating them
                                cacheBuffer: root.rowH * 12
                                boundsBehavior: Flickable.StopAtBounds
                                interactive: contentHeight > height
                                model: root.results

                                // Zen / Firefox style smooth wheel scrolling (same as the launcher).
                                WheelHandler {
                                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                    onWheel: event => {
                                        if (event.pixelDelta.y !== 0) {
                                            // precision touchpad: the list follows the fingers 1:1
                                            win.setScrollImmediately(view.contentY - event.pixelDelta.y)
                                        } else {
                                            // mouse wheel: every notch moves the destination, the glide does the rest
                                            win.scrollBy(-event.angleDelta.y / 120 * root.rowH * root.wheelRows)
                                        }
                                        event.accepted = true
                                    }
                                }

                                delegate: Item {
                                    id: entry
                                    required property var modelData
                                    required property int index
                                    readonly property bool sel: index === root.selected
                                    width: view.width
                                    height: root.rowH

                                    Rectangle {
                                        id: tile
                                        anchors.fill: parent
                                        anchors.topMargin: 1
                                        anchors.bottomMargin: 1
                                        radius: root.px(9)
                                        color: area.pressed ? root.accentPressed : (entry.sel ? root.accent : root.accentClear)
                                        Behavior on color { ColorAnimation { duration: 80; easing.type: Easing.OutQuad } }
                                    }

                                    // kind icon (drawn, no icon theme needed): page / link / picture
                                    Item {
                                        id: kindIcon
                                        x: root.px(10)
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: root.iconSize
                                        height: root.iconSize
                                        readonly property bool hasThumb: preview.status === Image.Ready

                                        // text: a white page with a few grey lines
                                        Rectangle {
                                            visible: entry.modelData.kind === "text"
                                            anchors.fill: parent
                                            radius: root.px(8)
                                            color: root.light ? "#ffffffff" : "#2effffff"
                                            border.width: 1
                                            border.color: root.keycapBorder
                                            Repeater {
                                                model: 4
                                                Rectangle {
                                                    required property int index
                                                    x: root.px(7)
                                                    y: root.px(8) + index * root.px(4.5)
                                                    width: index === 3 ? root.px(9) : root.px(18)
                                                    height: root.px(1.6)
                                                    radius: height / 2
                                                    color: root.light ? "#59000000" : "#66ffffff"
                                                }
                                            }
                                        }

                                        // url: blue tile
                                        Rectangle {
                                            visible: entry.modelData.kind === "url"
                                            anchors.fill: parent
                                            radius: root.px(8)
                                            border.width: entry.sel ? 1 : 0
                                            border.color: root.accentTileEdge
                                            gradient: Gradient {
                                                GradientStop { position: 0.0; color: root.urlTop }
                                                GradientStop { position: 1.0; color: root.urlBottom }
                                            }
                                            Text {
                                                anchors.centerIn: parent
                                                text: "www"
                                                font.family: root.fontFamilyText
                                                font.pixelSize: root.px(10)
                                                font.bold: true
                                                color: "#ffffffff"
                                            }
                                        }

                                        // image: the real picture, rounded like the other tiles.
                                        // Falls back to the green tile below until (or unless) the preview exists.
                                        ClippingRectangle {
                                            visible: kindIcon.hasThumb
                                            anchors.fill: parent
                                            radius: root.px(8)
                                            color: "transparent"
                                            border.width: 1
                                            border.color: root.keycapBorder
                                            Image {
                                                id: preview
                                                anchors.fill: parent
                                                source: entry.modelData.kind === "image"
                                                    ? "file://" + root.thumbDir + "/" + entry.modelData.id + "?rev=" + root.thumbRevision : ""
                                                sourceSize.width: root.iconSize * 2
                                                sourceSize.height: root.iconSize * 2
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true
                                                mipmap: true
                                            }
                                        }

                                        // image (no preview) / binary: green tile
                                        Rectangle {
                                            visible: (entry.modelData.kind === "image" && !kindIcon.hasThumb) || entry.modelData.kind === "binary"
                                            anchors.fill: parent
                                            radius: root.px(8)
                                            border.width: entry.sel ? 1 : 0
                                            border.color: root.accentTileEdge
                                            gradient: Gradient {
                                                GradientStop { position: 0.0; color: root.imgTop }
                                                GradientStop { position: 1.0; color: root.imgBottom }
                                            }
                                            Text {
                                                anchors.centerIn: parent
                                                text: entry.modelData.kind === "image" ? "IMG" : "BIN"
                                                font.family: root.fontFamilyText
                                                font.pixelSize: root.px(10)
                                                font.bold: true
                                                color: "#ffffffff"
                                            }
                                        }
                                    }

                                    // round "copy" button on the right, like Spotlight's action button
                                    Rectangle {
                                        id: copyBtn
                                        anchors.right: parent.right
                                        anchors.rightMargin: root.px(12)
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: root.px(26)
                                        height: root.px(26)
                                        radius: width / 2
                                        color: entry.sel ? root.accentButton : root.copyBtnColor
                                        property color glyph: entry.sel ? root.accentText : root.dimColor
                                        Behavior on color { ColorAnimation { duration: 80; easing.type: Easing.OutQuad } }
                                        Behavior on glyph { ColorAnimation { duration: 80; easing.type: Easing.OutQuad } }
                                        Rectangle {
                                            x: root.px(10); y: root.px(6)
                                            width: root.px(9); height: root.px(11)
                                            radius: root.px(2)
                                            color: "transparent"
                                            border.width: 1
                                            border.color: copyBtn.glyph
                                        }
                                        Rectangle {
                                            x: root.px(7); y: root.px(9)
                                            width: root.px(9); height: root.px(11)
                                            radius: root.px(2)
                                            color: copyBtn.color
                                            border.width: 1
                                            border.color: copyBtn.glyph
                                        }
                                    }

                                    Column {
                                        anchors.left: kindIcon.right
                                        anchors.leftMargin: root.px(12)
                                        anchors.right: copyBtn.left
                                        anchors.rightMargin: root.px(12)
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: root.px(1)
                                        // Title: Normal and Medium weight stacked and cross-faded, so the text
                                        // gets its "bolder when selected" emphasis without a hard weight swap.
                                        Item {
                                            id: titleBox
                                            width: parent.width
                                            height: titleNormal.implicitHeight
                                            property real mix: entry.sel ? 1 : 0
                                            Behavior on mix { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                                            Text {
                                                id: titleNormal
                                                width: parent.width
                                                opacity: 1 - titleBox.mix
                                                text: entry.modelData.title
                                                elide: Text.ElideRight
                                                maximumLineCount: 1
                                                font.family: root.fontFamilyText
                                                font.pixelSize: root.fsName
                                                font.weight: Font.Normal
                                                color: entry.sel ? root.accentText : root.textColor
                                                Behavior on color { ColorAnimation { duration: 110; easing.type: Easing.OutCubic } }
                                            }
                                            Text {
                                                width: parent.width
                                                opacity: titleBox.mix
                                                visible: opacity > 0
                                                text: entry.modelData.title
                                                elide: Text.ElideRight
                                                maximumLineCount: 1
                                                font.family: root.fontFamilyText
                                                font.pixelSize: root.fsName
                                                font.weight: Font.Medium
                                                color: root.accentText
                                            }
                                        }
                                        Text {
                                            width: parent.width
                                            text: entry.modelData.sub
                                            elide: Text.ElideRight
                                            maximumLineCount: 1
                                            font.family: root.fontFamilyText
                                            font.pixelSize: root.fsSub
                                            color: entry.sel ? root.accentSub : root.dimColor
                                            Behavior on color { ColorAnimation { duration: 80; easing.type: Easing.OutQuad } }
                                        }
                                    }

                                    MouseArea {
                                        id: area
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onPositionChanged: m => {
                                            // Ignore events that are not real pointer movement (rows re-laying out under a still cursor).
                                            const p = area.mapToItem(null, m.x, m.y)
                                            const last = win.lastMouse
                                            if (last.x < 0) { win.lastMouse = p; return }
                                            if (Math.abs(p.x - last.x) < 3 && Math.abs(p.y - last.y) < 3) return
                                            win.lastMouse = p
                                            if (!win.hoverOk) return
                                            root.mouseSel = true
                                            root.selected = entry.index
                                            root.mouseSel = false
                                        }
                                        onClicked: root.copy(entry.modelData)
                                    }
                                }
                            }

                            // scrollbar: drag the thumb, or click the track to glide there
                            Item {
                                id: bar
                                visible: view.contentHeight > view.height + 1
                                x: view.width + root.px(3)
                                y: 0
                                width: root.px(12)
                                height: view.height

                                readonly property real scrollable: Math.max(1, view.contentHeight - view.height)
                                readonly property real thumbH: Math.max(root.px(36), view.height * view.height / view.contentHeight)
                                readonly property real maxThumbY: height - thumbH
                                readonly property real frac: Math.max(0, Math.min(1, (view.contentY - view.originY) / scrollable))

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
                                        return view.originY + f * bar.scrollable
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

                            // empty state
                            Column {
                                visible: root.loaded && root.results.length === 0
                                anchors.centerIn: parent
                                spacing: 4
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: root.query.trim() === "" ? "Clipboard history is empty" : "No matches"
                                    font.family: root.fontFamily
                                    font.pixelSize: root.px(17)
                                    font.weight: Font.DemiBold
                                    color: root.textColor
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: root.query.trim() === ""
                                        ? "Needs: wl-paste --watch cliphist store"
                                        : "Nothing matches “" + root.query.trim() + "”"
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
