import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import Quickshell.Io

PanelWindow {
    id: win

    required property var modelData
    screen: modelData

    // Anchored to the top edge only => horizontally centred. The island itself floats
    // `topGap` pixels below the screen edge, like the Dynamic Island.
    anchors.top: true
    // Spare room around the largest page so the spring overshoot is never clipped.
    implicitWidth: 920
    implicitHeight: 800
    color: "transparent"

    // ───────────── look & feel knobs ─────────────
    // Resting capsule = the camera pill / Dynamic Island on the MacBook Pro with PROLED XDR
    // display. Numbers are in points, measured on the 16" model: 58 x 31, top edge 8.5 below
    // the screen edge, fully round ends.
    readonly property real topGap: 8.5        // screen edge → island
    readonly property real idleH: 32          // height of the resting capsule (a touch taller = rounder look)
    readonly property real idleW: 58          // width of the resting capsule (empty pill)
    readonly property real idlePadX: 12       // clock at rest: space between the digits and the capsule edge, per side (same as LeftPill's padX)
    readonly property bool idleClock: true    // true = show the time at rest (pill widens to fit it); false = empty 58x31 pill
    readonly property bool cutoutLook: true   // true = flat pure black, no rim / shadow at rest, like a real cutout
    readonly property real openR: 32          // corner radius of the opened island (Apple's measured value)
    readonly property real notifW: 380      // width of the island while showing a notification
    readonly property int notifBodyLines: 1 // body lines shown in a notification (1 = slimmest)
    readonly property bool shadowOn: true   // soft drop shadow under the island (needs Qt 6.5+)
    readonly property real ringSize: 16     // diameter of the timer/stopwatch progress ring
    readonly property bool ringSmooth: true // glide between seconds (false = tick once per second, fewer redraws)
    readonly property string fontFamily: "Inter"   // the text Island.qml draws itself (the pages set their own)
    // Volume / brightness capsule (the OSD).
    readonly property real osdW: 200          // width of the capsule while it shows
    readonly property int osdHoldMs: 1400     // how long it stays after the last key press
    readonly property int osdFillMs: 50       // fill smoothing per key press; 0 = jump straight to the new level
    // Grow with a lively bounce, settle back with a tighter spring. The OSD gets a much stiffer
    // spring than the pages so it is open within ~100 ms of the key press (4 / 0.52 needs ~280 ms).
    readonly property real springStiffness: mode === "osd" ? 10 : 4
    readonly property real springDamping: mode === "expanded" ? 0.38 : mode === "notif" ? 0.42 : mode === "osd" ? 0.5 : 0.52

    // Reserve the gap plus the resting capsule.
    exclusiveZone: Math.round(topGap + idleH)
    // Input is limited to the island (plus the strip of gap above it).
    mask: Region { item: hitbox }
    WlrLayershell.namespace: "island"
    // Wi-Fi, countdown custom-duration, and notes pages accept keyboard input.
    WlrLayershell.keyboardFocus: win.mode === "expanded" && (win.page === "wifi" || win.page === "timer" || win.page === "notes")
        ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    // ───────────── state ─────────────
    property bool hovered: false
    property string page: "home"
    property bool osdOn: false
    property bool osdArmed: false
    property string osdKind: "volume"

    // keep the island open while a Wi-Fi password is being typed
    readonly property bool open: hovered || (page === "wifi" && Net.askFor !== "")

    // priority: open > notification > volume OSD > idle
    readonly property string mode: open ? "expanded" : Notifs.active ? "notif" : osdOn ? "osd" : "idle"

    readonly property var pageItem: ({
        home: homePage, weather: weatherPage, system: systemPage, calendar: calendarPage,
        wifi: wifiPage, bluetooth: btPage, notifs: notifPage, power: powerPage,
        timer: timerPage, notes: notesPage
    })[page]

    // Shared countdown state survives page changes while Quickshell is running.
    property int timerRemaining: 0
    property int timerInitial: 0
    property bool timerRunning: false
    property bool timerFinished: false

    // Stopwatch state is shared with the timer page and compact island display.
    property int stopwatchElapsed: 0
    property bool stopwatchRunning: false
    property bool stopwatchStarted: false

    function startCountdown(minutes) {
        // Keep countdown and stopwatch mutually exclusive to avoid ambiguous display.
        stopwatchRunning = false
        stopwatchStarted = false
        stopwatchElapsed = 0
        const seconds = Math.max(1, Math.min(36000, Math.round(Number(minutes) * 60)))
        timerInitial = seconds
        timerRemaining = seconds
        timerFinished = false
        timerRunning = true
    }
    function pauseCountdown() { timerRunning = false }
    function resumeCountdown() {
        if (timerRemaining > 0) {
            timerFinished = false
            timerRunning = true
        }
    }
    function resetCountdown() {
        timerRunning = false
        timerRemaining = 0
        timerInitial = 0
        timerFinished = false
    }
    function startStopwatch() {
        timerRunning = false
        timerRemaining = 0
        timerInitial = 0
        timerFinished = false
        stopwatchElapsed = 0
        stopwatchStarted = true
        stopwatchRunning = true
    }
    function pauseStopwatch() { stopwatchRunning = false }
    function resumeStopwatch() {
        if (stopwatchStarted) stopwatchRunning = true
    }
    function resetStopwatch() {
        stopwatchRunning = false
        stopwatchStarted = false
        stopwatchElapsed = 0
    }

    function formatCountdown(totalSeconds) {
        const s = Math.max(0, Math.floor(totalSeconds))
        const h = Math.floor(s / 3600)
        const m = Math.floor((s % 3600) / 60)
        const r = s % 60
        const mm = (m < 10 ? "0" : "") + m
        const ss = (r < 10 ? "0" : "") + r
        return h > 0 ? h + ":" + mm + ":" + ss : mm + ":" + ss
    }

    // Notes are saved locally in the same Quickshell config folder.
    property string notesText: ""
    property bool notesLoaded: false
    function saveNotes(value) {
        notesText = value
        notesSaveTimer.restart()
    }

    // ───────────── target geometry ─────────────
    // Idle, OSD and notification all morph the same black capsule; only the expanded
    // panel uses the page's own size.
    readonly property real targetW: mode === "idle" ? idle.wantW
        : mode === "notif" ? Math.max(notifW, idle.wantW)
        : mode === "osd" ? win.osdW
        : pageItem.wantW
    readonly property real targetH: mode === "idle" || mode === "osd" ? idleH
        : mode === "notif" ? notifLayer.wantH
        : pageItem.wantH
    // Fully round capsule that gently squares up as it grows taller.
    readonly property real targetR: mode === "expanded" ? openR
        : mode === "notif" ? Math.min(targetH / 2, openR)
        : Math.min(targetH / 2, 24)

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property real vol: sink && sink.audio ? sink.audio.volume : 0
    readonly property bool muted: sink && sink.audio ? sink.audio.muted : false
    // What the OSD shows: volume or brightness, 0..1 (volume can go past 1 when over-amplified).
    readonly property real osdLevel: osdKind === "brightness" ? Brightness.value : vol
    readonly property real osdFrac: Math.max(0, Math.min(1, osdLevel))
    readonly property bool osdMuted: osdKind === "volume" && muted
    readonly property string volGlyph: (muted || vol <= 0) ? "" : vol > 0.5 ? "" : ""

    // Checked every second, but `now` only changes when the minute does, so the clock
    // repaints once a minute.
    property date now: new Date()
    Timer {
        interval: 1000
        repeat: true
        running: true
        onTriggered: {
            const d = new Date()
            if (Math.floor(d.getTime() / 60000) !== Math.floor(win.now.getTime() / 60000))
                win.now = d
        }
    }

    // live system stats only while the island is open
    readonly property bool sysWanted: mode === "expanded"
    property bool sysHeld: false
    onSysWantedChanged: {
        if (sysWanted) sysT.restart()
        else {
            sysT.stop()
            if (sysHeld) { sysHeld = false; SysInfo.release() }
        }
    }
    // start polling only after the open animation, so it doesn't hitch
    Timer {
        id: sysT
        interval: 320
        onTriggered: if (win.sysWanted && !win.sysHeld) { win.sysHeld = true; SysInfo.acquire() }
    }

    // Shared by the island and the thin strip above it (see edgeStrip).
    function pointerOverIsland(over) {
        if (over) { collapseT.stop(); resetT.stop(); expandT.restart() }
        else { expandT.stop(); collapseT.restart() }
    }

    function pokeOsd(kind) {
        if (!osdArmed) return
        osdKind = kind
        osdOn = true
        osdTimer.restart()
    }

    Timer {
        id: countdownTimer
        interval: 1000
        repeat: true
        running: win.timerRunning || win.stopwatchRunning
        onTriggered: {
            if (win.timerRunning) {
                if (win.timerRemaining <= 1) {
                    win.timerRemaining = 0
                    win.timerRunning = false
                    win.timerFinished = true
                } else {
                    win.timerRemaining -= 1
                }
            } else if (win.stopwatchRunning) {
                win.stopwatchElapsed += 1
            }
        }
    }

    FileView {
        id: notesFile
        path: Quickshell.shellPath("notes.txt")
        onLoaded: {
            win.notesText = text()
            win.notesLoaded = true
        }
        onLoadFailed: win.notesLoaded = true
    }
    Timer {
        id: notesSaveTimer
        interval: 350
        repeat: false
        onTriggered: notesFile.setText(win.notesText)
    }

    PwObjectTracker { objects: win.sink ? [win.sink] : [] }

    Connections {
        target: win.sink ? win.sink.audio : null
        ignoreUnknownSignals: true
        function onVolumeChanged() { win.pokeOsd("volume") }
        function onMutedChanged() { win.pokeOsd("volume") }
    }

    Connections {
        target: Brightness
        function onValueChanged() { if (!win.hovered) win.pokeOsd("brightness") }
    }

    Timer { id: osdTimer; interval: win.osdHoldMs; onTriggered: win.osdOn = false }
    Timer { running: true; interval: 2000; onTriggered: win.osdArmed = true }   // ignore startup volume / workspace events
    // Short intent delay so the island doesn't flicker open when the mouse just passes over.
    // While a notification is showing the delay is longer, so a quick click can dismiss it.
    Timer { id: expandT; interval: Notifs.active ? 600 : 10; onTriggered: win.hovered = true }
    // Shorter exit delay, while keeping a small buffer to avoid flicker when crossing the edge.
    Timer { id: collapseT; interval: 120; onTriggered: { win.hovered = false; resetT.restart() } }
    // after closing, the next open starts on the home page again
    Timer { id: resetT; interval: 450; onTriggered: if (!win.hovered) win.page = "home" }

    // ───────────── drop shadow ─────────────
    // A blurred black twin of the island, drawn underneath. It is a sibling (not a child)
    // because the island clips its contents. Deeper when open, barely there when idle.
    Rectangle {
        x: island.x
        y: island.y + 6
        width: island.width
        height: island.height
        radius: bg.radius
        color: "black"
        visible: win.shadowOn && opacity > 0.01
        opacity: win.mode === "expanded" ? 0.5
               : win.mode === "idle" || win.mode === "osd" ? (win.cutoutLook ? 0 : 0.22)
               : 0.36
        Behavior on opacity { NumberAnimation { duration: 240 } }
        layer.enabled: win.shadowOn
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: 1.0
            blurMax: 36
        }
    }

    // ───────────── the island ─────────────
    Item {
        id: island
        anchors.horizontalCenter: parent.horizontalCenter
        // Detached: floats below the screen edge instead of being fused to it.
        y: win.topGap
        width: win.targetW
        height: win.targetH
        clip: true

        // Dynamic-Island motion: real springs, so an interrupted animation (hover in and
        // out quickly) keeps its velocity instead of restarting. Tune the feel with
        // `spring` (stiffness, higher = snappier) and `damping` (higher = less bounce);
        // both follow `springStiffness` / `springDamping` (top of the file): the OSD is stiff and quick,
        // and growing bounces more than settling back.
        Behavior on width  { SpringAnimation { spring: win.springStiffness; damping: win.springDamping; epsilon: 0.3 } }
        Behavior on height { SpringAnimation { spring: win.springStiffness; damping: win.springDamping; epsilon: 0.3 } }

        Rectangle {
            id: bg
            anchors.fill: parent
            radius: win.targetR
            color: win.cutoutLook && win.mode !== "expanded" ? "#000000" : Theme.bg
            Behavior on color { ColorAnimation { duration: 200 } }
            Behavior on radius {
                NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
            }
        }

        HoverHandler {
            onHoveredChanged: win.pointerOverIsland(hovered)
        }

        // ── idle ──
        // Quiet by default: an empty pill, exactly the camera cutout. The ring + time
        // appear only while a countdown or stopwatch is running (or if idleClock is on).
        Item {
            id: idle
            anchors.fill: parent
            opacity: win.mode === "idle" ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity {
                SequentialAnimation {
                    PauseAnimation { duration: win.mode === "idle" ? 90 : 0 }
                    NumberAnimation { duration: win.mode === "osd" ? 40 : 140 }
                }
            }

            readonly property bool hasContent: win.idleClock || progressRing.active
            // Empty: exactly idleW. With content: as wide as the content plus even side padding.
            // Rounded to an even number so the centred capsule lands on whole pixels
            // (no soft, blurry left/right edges).
            readonly property real wantW: hasContent
                ? Math.max(win.idleW, 2 * Math.round((idleRow.implicitWidth + 2 * win.idlePadX) / 2))
                : win.idleW

            // Inter's digits are proportional ("1" is narrower than "0"), so a clock sized to
            // its text would nudge the whole capsule by a pixel or two on every minute change.
            // The time sits in a slot as wide as "00:00" instead.
            TextMetrics {
                id: clockMetrics
                font: timeText.font
                text: "00:00"
            }

            RowLayout {
                id: idleRow
                anchors.centerIn: parent
                layoutDirection: Qt.RightToLeft   // ring on the right of the time
                spacing: 8
                opacity: idle.hasContent ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 140 } }

                // progress ring (live activity): fills as a countdown runs down;
                // for the stopwatch it sweeps once around every 60 seconds
                Item {
                    id: progressRing
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: win.ringSize
                    Layout.preferredHeight: win.ringSize

                    readonly property bool active: win.timerRunning || win.stopwatchRunning
                    readonly property real stroke: 2.5
                    readonly property real progress: win.stopwatchRunning
                        ? (win.stopwatchElapsed % 60) / 60
                        : (win.timerInitial > 0 ? 1 - win.timerRemaining / win.timerInitial : 0)

                    // `shown` is what gets drawn; it glides forward between ticks and
                    // snaps on wrap-around, reset or a new run, so it never sweeps backwards.
                    property real shown: 0
                    onProgressChanged: {
                        sweep.stop()
                        if (active && win.ringSmooth && progress > shown) {
                            sweep.to = progress
                            sweep.start()
                        } else {
                            shown = progress
                        }
                    }
                    NumberAnimation {
                        id: sweep
                        target: progressRing
                        property: "shown"
                        duration: 1000
                        easing.type: Easing.Linear
                    }

                    opacity: active ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { NumberAnimation { duration: 200 } }

                    // Track and arc are vector curves in ONE Shape, so they share the same
                    // geometry and anti-aliasing. CurveRenderer (Qt 6.6+) draws exact curves
                    // at the screen's native resolution: no offscreen texture, no MSAA
                    // blur, crisp at any scale factor.
                    Shape {
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer

                        // faint full circle
                        ShapePath {
                            fillColor: "transparent"
                            strokeColor: Qt.alpha(Theme.fg, 0.14)
                            strokeWidth: progressRing.stroke
                            PathAngleArc {
                                centerX: progressRing.width / 2
                                centerY: progressRing.height / 2
                                radiusX: (progressRing.width - progressRing.stroke) / 2
                                radiusY: (progressRing.height - progressRing.stroke) / 2
                                startAngle: -90
                                sweepAngle: 360
                            }
                        }

                        // filling arc, starting at 12 o'clock and running clockwise
                        ShapePath {
                            fillColor: "transparent"
                            strokeColor: progressRing.shown > 0.005 ? Theme.accent : "transparent"
                            strokeWidth: progressRing.stroke
                            capStyle: ShapePath.RoundCap
                            PathAngleArc {
                                centerX: progressRing.width / 2
                                centerY: progressRing.height / 2
                                radiusX: (progressRing.width - progressRing.stroke) / 2
                                radiusY: (progressRing.height - progressRing.stroke) / 2
                                startAngle: -90
                                sweepAngle: Math.min(359.9, 360 * progressRing.shown)
                            }
                        }
                    }
                }

                Label {
                    id: timeText
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: Math.ceil(clockMetrics.advanceWidth)
                    horizontalAlignment: Text.AlignHCenter
                    text: Qt.formatDateTime(win.now, "HH:mm")
                    font.family: win.fontFamily
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    color: Theme.time
                }
            }
        }

        // ── volume / brightness OSD ──
        // The capsule itself is the slider: a soft fill grows from the left edge, the glyph sits
        // at the left and the value at the right. Nothing here waits on an animation before it
        // shows the new level: the content is there from the first frame of the grow, and the fill
        // follows the value almost directly (osdFillMs).
        Item {
            id: osdLayer
            anchors.fill: parent
            opacity: win.mode === "osd" ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: win.mode === "osd" ? 60 : 130 } }

            // What the fill draws. It only glides while the OSD is on screen, so a hidden OSD
            // snaps to the right level instead of replaying an old sweep.
            property real level: win.osdFrac
            Behavior on level {
                enabled: win.mode === "osd" && win.osdFillMs > 0
                NumberAnimation { duration: win.osdFillMs; easing.type: Easing.OutQuad }
            }

            // Fill: a full-width capsule cropped by a clipping box. The left end therefore matches
            // the island's rounded end exactly, and the right edge is a straight line.
            Item {
                height: parent.height
                width: parent.width * osdLayer.level
                clip: true
                Rectangle {
                    width: osdLayer.width
                    height: parent.height
                    radius: bg.radius
                    color: Qt.alpha(Theme.fg, win.osdMuted ? 0.07 : 0.30)
                    Behavior on color { ColorAnimation { duration: 120 } }
                }
            }

            Label {
                x: 14
                anchors.verticalCenter: parent.verticalCenter
                width: 18
                horizontalAlignment: Text.AlignHCenter
                text: win.osdKind === "brightness" ? "󰖨" : win.volGlyph
                color: win.osdMuted ? Theme.dim : Theme.fg
                font.family: Theme.iconFont
                font.pixelSize: win.osdKind === "brightness" ? 17 : 15
            }
            Label {
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                width: 36
                horizontalAlignment: Text.AlignRight
                text: win.osdMuted ? "muted" : Math.round(win.osdLevel * 100)
                color: win.osdMuted ? Theme.dim : Theme.fg
                font.family: win.fontFamily
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }
        }

        // ── notification ──
        // The island grows into the notification and shrinks back, like on the iPhone.
        // The content has a fixed width and is *revealed* by the growing capsule, so the
        // text never reflows mid-spring. Tap it or swipe up to dismiss.
        Item {
            id: notifLayer
            anchors.fill: parent

            readonly property bool showing: win.mode === "notif"

            // Staggered entrance: the capsule springs open first, then the content settles in.
            property real enter: showing ? 1 : 0
            Behavior on enter {
                SequentialAnimation {
                    PauseAnimation { duration: notifLayer.showing ? 110 : 0 }
                    NumberAnimation { duration: notifLayer.showing ? 340 : 130; easing.type: Easing.OutCubic }
                }
            }
            opacity: enter
            visible: enter > 0.01

            // ── latched copy of the current notification ──
            // It stays put while the island shrinks back, so the text never flashes empty
            // on the way out.
            property string appText: ""
            property string titleText: ""
            property string bodyText: ""
            property bool critical: false
            readonly property bool hasBody: bodyText !== ""
            readonly property string appLabel: appText.charAt(0).toUpperCase() + appText.slice(1)
            readonly property color tint: critical ? Theme.warn : Theme.accent
            // Badge icon, picked from the app name / title (same icon font as the rest of the
            // shell). To teach it a new app, add a line to iconFor() below.
            readonly property string icon: critical ? "" : iconFor(appText, titleText)

            // The island is sized from the text: badge + padding, or the text column + padding.
            readonly property real wantH: Math.max(46, textCol.height + 20)

            // effects driven by new notifications
            property real flash: 0      // accent ring that fades out after arrival
            property real pop: 1        // badge bounce when a notification replaces another
            property real pulse: 0      // slow breathing ring for critical notifications

            function clean(s) {
                // strip markup, decode the common entities, flatten newlines
                return String(s || "")
                    .replace(/<[^>]*>/g, "")
                    .replace(/&lt;/g, "<").replace(/&gt;/g, ">")
                    .replace(/&quot;/g, "\"").replace(/&#39;/g, "'")
                    .replace(/&amp;/g, "&")
                    .replace(/\s*\n\s*/g, " ")
                    .trim()
            }
            function iconFor(app, title) {
                const k = (app + " " + title).toLowerCase()
                if (/screenshot|screencast|screen capture/.test(k))                   return ""
                if (/discord|telegram|signal|slack|element|matrix|whatsapp|chat|message|sms/.test(k)) return ""
                if (/mail|thunderbird|geary|outlook/.test(k))                         return ""
                if (/spotify|music|mpd|rhythmbox|vlc|mpv|player/.test(k))             return ""
                if (/calendar|reminder|event/.test(k))                                return ""
                if (/battery|power|charg|upower/.test(k))                             return ""
                if (/wi-?fi|network|vpn/.test(k))                                     return ""
                if (/timer|alarm|stopwatch/.test(k))                                  return ""
                if (/firefox|chrom|brave|zen|browser/.test(k))                        return ""
                return ""
            }
            function latch() {
                if (!Notifs.active) return
                appText = clean(Notifs.appName)
                titleText = clean(Notifs.summary)
                bodyText = clean(Notifs.body)
                critical = Notifs.critical
            }
            function arrive(replaced) {
                flashAnim.restart()
                if (replaced && enter > 0.5) popAnim.restart()
            }
            Component.onCompleted: latch()

            Connections {
                target: Notifs
                ignoreUnknownSignals: true
                function onActiveChanged() {
                    if (!Notifs.active) return
                    notifLayer.latch()
                    notifLayer.arrive(false)
                }
                function onSummaryChanged() {
                    if (!Notifs.active) return
                    notifLayer.latch()
                    notifLayer.arrive(true)
                }
                function onBodyChanged() { notifLayer.latch() }
                function onAppNameChanged() { notifLayer.latch() }
                function onCriticalChanged() { notifLayer.latch() }
            }

            NumberAnimation { id: flashAnim; target: notifLayer; property: "flash"; from: 1; to: 0; duration: 900; easing.type: Easing.OutCubic }
            SequentialAnimation {
                id: popAnim
                NumberAnimation { target: notifLayer; property: "pop"; to: 1.14; duration: 110; easing.type: Easing.OutQuad }
                NumberAnimation { target: notifLayer; property: "pop"; to: 1; duration: 320; easing.type: Easing.OutBack }
            }
            SequentialAnimation on pulse {
                running: notifLayer.showing && notifLayer.critical
                loops: Animation.Infinite
                NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
                NumberAnimation { to: 0.15; duration: 900; easing.type: Easing.InOutSine }
            }

            // ── content (fixed width, centred: the capsule just reveals it) ──
            Item {
                id: notifContent
                anchors.horizontalCenter: parent.horizontalCenter
                width: win.notifW
                height: notifLayer.wantH

                // app badge: a small quiet tile with an icon picked for the app
                Rectangle {
                    id: badge
                    x: 13
                    anchors.verticalCenter: parent.verticalCenter
                    width: 32
                    height: 32
                    radius: 10
                    color: notifLayer.critical ? Qt.alpha(Theme.warn, 0.14) : Theme.surface
                    scale: (0.6 + 0.4 * notifLayer.enter) * notifLayer.pop

                    Label {
                        anchors.centerIn: parent
                        text: notifLayer.icon
                        color: notifLayer.tint
                        font.family: Theme.iconFont
                        font.pixelSize: 15
                    }
                }

                // text: title with the app name tucked at the right, then one line of body
                Column {
                    id: textCol
                    x: 56
                    y: (parent.height - height) / 2
                    width: win.notifW - 56 - 18
                    spacing: 1
                    transform: Translate { y: (1 - notifLayer.enter) * 6 }

                    Item {
                        width: parent.width
                        height: titleLabel.height

                        Label {
                            id: titleLabel
                            anchors.left: parent.left
                            width: parent.width - (appNameLabel.visible ? appNameLabel.width + 10 : 0)
                            text: notifLayer.titleText
                            color: notifLayer.critical ? Theme.warn : Theme.fg
                            font.family: win.fontFamily
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            maximumLineCount: 1
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                        }
                        Label {
                            id: appNameLabel
                            anchors.right: parent.right
                            anchors.verticalCenter: titleLabel.verticalCenter
                            visible: notifLayer.appText !== ""
                            width: Math.min(implicitWidth, 100)
                            text: notifLayer.appLabel
                            color: Qt.alpha(Theme.fg, 0.4)
                            font.family: win.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            maximumLineCount: 1
                            elide: Text.ElideRight
                        }
                    }
                    Label {
                        width: parent.width
                        visible: notifLayer.hasBody
                        text: notifLayer.bodyText
                        color: Qt.alpha(Theme.fg, 0.62)
                        font.family: win.fontFamily
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        wrapMode: win.notifBodyLines > 1 ? Text.WordWrap : Text.NoWrap
                        maximumLineCount: win.notifBodyLines
                        elide: Text.ElideRight
                    }
                }
            }

            // tap to dismiss, or swipe up like on the iPhone
            MouseArea {
                anchors.fill: parent
                enabled: notifLayer.showing
                cursorShape: Qt.PointingHandCursor
                property real pressY: 0
                property bool swiped: false
                onPressed: m => { pressY = m.y; swiped = false }
                onPositionChanged: m => {
                    if (pressed && !swiped && m.y - pressY < -14) { swiped = true; Notifs.dismiss() }
                }
                onClicked: if (!swiped) Notifs.dismiss()
            }
        }

        // ── expanded pages ──
        HomePage {
            id: homePage
            host: win
            shown: win.mode === "expanded" && win.page === "home"
            onNavigate: name => win.page = name
        }
        WeatherPage {
            id: weatherPage
            shown: win.mode === "expanded" && win.page === "weather"
            onBack: win.page = "home"
        }
        SystemPage {
            id: systemPage
            shown: win.mode === "expanded" && win.page === "system"
            onBack: win.page = "home"
        }
        CalendarPage {
            id: calendarPage
            shown: win.mode === "expanded" && win.page === "calendar"
            onBack: win.page = "home"
        }
        WifiPage {
            id: wifiPage
            shown: win.mode === "expanded" && win.page === "wifi"
            onBack: win.page = "home"
        }
        BluetoothPage {
            id: btPage
            shown: win.mode === "expanded" && win.page === "bluetooth"
            onBack: win.page = "home"
        }
        NotifPage {
            id: notifPage
            shown: win.mode === "expanded" && win.page === "notifs"
            onBack: win.page = "home"
        }
        PowerPage {
            id: powerPage
            shown: win.mode === "expanded" && win.page === "power"
            onBack: win.page = "home"
        }
        TimerPage {
            id: timerPage
            host: win
            shown: win.mode === "expanded" && win.page === "timer"
            onBack: win.page = "home"
        }
        NotesPage {
            id: notesPage
            host: win
            shown: win.mode === "expanded" && win.page === "notes"
            onBack: win.page = "home"
        }

        // ── finishing touches (always on top) ──
        // Hairline rim light: gives the black capsule an edge so it reads on dark wallpapers.
        Rectangle {
            id: rim
            anchors.fill: parent
            z: 100
            radius: bg.radius
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, win.mode === "expanded" ? 0.09
                                         : win.mode === "idle" && win.cutoutLook ? 0 : 0.06)
            Behavior on border.color { ColorAnimation { duration: 200 } }
        }
        // Accent ring that flashes when a notification arrives; critical ones keep breathing.
        Rectangle {
            id: ring
            anchors.fill: parent
            z: 101
            radius: bg.radius
            color: "transparent"
            border.width: 1.5
            border.color: notifLayer.critical ? Theme.warn : Theme.accent
            opacity: Math.max(notifLayer.flash * 0.85,
                              notifLayer.critical ? notifLayer.enter * notifLayer.pulse * 0.55 : 0)
            visible: opacity > 0.01
        }
    }

    // Invisible strip in the gap above the floating island. It keeps the "throw the
    // cursor at the top edge" gesture working even though the island no longer touches it.
    Item {
        id: edgeStrip
        x: island.x
        y: 0
        width: island.width
        height: win.topGap
        HoverHandler {
            onHoveredChanged: win.pointerOverIsland(hovered)
        }
    }

    // Input region: the island plus the edge strip above it. Everything else is click-through.
    Item {
        id: hitbox
        x: island.x
        y: 0
        width: island.width
        height: island.y + island.height
    }

}
