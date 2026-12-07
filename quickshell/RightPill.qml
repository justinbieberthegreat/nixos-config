import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Services.Mpris

// Right pill: battery, weather and music. Swipe over it to move between them
// (two fingers, scrolling or dragging all work). It stays on whichever page you
// land on until you swipe to another one.
//
// shell.qml:
//     Variants { model: Quickshell.screens; delegate: RightPill {} }
PanelWindow {
    id: win

    required property var modelData
    screen: modelData

    // ───────────── knobs ─────────────
    readonly property real topGap: 8.5          // same as Island.qml and LeftPill.qml
    readonly property real pillH: 32
    readonly property real edgeGap: 10          // pill → screen's right edge
    readonly property real padX: 11
    readonly property real swipeStep: 60        // scroll travel per page (a mouse notch is 120)
    readonly property bool reverseSwipe: false  // true if swiping feels backwards
    readonly property int lowAt: 20             // battery % that turns red
    readonly property color chargeColor: "#32d74b"
    readonly property color lowColor: "#ff453a"
    readonly property real latitude: 41.72      // weather location (Tbilisi)
    readonly property real longitude: 44.78

    anchors { top: true; right: true }
    margins.right: edgeGap
    implicitWidth: 380
    implicitHeight: Math.ceil(topGap + pillH) + 1
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore         // the island already reserves the top strip
    mask: Region { item: hitbox }               // everything else is click-through
    WlrLayershell.namespace: "island-right"

    // ───────────── pages: 0 battery, 1 weather, 2 music ─────────────
    property int target: 0                      // +1 per swipe forward, -1 per swipe back
    readonly property int page: ((target % 3) + 3) % 3
    property real pos: target                   // eases after `target`; drives every page
    Behavior on pos { NumberAnimation { id: slide; duration: 300; easing.type: Easing.OutCubic } }

    function go(dir) {
        target += dir
        if (page === 1 && Date.now() - fetchedAt > 900000) fetchWeather()   // e.g. after sleep
    }
    // where page i sits: 0 = in view, ±1 = waiting on either side (it wraps around)
    function offset(i) { return ((((i - pos) % 3) + 4.5) % 3) - 1.5 }
    function fade(off) { return Math.max(0, 1 - Math.abs(off) * 1.8) }

    // ───────────── battery ─────────────
    // Read straight from the kernel (re-checked every 5 s), so no UPower service is needed.
    readonly property var batteryNames: ["BAT0", "BAT1", "BAT2", "BATT"]
    property int batteryIndex: 0                // the first name that exists wins
    readonly property string batteryDir: "/sys/class/power_supply/" + batteryNames[batteryIndex] + "/"
    property int percent: -1                    // -1 = not read yet
    property bool charging: false
    readonly property bool known: percent >= 0
    readonly property bool low: known && !charging && percent <= lowAt

    function nextBattery() {
        if (batteryIndex < batteryNames.length - 1) batteryIndex++
        else console.warn("RightPill: no battery found in /sys/class/power_supply")
    }

    FileView {
        id: capacityFile
        path: win.batteryDir + "capacity"
        printErrors: false
        onLoaded: {
            const n = parseInt(text())
            if (!isNaN(n)) win.percent = Math.min(100, n)
        }
        // deferred: changing the path from inside this signal would drop the new read
        onLoadFailed: if (!win.known) Qt.callLater(win.nextBattery)
    }
    FileView {
        id: statusFile
        path: win.batteryDir + "status"
        printErrors: false
        onLoaded: {
            const state = text().trim()
            win.charging = state === "Charging" || state === "Full"
        }
    }
    Timer {
        interval: 5000
        running: true
        repeat: true
        onTriggered: { capacityFile.reload(); statusFile.reload() }
    }

    // ───────────── weather (Open-Meteo, no key, every 15 min) ─────────────
    property var weather: null                  // { temp, hi, lo, icon, text }
    property double fetchedAt: 0

    function describe(code, day) {
        if (code <= 1) return { icon: day ? "sun" : "moon", text: code === 0 ? "Clear" : "Mostly clear" }
        if (code === 2) return { icon: day ? "partly" : "cloud", text: "Partly cloudy" }
        if (code === 3) return { icon: "cloud", text: "Cloudy" }
        if (code <= 48) return { icon: "fog", text: "Fog" }
        if (code <= 57) return { icon: "rain", text: "Drizzle" }
        if (code <= 67) return { icon: "rain", text: "Rain" }
        if (code <= 77) return { icon: "snow", text: "Snow" }
        if (code <= 82) return { icon: "rain", text: "Showers" }
        if (code <= 86) return { icon: "snow", text: "Snow showers" }
        return { icon: "storm", text: "Storm" }
    }

    function readWeather(body) {
        try {
            const j = JSON.parse(body)
            const d = describe(j.current.weather_code, j.current.is_day === 1)
            weather = {
                temp: Math.round(j.current.temperature_2m),
                hi: Math.round(j.daily.temperature_2m_max[0]),
                lo: Math.round(j.daily.temperature_2m_min[0]),
                icon: d.icon, text: d.text
            }
            fetchedAt = Date.now()
        } catch (e) { console.warn("RightPill: unreadable weather reply:", e) }
    }

    function fetchWeather() {
        const request = new XMLHttpRequest()
        request.onreadystatechange = () => {
            if (request.readyState === XMLHttpRequest.DONE && request.status === 200)
                win.readWeather(request.responseText)
        }
        request.open("GET", "https://api.open-meteo.com/v1/forecast?latitude=" + latitude
            + "&longitude=" + longitude + "&current=temperature_2m,weather_code,is_day"
            + "&daily=temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=1")
        request.send()
    }

    Timer {
        interval: win.weather ? 900000 : 60000      // retry each minute until the first reply
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: win.fetchWeather()
    }

    // ───────────── music ─────────────
    // whatever is playing; otherwise stay with the one you just paused
    readonly property var players: Mpris.players.values
    readonly property var playing: players.find(p => p.isPlaying) || null
    property var lastPlayed: null
    onPlayingChanged: if (playing) lastPlayed = playing
    Component.onCompleted: lastPlayed = playing
    readonly property var player: playing
        || (players.indexOf(lastPlayed) >= 0 ? lastPlayed : players.find(p => p.trackTitle) || null)

    // ───────────── input ─────────────
    // While the pointer is over it, the touch area never shrinks, so you can keep
    // swiping even when the next page is narrower.
    property real reach: 0

    Item {
        id: hitbox
        anchors.right: parent.right
        width: Math.max(pill.width, win.reach)
        height: win.topGap + win.pillH              // includes the gap up to the screen edge

        HoverHandler {
            id: hover
            onHoveredChanged: win.reach = hovered ? pill.width : 0
        }

        MouseArea {
            id: swipe
            anchors.fill: parent
            property real travel: 0
            property bool used: false               // one page per swipe
            property real startX: 0

            onWheel: e => {
                const a = e.angleDelta
                const d = Math.abs(a.x) > Math.abs(a.y) ? a.x : a.y
                quiet.restart()
                if (used) return
                travel += d
                if (Math.abs(travel) < win.swipeStep) return
                used = true
                win.go((travel < 0) !== win.reverseSwipe ? 1 : -1)
            }
            onPressed: e => { startX = e.x; used = false }
            onPositionChanged: e => {
                if (!pressed || used || Math.abs(e.x - startX) < 24) return
                used = true
                win.go(e.x < startX ? 1 : -1)
            }
            onReleased: used = false
        }
        // a swipe ends when the scroll events stop
        Timer { id: quiet; interval: 180; onTriggered: { swipe.travel = 0; swipe.used = false } }

        // ───────────── the pill ─────────────
        Rectangle {
            id: pill
            anchors.right: parent.right
            y: win.topGap
            height: win.pillH
            radius: height / 2
            color: "#000000"
            width: 2 * Math.round((win.page === 0 ? batteryPage.width + 2 * win.padX
                                 : win.page === 1 ? weatherPage.width + 2 * (win.padX + 2)
                                 : musicPage.width + 6 + (win.padX + 2)) / 2)
            Behavior on width { NumberAnimation { id: grow; duration: 300; easing.type: Easing.OutCubic } }
            onWidthChanged: if (hover.hovered) win.reach = Math.max(win.reach, width)

            Item {
                id: pages
                anchors.fill: parent
                anchors.leftMargin: 4
                anchors.rightMargin: 4
                clip: slide.running || grow.running

                // ── battery ──
                Row {
                    id: batteryPage
                    readonly property real off: win.offset(0)
                    x: (pages.width - width) / 2 + off * 36
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 7
                    opacity: win.fade(off)
                    visible: opacity > 0

                    Item {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 25
                        height: 12
                        Rectangle {
                            width: 22; height: 12; radius: 3.5
                            color: "transparent"
                            border.width: 1
                            border.color: Qt.alpha(Theme.fg, 0.45)
                        }
                        Rectangle {
                            x: 2; y: 2; height: 8; radius: 2
                            width: win.known ? Math.max(3, 18 * win.percent / 100) : 0
                            color: win.charging ? win.chargeColor : win.low ? win.lowColor : Theme.fg
                        }
                        Rectangle { x: 23; y: 4; width: 2; height: 4; radius: 1; color: Qt.alpha(Theme.fg, 0.45) }
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.known ? win.percent + "%" : "–"
                        color: win.low ? "#ff6961" : Theme.time
                        font.family: Theme.font
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                    }
                }

                // ── weather ──
                Row {
                    id: weatherPage
                    readonly property real off: win.offset(1)
                    x: (pages.width - width) / 2 + off * 36
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    opacity: win.fade(off)
                    visible: opacity > 0

                    Shape {
                        id: sky
                        anchors.verticalCenter: parent.verticalCenter
                        width: 20
                        height: 18
                        preferredRendererType: Shape.CurveRenderer
                        readonly property string kind: win.weather ? win.weather.icon : "cloud"
                        readonly property bool wet: kind === "rain" || kind === "snow" || kind === "fog" || kind === "storm"

                        ShapePath {     // sun or moon
                            strokeColor: "transparent"
                            fillColor: sky.kind === "moon" ? Theme.time : "#ffd60a"
                            PathSvg {
                                path: sky.kind === "sun" ? "M6 9a4 4 0 1 0 8 0a4 4 0 1 0-8 0z"
                                    : sky.kind === "partly" ? "M10 6a3.8 3.8 0 1 0 7.6 0a3.8 3.8 0 1 0-7.6 0z"
                                    : sky.kind === "moon" ? "M11 2a7 7 0 1 0 6 10.5A6 6 0 0 1 11 2z" : ""
                            }
                        }
                        ShapePath {     // sun rays
                            strokeColor: "#ffd60a"; strokeWidth: 1.6; fillColor: "transparent"
                            capStyle: ShapePath.RoundCap
                            PathSvg {
                                path: sky.kind === "sun" ? "M10 1v1.5M10 15.5V17M2 9h1.5M16.5 9H18M4.3 3.3l1.1 1.1M14.6 13.6l1.1 1.1M15.7 3.3l-1.1 1.1M5.4 13.6l-1.1 1.1" : ""
                            }
                        }
                        ShapePath {     // cloud; the black edge separates it from the sun
                            fillColor: Theme.time; strokeColor: "#000000"; strokeWidth: 1
                            PathSvg {
                                path: sky.kind === "cloud" ? "M5 15h10.5a4 4 0 0 0 .4-7.95A5.5 5.5 0 0 0 5.4 6.2A4.4 4.4 0 0 0 5 15z"
                                    : sky.kind === "partly" ? "M4.5 16h8.5a3.5 3.5 0 0 0 .3-6.95A4.8 4.8 0 0 0 4.6 8.4A3.8 3.8 0 0 0 4.5 16z"
                                    : sky.wet ? "M5 12h10.5a4 4 0 0 0 .4-7.95A5.5 5.5 0 0 0 5.4 3.2A4.4 4.4 0 0 0 5 12z" : ""
                            }
                        }
                        ShapePath {     // rain, snow, fog
                            strokeColor: sky.kind === "rain" ? "#71a4e5" : Theme.time
                            strokeWidth: sky.kind === "snow" ? 2.4 : 1.6
                            fillColor: "transparent"
                            capStyle: ShapePath.RoundCap
                            PathSvg {
                                path: sky.kind === "rain" ? "M6.5 14l-1 2.5M11 14l-1 2.5M15.5 14l-1 2.5"
                                    : sky.kind === "snow" ? "M6 14.5v.1M10.5 16.5v.1M15 14.5v.1"
                                    : sky.kind === "fog" ? "M4 14.5h12M6 17h8" : ""
                            }
                        }
                        ShapePath {     // storm
                            strokeColor: "transparent"; fillColor: "#ffd60a"
                            PathSvg { path: sky.kind === "storm" ? "M11 10l-3.5 4.5H10l-1 3.5 4.5-5H11l1.5-3z" : "" }
                        }
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.weather ? win.weather.temp + "°" : "No weather yet"
                        color: Theme.time
                        font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: win.weather !== null
                        text: win.weather ? win.weather.text : ""
                        color: Qt.alpha(Theme.fg, 0.55)
                        font.family: Theme.font; font.pixelSize: 14; font.weight: Font.Medium
                    }
                }

                // ── music ──
                Row {
                    id: musicPage
                    readonly property real off: win.offset(2)
                    // less padding on the cover's side
                    x: (pages.width - width) / 2 - (win.padX + 2 - 6) / 2 + off * 36
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 9
                    opacity: win.fade(off)
                    visible: opacity > 0
                    enabled: win.page === 2

                    ClippingRectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 20
                        height: 20
                        radius: 6
                        color: "#2c2c2e"

                        Shape {         // note, shown when there is no cover art
                            anchors.centerIn: parent
                            width: 10; height: 12
                            visible: cover.status !== Image.Ready
                            preferredRendererType: Shape.CurveRenderer
                            ShapePath {
                                strokeColor: "transparent"; fillColor: Qt.alpha(Theme.fg, 0.65)
                                PathSvg { path: "M3 1.8L10 0v8.8a2 1.8 0 1 1-1.4-1.7V2.9L4.4 4v6.5A2 1.8 0 1 1 3 8.8z" }
                            }
                        }
                        Image {
                            id: cover
                            anchors.fill: parent
                            source: win.player ? win.player.trackArtUrl : ""
                            sourceSize: Qt.size(48, 48)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                        }
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(Math.ceil(implicitWidth), 130)
                        text: win.player ? (win.player.trackTitle || win.player.identity) : "Nothing playing"
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        color: win.player ? Theme.time : Qt.alpha(Theme.fg, 0.55)
                        font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: text !== ""
                        width: Math.min(Math.ceil(implicitWidth), 80)
                        text: win.player ? win.player.trackArtist : ""
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        color: Qt.alpha(Theme.fg, 0.55)
                        font.family: Theme.font; font.pixelSize: 14; font.weight: Font.Medium
                    }
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: win.player !== null
                        spacing: 2

                        Control {
                            icon: "M1 0h2v12H1zM13 .5v11L4.5 6z"
                            usable: win.player !== null && win.player.canGoPrevious
                            onActivated: win.player.previous()
                        }
                        Control {
                            icon: win.player && win.player.isPlaying
                                ? "M2.5 0h3.2v12H2.5zM8.3 0h3.2v12H8.3z" : "M3 .3v11.4L12.5 6z"
                            usable: win.player !== null && win.player.canTogglePlaying
                            onActivated: win.player.togglePlaying()
                        }
                        Control {
                            icon: "M1 .5v11L9.5 6zM11 0h2v12h-2z"
                            usable: win.player !== null && win.player.canGoNext
                            onActivated: win.player.next()
                        }
                    }
                }
            }
        }
    }

    // a small media button
    component Control: Item {
        id: control
        property string icon
        property bool usable: true
        signal activated()

        width: 22
        height: 26
        opacity: !usable ? 0.3 : area.containsMouse ? 1 : 0.8
        scale: area.pressed && usable ? 0.85 : 1
        Behavior on scale { NumberAnimation { duration: 90 } }

        Shape {
            anchors.centerIn: parent
            width: 14
            height: 12
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"
                fillColor: Theme.fg
                PathSvg { path: control.icon }
            }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: if (control.usable) control.activated()
        }
    }
}
