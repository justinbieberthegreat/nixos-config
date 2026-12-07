import QtQuick
import QtQuick.Layouts
import Quickshell.Bluetooth

Page {
    id: root

    wantW: 512
    wantH: col.implicitHeight + 40

    readonly property color mint: "#7ee0a4"

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool btOn: !!adapter && adapter.enabled

    // Counts per group, worked out in one pass. Re-runs when a device connects,
    // pairs or appears, which is what shows and hides the sections.
    readonly property var groups: {
        const out = { connected: 0, paired: 0, nearby: 0 }
        if (!adapter) return out
        const l = adapter.devices.values
        for (let i = 0; i < l.length; i++) {
            if (l[i].connected) out.connected++
            else if (l[i].paired) out.paired++
            else out.nearby++
        }
        return out
    }

    // Address of a device we are pairing, so it can be connected as soon as pairing is done.
    property string wantConnect: ""

    // Scan only while the page is open and the adapter is on.
    function syncScan() {
        if (adapter) adapter.discovering = shown && adapter.enabled
    }
    onShownChanged: syncScan()
    Connections {
        target: root.adapter
        ignoreUnknownSignals: true
        function onEnabledChanged() { root.syncScan() }
    }

    // Icon-font glyph for a device, from the icon name BlueZ gives it.
    function devGlyph(icon) {
        const s = (icon || "").toLowerCase()
        if (s.indexOf("headset") !== -1 || s.indexOf("headphone") !== -1) return "\uf025"
        if (s.indexOf("keyboard") !== -1) return "\uf11c"
        if (s.indexOf("mouse") !== -1) return "\uDB80\uDF7D"
        if (s.indexOf("gaming") !== -1) return "\uf11b"
        if (s.indexOf("phone") !== -1) return "\uf10b"
        if (s.indexOf("computer") !== -1 || s.indexOf("laptop") !== -1) return "\uf109"
        if (s.indexOf("audio") !== -1 || s.indexOf("speaker") !== -1) return "\uDB81\uDCC3"
        return "\uDB80\uDCAF"
    }
    function devName(d) { return d.name || d.deviceName || d.address }

    // ───────────── building blocks ─────────────
    // (inline components don't see the page's ids, so each carries its own mint)

    // Icon button with no background until hovered. `spinning` turns the glyph.
    component GhostBtn: Item {
        id: gb
        property string glyph
        property int size: 12
        property bool spinning: false
        signal clicked()

        implicitWidth: 30
        implicitHeight: 30

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            antialiasing: true
            color: Qt.rgba(1, 1, 1, gma.pressed ? 0.14 : gma.containsMouse ? 0.08 : 0)
            Behavior on color { ColorAnimation { duration: 120 } }
        }
        Text {
            id: gbg
            anchors.centerIn: parent
            text: gb.glyph
            font.family: Theme.iconFont
            font.pixelSize: gb.size
            color: gma.containsMouse ? Theme.fg : Qt.alpha(Theme.fg, 0.8)
            NumberAnimation on rotation {
                running: gb.spinning && gb.visible
                from: 0; to: 360; duration: 1000
                loops: Animation.Infinite
                onRunningChanged: if (!running) gbg.rotation = 0
            }
        }
        MouseArea {
            id: gma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: gb.clicked()
        }
    }

    // On / off switch, mint when on.
    component MintSwitch: Item {
        id: sw
        property bool checked: false
        property color mint: "#7ee0a4"
        signal toggled(bool value)

        implicitWidth: 42
        implicitHeight: 24

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            antialiasing: true
            color: sw.checked ? (swma.containsMouse ? Qt.lighter(sw.mint, 1.06) : sw.mint)
                              : Qt.rgba(1, 1, 1, swma.containsMouse ? 0.16 : 0.10)
            Behavior on color { ColorAnimation { duration: 140 } }

            Rectangle {
                width: 16
                height: 16
                radius: 8
                antialiasing: true
                y: 4
                x: sw.checked ? parent.width - width - 4 : 4
                color: sw.checked ? "#0d1511" : Qt.alpha(Theme.fg, 0.75)
                Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: 140 } }
            }
        }
        MouseArea {
            id: swma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: sw.toggled(!sw.checked)
        }
    }

    // Icon. `bare` = just the glyph (list rows); otherwise a soft circle, mint when `lit`.
    component IconChip: Rectangle {
        id: ic
        property string glyph
        property bool lit: false
        property bool bare: false
        property int dia: 34
        property int size: 16
        property color mint: "#7ee0a4"

        implicitWidth: dia
        implicitHeight: dia
        radius: dia / 2
        antialiasing: true
        color: ic.bare ? "transparent" : ic.lit ? Qt.alpha(ic.mint, 0.16) : Qt.rgba(1, 1, 1, 0.07)

        Text {
            anchors.centerIn: parent
            text: ic.glyph
            font.family: Theme.iconFont
            font.pixelSize: ic.size
            color: ic.lit ? ic.mint : Qt.alpha(Theme.fg, ic.bare ? 0.6 : 0.8)
        }
    }

    // Small text button. kind: "ghost" (dim text, light hover), "mint" (mint text), "solid" (filled mint).
    component PillBtn: Item {
        id: pb
        property string text
        property string kind: "ghost"
        property color mint: "#7ee0a4"
        signal clicked()

        implicitWidth: pbl.implicitWidth + 24
        implicitHeight: 28

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            antialiasing: true
            color: pb.kind === "solid" ? (pbma.pressed ? Qt.darker(pb.mint, 1.15) : pbma.containsMouse ? Qt.lighter(pb.mint, 1.08) : pb.mint)
                 : pb.kind === "mint"  ? Qt.alpha(pb.mint, pbma.pressed ? 0.24 : pbma.containsMouse ? 0.16 : 0)
                 : Qt.rgba(1, 1, 1, pbma.pressed ? 0.14 : pbma.containsMouse ? 0.08 : 0)
            Behavior on color { ColorAnimation { duration: 120 } }
        }
        Label {
            id: pbl
            anchors.centerIn: parent
            text: pb.text
            font.pixelSize: 12
            font.weight: Font.Medium
            color: pb.kind === "solid" ? "#0d1511"
                 : pb.kind === "mint" ? pb.mint
                 : pbma.containsMouse ? Theme.fg : Theme.dim
        }
        MouseArea {
            id: pbma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pb.clicked()
        }
    }

    // ───────────── layout ─────────────
    ColumnLayout {
        id: col
        anchors.horizontalCenter: parent.horizontalCenter
        y: 20
        width: root.wantW - 40
        spacing: 12

        // ── header ──
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 34
            spacing: 6

            GhostBtn { Layout.alignment: Qt.AlignVCenter; glyph: "\uf053"; onClicked: root.back() }
            Label {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                text: "Bluetooth"
                color: Theme.fg
                font.pixelSize: 16
                font.weight: Font.DemiBold
            }
            GhostBtn {
                Layout.alignment: Qt.AlignVCenter
                visible: root.btOn
                glyph: "\uf021"
                spinning: root.btOn && root.adapter.discovering
                onClicked: root.adapter.discovering = !root.adapter.discovering
            }
            MintSwitch {
                Layout.alignment: Qt.AlignVCenter
                Layout.leftMargin: 4
                checked: root.btOn
                onToggled: value => { if (root.adapter) root.adapter.enabled = value }
            }
        }

        // ── connected devices ──
        Column {
            id: connectedCol
            Layout.fillWidth: true
            spacing: 6
            visible: root.btOn && root.groups.connected > 0

            Repeater {
                model: root.adapter ? root.adapter.devices : null
                delegate: Item {
                    id: cd
                    required property var modelData
                    readonly property var dev: modelData
                    readonly property bool show: !!dev && dev.connected

                    visible: show
                    width: connectedCol.width
                    height: show ? 56 : 0

                    Rectangle {
                        anchors.fill: parent
                        radius: 18
                        antialiasing: true
                        color: Qt.alpha(root.mint, 0.08)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 12
                            spacing: 12

                            IconChip {
                                Layout.alignment: Qt.AlignVCenter
                                lit: true
                                glyph: root.devGlyph(cd.dev ? cd.dev.icon : "")
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 1
                                Label {
                                    Layout.fillWidth: true
                                    text: cd.dev ? root.devName(cd.dev) : ""
                                    color: Theme.fg
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    maximumLineCount: 1
                                    elide: Text.ElideRight
                                }
                                Label {
                                    text: !cd.dev ? ""
                                        : cd.dev.state === BluetoothDeviceState.Disconnecting ? "Disconnecting…"
                                        : cd.dev.batteryAvailable ? "Connected · " + Math.round(cd.dev.battery * 100) + "%"
                                        : "Connected"
                                    color: Theme.dim
                                    font.pixelSize: 11
                                }
                            }
                            PillBtn {
                                Layout.alignment: Qt.AlignVCenter
                                text: "Disconnect"
                                onClicked: cd.dev.disconnect()
                            }
                        }
                    }
                }
            }
        }

        // ── paired and nearby ──
        Flickable {
            id: flick
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(body.implicitHeight, 300)
            visible: root.btOn && (root.groups.paired + root.groups.nearby) > 0
            clip: true
            contentWidth: width
            contentHeight: body.implicitHeight
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: body
                width: flick.width
                spacing: 2

                // paired
                Item {
                    visible: root.groups.paired > 0
                    width: body.width
                    height: root.groups.paired > 0 ? 22 : 0
                    Label {
                        x: 6
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Paired devices"
                        color: Theme.dim
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }
                }

                Repeater {
                    model: root.adapter ? root.adapter.devices : null
                    delegate: Item {
                        id: pr
                        required property var modelData
                        readonly property var dev: modelData
                        readonly property bool show: !!dev && dev.paired && !dev.connected
                        readonly property bool busy: !!dev && dev.state === BluetoothDeviceState.Connecting

                        visible: show
                        width: body.width
                        height: show ? 46 : 0

                        Rectangle {
                            anchors.fill: parent
                            radius: 16
                            antialiasing: true
                            color: prma.containsMouse ? Qt.rgba(1, 1, 1, 0.05) : "transparent"
                            Behavior on color { ColorAnimation { duration: 120 } }
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 14
                            spacing: 12

                            IconChip {
                                Layout.alignment: Qt.AlignVCenter
                                bare: true
                                dia: 28
                                size: 17
                                glyph: root.devGlyph(pr.dev ? pr.dev.icon : "")
                            }
                            Label {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                text: pr.dev ? root.devName(pr.dev) : ""
                                color: Theme.fg
                                font.pixelSize: 13
                                maximumLineCount: 1
                                elide: Text.ElideRight
                            }
                            Label {
                                visible: pr.busy || prma.containsMouse
                                text: pr.busy ? "Connecting…" : "Connect"
                                color: root.mint
                                font.pixelSize: 11
                                font.weight: Font.Medium
                            }
                        }
                        MouseArea {
                            id: prma
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (!pr.busy) pr.dev.connect()
                        }
                    }
                }

                // nearby
                Item {
                    visible: !!root.adapter && (root.adapter.discovering || root.groups.nearby > 0)
                    width: body.width
                    height: !!root.adapter && (root.adapter.discovering || root.groups.nearby > 0) ? 32 : 0

                    Label {
                        x: 6
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 2
                        text: "Nearby"
                        color: Theme.dim
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }
                    Row {
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 2
                        spacing: 5
                        visible: !!root.adapter && root.adapter.discovering

                        Text {
                            id: spin
                            text: "\uf110"
                            font.family: Theme.iconFont
                            font.pixelSize: 11
                            color: Theme.dim
                            NumberAnimation on rotation {
                                running: spin.visible
                                from: 0; to: 360; duration: 1000
                                loops: Animation.Infinite
                            }
                        }
                        Label {
                            text: "Searching"
                            color: Theme.dim
                            font.pixelSize: 11
                        }
                    }
                }

                Repeater {
                    model: root.adapter ? root.adapter.devices : null
                    delegate: Item {
                        id: nr
                        required property var modelData
                        readonly property var dev: modelData
                        readonly property bool show: !!dev && !dev.paired
                        readonly property bool pairing: !!dev && dev.pairing

                        visible: show
                        width: body.width
                        height: show ? 46 : 0

                        // connect as soon as pairing finishes
                        Connections {
                            target: nr.dev
                            ignoreUnknownSignals: true
                            function onPairedChanged() {
                                if (nr.dev.paired && root.wantConnect === nr.dev.address) {
                                    root.wantConnect = ""
                                    nr.dev.connect()
                                }
                            }
                        }

                        Rectangle {
                            anchors.fill: parent
                            radius: 16
                            antialiasing: true
                            color: nrma.containsMouse ? Qt.rgba(1, 1, 1, 0.05) : "transparent"
                            Behavior on color { ColorAnimation { duration: 120 } }
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 14
                            spacing: 12

                            IconChip {
                                Layout.alignment: Qt.AlignVCenter
                                bare: true
                                dia: 28
                                size: 17
                                glyph: root.devGlyph(nr.dev ? nr.dev.icon : "")
                            }
                            Label {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                text: nr.dev ? root.devName(nr.dev) : ""
                                color: Theme.fg
                                font.pixelSize: 13
                                maximumLineCount: 1
                                elide: Text.ElideRight
                            }
                            Label {
                                visible: nr.pairing || nrma.containsMouse
                                text: nr.pairing ? "Pairing…" : "Pair"
                                color: root.mint
                                font.pixelSize: 11
                                font.weight: Font.Medium
                            }
                        }
                        MouseArea {
                            id: nrma
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (nr.pairing) { nr.dev.cancelPair(); return }
                                root.wantConnect = nr.dev.address
                                nr.dev.pair()
                            }
                        }
                    }
                }
            }
        }

        // ── empty state ──
        Label {
            Layout.fillWidth: true
            Layout.preferredHeight: 72
            visible: !root.btOn || (root.groups.connected + root.groups.paired + root.groups.nearby) === 0
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: Theme.dim
            font.pixelSize: 13
            text: !root.adapter ? "No Bluetooth adapter"
                : !root.btOn ? "Bluetooth is off"
                : root.adapter.discovering ? "Searching…"
                : "No devices found"
        }
    }
}
