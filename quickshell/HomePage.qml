import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth

Page {
    id: root

    required property var host
    signal navigate(string name)

    wantW: 440
    wantH: col.implicitHeight + 40


    // ───────────── Wi-Fi and Bluetooth ─────────────
    readonly property bool wifiOn: Net.wifiOn
    readonly property string wifiStatus: !Net.wifiOn ? "Off"
                                       : Net.ssid !== "" ? Net.ssid
                                       : "Not Connected"

    readonly property var btAdapter: Bluetooth.defaultAdapter
    readonly property bool btOn: !!btAdapter && btAdapter.enabled
    // Counts connected devices in one pass and keeps only the first name, since that is
    // all the tile shows. No intermediate array, and only that one name is tracked.
    readonly property string btStatus: {
        if (!btAdapter) return "Unavailable"
        if (!btAdapter.enabled) return "Off"
        const l = btAdapter.devices.values
        let first = "", n = 0
        for (let i = 0; i < l.length; i++) {
            if (!l[i].connected) continue
            if (n === 0) first = l[i].name
            n++
        }
        return n === 0 ? "On" : n === 1 ? first : first + " +" + (n - 1)
    }

    // ───────────── system ─────────────
    // Fractions are rounded to a whole percent. A steady reading then changes nothing,
    // so the bars only move (and the page only repaints) when the number really moves.
    readonly property real memFrac: SysInfo.memTotal > 0 ? Math.round(Math.min(1, Math.max(0, SysInfo.memUsed / SysInfo.memTotal)) * 100) / 100 : 0
    readonly property real cpuFrac: SysInfo.cpuReady ? Math.round(Math.min(1, Math.max(0, SysInfo.cpu)) * 100) / 100 : 0
    readonly property string memAmountText: SysInfo.memTotal > 0 ? (SysInfo.memUsed / 1048576).toFixed(1) + " / 16 GB" : ""
    readonly property string cpuTemp: SysInfo.cpuTemp > 0 ? SysInfo.fmtTemp(SysInfo.cpuTemp) : ""

    // ───────────── timer, notes ─────────────
    readonly property bool hasNote: notePreview !== ""
    readonly property bool swPaused: host.stopwatchStarted && !host.stopwatchRunning
    readonly property bool cdPaused: !host.stopwatchStarted && host.timerRemaining > 0 && !host.timerRunning && !host.timerFinished
    readonly property string timerText: host.stopwatchStarted ? formatDuration(host.stopwatchElapsed)
                                      : host.timerFinished ? "Time’s up"
                                      : host.timerRemaining > 0 ? formatDuration(host.timerRemaining)
                                      : ""
    readonly property string timerStatus: timerText === "" ? "Not running"
                                        : (swPaused || cdPaused) ? "Paused " + timerText
                                        : timerText
    // Only the start of the note is looked at, so a long note costs nothing here.
    readonly property string notePreview: (host.notesText || "").substring(0, 300).replace(/\s+/g, " ").trim().substring(0, 60)

    function formatDuration(totalSeconds) {
        const s = Math.max(0, Math.floor(totalSeconds))
        const h = Math.floor(s / 3600)
        const m = Math.floor((s % 3600) / 60)
        const r = s % 60
        const mm = (m < 10 ? "0" : "") + m
        const ss = (r < 10 ? "0" : "") + r
        return h > 0 ? h + ":" + mm + ":" + ss : mm + ":" + ss
    }

    // Memory and CPU bars: light normally, orange under medium load, red under heavy load.
    // Hard steps by value (no blending); the bar itself fades over a moment when it
    // crosses a step so the change doesn't pop.
    function loadColor(v) {
        if (v >= 0.80) return Theme.warn
        if (v >= 0.50) return "#ff9f0a"
        return Qt.alpha(Theme.fg, 0.85)
    }

    // ───────────── notifications ─────────────
    // Everything that touches Notifs is in this block. The names are the likeliest ones
    // and every call is guarded, so a wrong name does nothing instead of throwing.
    readonly property var notifModel: Notifs.history

    // Inside a ListView delegate, `model` is either the notification itself
    // (array / object model: model.modelData) or a row of roles (ListModel).
    function notifOf(m) { return m.modelData !== undefined ? m.modelData : m }

    // Close one notification. Tried in order, first that applies wins:
    //   1. the notification object closes itself (n.dismiss())
    //   2. history is a ListModel      -> remove the row
    //   3. history is a plain array    -> write back the array without it
    //   4. Notifs has a helper         -> dismiss(id) / remove(id) / close(id)
    function dismissNotif(n, i) {
        const h = Notifs.history
        try {
            if (n && typeof n.dismiss === "function") { n.dismiss(); return }
            if (h && typeof h.remove === "function") { h.remove(i); return }
            if (Array.isArray(h)) { Notifs.history = h.filter((x, k) => k !== i); return }
        } catch (e) {}
        for (const f of ["dismiss", "remove", "close"]) {
            if (typeof Notifs[f] === "function") { Notifs[f](n && n.id !== undefined ? n.id : i); return }
        }
        console.warn("HomePage: could not dismiss a notification (see dismissNotif)")
    }

    function clearNotifs() {
        if (typeof Notifs.clearAll === "function") { Notifs.clearAll(); return }
        if (typeof Notifs.clear === "function") { Notifs.clear(); return }
        const h = Notifs.history
        try {
            if (h && typeof h.clear === "function") h.clear()
            else if (Array.isArray(h)) Notifs.history = []
        } catch (e) {}
    }

    // ───────────── building blocks ─────────────

    // The one background every tile, bar and row is built on, so rest / hover / pressed
    // look the same everywhere and only one colour animation is declared per surface.
    // `rest: 0` gives a row that only shows a fill on hover.
    component HoverSurface: Rectangle {
        property bool hovered: false
        property bool pressed: false
        property real rest: 0.05

        antialiasing: true
        color: Qt.rgba(1, 1, 1, rest + (pressed ? 0.15 : hovered ? 0.08 : 0))
        Behavior on color { ColorAnimation { duration: 120 } }
    }

    // Pill tile: round icon on the left, title and status beside it.
    // `powered` makes the icon circle green (Wi-Fi and Bluetooth); otherwise it stays gray.
    component Pill: Item {
        id: p
        property string glyph
        property int glyphSize: 20
        property string title
        property string status
        property bool powered: false
        property color onColor: "#7ee0a4"
        signal clicked()

        readonly property color iconColor: powered ? "#0d1511" : Qt.alpha(Theme.fg, 0.85)

        implicitHeight: 56

        HoverSurface {
            anchors.fill: parent
            radius: height / 2
            rest: p.powered ? 0.075 : 0.05
            hovered: pma.containsMouse
            pressed: pma.pressed
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 6
            anchors.rightMargin: 20
            spacing: 12

            Rectangle {
                Layout.preferredWidth: 44
                Layout.preferredHeight: 44
                Layout.alignment: Qt.AlignVCenter
                radius: 22
                antialiasing: true
                color: p.powered ? (pma.containsMouse ? Qt.lighter(p.onColor, 1.1) : p.onColor)
                                 : Qt.rgba(1, 1, 1, pma.containsMouse ? 0.16 : 0.09)
                Behavior on color { ColorAnimation { duration: 120 } }

                Text {
                    anchors.centerIn: parent
                    text: p.glyph
                    font.family: Theme.iconFont
                    font.pixelSize: p.glyphSize
                    color: p.iconColor
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 2
                Label {
                    Layout.fillWidth: true
                    text: p.title
                    color: Theme.fg
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    maximumLineCount: 1
                    elide: Text.ElideRight
                }
                Label {
                    Layout.fillWidth: true
                    text: p.status
                    color: Theme.dim
                    font.pixelSize: 11
                    maximumLineCount: 1
                    elide: Text.ElideRight
                }
            }
        }

        MouseArea {
            id: pma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: p.clicked()
        }
    }

    // Full-width bar row: label and note on the left, live percentage and a small chevron
    // on the right, a thin rounded bar underneath.
    //
    // Motion: `shown` follows `frac` with a SmoothedAnimation, which keeps its velocity
    // when a new sample arrives mid-glide (a plain NumberAnimation restarts from rest on
    // every sample, which is what makes a polled bar look steppy). The percentage is
    // computed from `shown`, so the number and the bar always move together.
    component UsageBar: Item {
        id: ub
        property string label
        property string note
        property bool ready: true
        property real frac: 0
        property color fillColor: Qt.alpha(Theme.fg, 0.85)
        readonly property bool elevated: frac >= 0.5
        signal clicked()

        property real shown: frac
        Behavior on shown { enabled: ub.visible; SmoothedAnimation { velocity: -1; duration: 900 } }
        Behavior on fillColor { ColorAnimation { duration: 250 } }

        implicitHeight: lay.implicitHeight + 26

        HoverSurface {
            anchors.fill: parent
            radius: 20
            hovered: uma.containsMouse
            pressed: uma.pressed
        }

        ColumnLayout {
            id: lay
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 14
            anchors.topMargin: 12
            anchors.bottomMargin: 14
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 18
                spacing: 8

                Label {
                    text: ub.label
                    color: Theme.fg
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                Label {
                    visible: ub.note !== ""
                    text: ub.note
                    color: Theme.dim
                    font.pixelSize: 12
                }
                Item { Layout.fillWidth: true }
                Label {
                    Layout.minimumWidth: 34         // "9%" and "100%" take the same room, so nothing shifts
                    horizontalAlignment: Text.AlignRight
                    text: ub.ready ? Math.round(ub.shown * 100) + "%" : "–"
                    color: ub.elevated ? ub.fillColor : Theme.fg
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    Behavior on color { ColorAnimation { duration: 250 } }
                }
                Text {
                    Layout.alignment: Qt.AlignVCenter
                    text: ""
                    font.family: Theme.iconFont
                    font.pixelSize: 12
                    color: uma.containsMouse ? Theme.fg : Theme.dim
                    Behavior on color { ColorAnimation { duration: 120 } }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 6
                radius: 3
                color: Qt.rgba(0, 0, 0, 0.30)
                antialiasing: true

                Rectangle {
                    width: parent.width * ub.shown
                    height: parent.height
                    radius: height / 2
                    color: ub.fillColor
                    antialiasing: true
                }
            }
        }

        MouseArea {
            id: uma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: ub.clicked()
        }
    }

    // Copy of Battery.qml: thin outline, small nub, inset level.
    // White on battery, green while charging (with a bolt), red at 20% or below. No animation.
    // The bolt is a glyph from the icon font rather than a drawn shape, so the page needs
    // no Shapes module or curve-renderer shaders.
    component BatteryIcon: Item {
        id: bat
        property real unit: 0.983       // overall size multiplier (was 0.9; +1px in height)

        readonly property int pct: Bat.pct
        readonly property bool charging: Bat.charging

        property color normalColor: Theme.fg
        property color chargingColor: Theme.battery
        property color lowColor: "#ff453a"
        readonly property int lowThreshold: 20
        readonly property bool low: !charging && pct <= lowThreshold
        readonly property color tint: charging ? chargingColor : (low ? lowColor : normalColor)
        readonly property color outlineColor: Qt.alpha(Theme.fg, 0.4)

        visible: Bat.present
        implicitWidth: 25 * unit
        implicitHeight: 12 * unit

        Rectangle {
            width: 22.5 * bat.unit
            height: 12 * bat.unit
            radius: 3.4 * bat.unit
            color: "transparent"
            border.width: 1
            border.color: bat.outlineColor
            antialiasing: true

            // battery level, inset from the outline
            Rectangle {
                x: 2 * bat.unit
                y: 2 * bat.unit
                height: parent.height - 4 * bat.unit
                width: Math.max(3 * bat.unit, (parent.width - 4 * bat.unit) * Math.min(1, bat.pct / 100))
                radius: 1.7 * bat.unit
                color: bat.tint
                antialiasing: true
            }

            // charging bolt, centred, with a thin dark outline so it reads over both the
            // level and the empty part
            Text {
                anchors.centerIn: parent
                visible: bat.charging
                text: ""
                font.family: Theme.iconFont
                font.pixelSize: Math.round(9 * bat.unit)
                color: Theme.fg
                style: Text.Outline
                styleColor: Theme.bg
            }
        }

        // nub
        Rectangle {
            x: 23.3 * bat.unit
            y: 3.8 * bat.unit
            width: 1.7 * bat.unit
            height: 4.4 * bat.unit
            radius: 0.85 * bat.unit
            color: bat.outlineColor
            antialiasing: true
        }
    }

    // Flat icon button, background only on hover.
    component HomeIcon: Item {
        id: ic
        property string glyph
        property int size: 14
        property color tint: Theme.dim
        signal clicked()

        implicitWidth: 32
        implicitHeight: 32

        HoverSurface {
            anchors.fill: parent
            radius: 16
            rest: 0
            hovered: ima.containsMouse
            pressed: ima.pressed
        }
        Text {
            anchors.centerIn: parent
            text: ic.glyph
            font.family: Theme.iconFont
            font.pixelSize: ic.size
            color: ima.containsMouse ? Theme.fg : ic.tint
            Behavior on color { ColorAnimation { duration: 120 } }
        }
        MouseArea {
            id: ima
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: ic.clicked()
        }
    }

    // One notification: initial-letter avatar, title, one line of body and a × on hover.
    // The whole row is the click target: a single click anywhere on it dismisses it.
    // (One MouseArea for the row; the × is only a visual cue that lights up near the right.)
    component NotifRow: Item {
        id: nr
        property string app
        property string title
        property string body
        signal dismissed()

        readonly property bool overClose: nma.containsMouse && nma.mouseX > nr.width - 44

        implicitHeight: 52

        HoverSurface {
            anchors.fill: parent
            radius: 12
            rest: 0
            hovered: nma.containsMouse
            pressed: nma.pressed
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 9
            anchors.rightMargin: 10
            spacing: 10

            Rectangle {
                Layout.preferredWidth: 34
                Layout.preferredHeight: 34
                Layout.alignment: Qt.AlignVCenter
                radius: 17
                antialiasing: true
                color: Qt.rgba(1, 1, 1, 0.08)

                Label {
                    anchors.centerIn: parent
                    visible: nr.app !== ""
                    text: nr.app.charAt(0).toUpperCase()
                    color: Theme.fg
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                }
                Text {
                    anchors.centerIn: parent
                    visible: nr.app === ""
                    text: ""
                    font.family: Theme.iconFont
                    font.pixelSize: 14
                    color: Theme.dim
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 1
                Label {
                    Layout.fillWidth: true
                    text: nr.title
                    color: Theme.fg
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    maximumLineCount: 1
                    elide: Text.ElideRight
                }
                Label {
                    Layout.fillWidth: true
                    visible: nr.body !== ""
                    text: nr.body
                    color: Theme.dim
                    font.pixelSize: 11
                    maximumLineCount: 1
                    elide: Text.ElideRight
                }
            }

            // × (visual cue only)
            Rectangle {
                Layout.preferredWidth: 22
                Layout.preferredHeight: 22
                Layout.alignment: Qt.AlignVCenter
                radius: 11
                antialiasing: true
                opacity: nma.containsMouse ? 1 : 0
                color: Qt.rgba(1, 1, 1, nr.overClose ? 0.20 : 0.09)
                Behavior on opacity { NumberAnimation { duration: 100 } }
                Behavior on color { ColorAnimation { duration: 100 } }
                Text {
                    anchors.centerIn: parent
                    text: ""
                    font.family: Theme.iconFont
                    font.pixelSize: 10
                    color: Theme.fg
                }
            }
        }

        MouseArea {
            id: nma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: nr.dismissed()
        }
    }

    // ───────────── layout ─────────────
    ColumnLayout {
        id: col
        anchors.horizontalCenter: parent.horizontalCenter
        y: 20
        width: root.wantW - 40
        spacing: 8

        // ── header: time and weather on the left; battery and power on the right ──
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 32      // fixed, so the panel height never depends on font metrics
            Layout.leftMargin: 4
            Layout.bottomMargin: 6
            spacing: 8

            Item {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: timeLabel.implicitWidth
                implicitHeight: timeLabel.implicitHeight

                Label {
                    id: timeLabel
                    text: Qt.formatDateTime(root.host.now, "HH:mm")
                    font.family: "SF Pro Display"
                    font.pixelSize: 24
                    font.weight: Font.DemiBold
                    font.letterSpacing: -0.5
                    color: Theme.fg
                    opacity: tma.containsMouse ? 0.75 : 1
                    Behavior on opacity { NumberAnimation { duration: 120 } }
                }
                MouseArea {
                    id: tma
                    anchors.fill: parent
                    anchors.margins: -4
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.navigate("calendar")
                }
            }

            // weather
            Item {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: wxRow.implicitWidth + 20
                implicitHeight: 32

                HoverSurface {
                    anchors.fill: parent
                    radius: 16
                    rest: 0
                    hovered: wxma.containsMouse
                    pressed: wxma.pressed
                }
                RowLayout {
                    id: wxRow
                    anchors.centerIn: parent
                    spacing: 6
                    Label {
                        visible: Weather.ready
                        text: Weather.ready ? Weather.glyph(Weather.cur.code, Weather.night) : ""
                        font.family: Theme.iconFont
                        font.pixelSize: 15
                        color: Theme.fg
                    }
                    Label {
                        text: Weather.ready ? String(Weather.cur.temp) + "°"
                            : Weather.failed ? "Offline" : "Loading…"
                        font.pixelSize: 14
                        font.weight: Font.Medium
                        color: Weather.ready ? Theme.fg : Theme.dim
                    }
                }
                MouseArea {
                    id: wxma
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.navigate("weather")
                }
            }

            Item { Layout.fillWidth: true }

            // battery: percentage and the icon from Battery.qml
            RowLayout {
                visible: Bat.present
                Layout.alignment: Qt.AlignVCenter
                Layout.rightMargin: 2
                spacing: 6
                Label {
                    text: String(Bat.pct) + "%"
                    color: Theme.fg
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                BatteryIcon { Layout.alignment: Qt.AlignVCenter }
            }

            HomeIcon {
                Layout.alignment: Qt.AlignVCenter
                glyph: ""
                onClicked: root.navigate("power")
            }
        }

        // ── tiles: connectivity on the left, tools on the right ──
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            rowSpacing: 8
            columnSpacing: 8

            Pill {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                glyph: "󰤨"       // Material Design "wifi" (U+F0928)
                title: "Wi-Fi"
                status: root.wifiStatus
                powered: root.wifiOn
                onClicked: root.navigate("wifi")
            }
            Pill {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                glyph: root.host.stopwatchStarted ? "" : ""
                title: "Timer"
                status: root.timerStatus
                onClicked: root.navigate("timer")
            }
            Pill {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                glyph: "󰂯"       // Material Design "bluetooth" (U+F00AF), same family as the Wi-Fi glyph
                glyphSize: 22
                title: "Bluetooth"
                status: root.btStatus
                powered: root.btOn
                onClicked: root.navigate("bluetooth")
            }
            Pill {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                glyph: ""
                title: "Notes"
                status: root.hasNote ? root.notePreview : "No notes"
                onClicked: root.navigate("notes")
            }
        }

        // ── usage bars ──
        UsageBar {
            Layout.fillWidth: true
            label: "Memory"
            note: root.memAmountText
            ready: SysInfo.memTotal > 0
            frac: root.memFrac
            fillColor: root.loadColor(root.memFrac)
            onClicked: root.navigate("system")
        }
        UsageBar {
            Layout.fillWidth: true
            label: "Processor"
            note: root.cpuTemp
            ready: SysInfo.cpuReady
            frac: root.cpuFrac
            fillColor: root.loadColor(root.cpuFrac)
            onClicked: Quickshell.execDetached(["alacritty", "-e", "btop"])
        }

        // ── notifications ──
        // Fixed height, so a new notification never resizes the panel; extra rows scroll
        // inside the card, and the top of the third row peeks out to show there is more.
        // Empty state is the "All caught up" card.
        Rectangle {
            id: nCard
            Layout.fillWidth: true
            Layout.preferredHeight: 176
            radius: 20
            antialiasing: true
            color: Qt.rgba(1, 1, 1, 0.05)

            readonly property bool empty: nList.count === 0

            // header, only while there is something to show
            RowLayout {
                visible: !nCard.empty
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.topMargin: 10
                anchors.leftMargin: 16
                anchors.rightMargin: 10
                height: 24
                spacing: 8

                Label {
                    text: "Notifications"
                    color: Theme.fg
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                Label {
                    text: String(nList.count)
                    color: Theme.dim
                    font.pixelSize: 11
                }
                Item { Layout.fillWidth: true }
                Item {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: clearLabel.implicitWidth + 20
                    implicitHeight: 24

                    HoverSurface {
                        anchors.fill: parent
                        radius: 12
                        rest: 0.06
                        hovered: cma.containsMouse
                        pressed: cma.pressed
                    }
                    Label {
                        id: clearLabel
                        anchors.centerIn: parent
                        text: "Clear"
                        color: cma.containsMouse ? Theme.fg : Theme.dim
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }
                    MouseArea {
                        id: cma
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.clearNotifs()
                    }
                }
            }

            ListView {
                id: nList
                anchors.fill: parent
                anchors.topMargin: 44
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.bottomMargin: 6
                clip: true
                spacing: 4
                boundsBehavior: Flickable.StopAtBounds
                reuseItems: true        // recycle delegates instead of destroying and recreating them
                cacheBuffer: 0          // the card is small; don't pre-build rows outside it
                model: root.notifModel

                delegate: NotifRow {
                    readonly property var n: root.notifOf(model)
                    width: ListView.view.width
                    app: n.appName || n.app || ""
                    title: n.summary || n.title || n.appName || ""
                    body: n.body || ""
                    onDismissed: root.dismissNotif(n, index)
                }
            }

            // empty state
            ColumnLayout {
                visible: nCard.empty
                anchors.centerIn: parent
                spacing: 8

                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 40
                    Layout.preferredHeight: 40
                    radius: 20
                    antialiasing: true
                    color: Qt.rgba(1, 1, 1, 0.07)
                    Text {
                        anchors.centerIn: parent
                        text: ""
                        font.family: Theme.iconFont
                        font.pixelSize: 16
                        color: Theme.dim
                    }
                }
                Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: "All caught up"
                    color: Theme.dim
                    font.pixelSize: 13
                    font.weight: Font.Medium
                }
            }
        }
    }
}
