import QtQuick
import QtQuick.Layouts

Page {
    id: root

    wantW: 512
    wantH: col.implicitHeight + 40

    readonly property color mint: "#7ee0a4"

    // Material Design "wifi strength 1..4" glyphs (Nerd Font), same family as the Home tile.
    readonly property var sigGlyphs: ["\uDB82\uDD1F", "\uDB82\uDD22", "\uDB82\uDD25", "\uDB82\uDD28"]
    function sigGlyph(strength) {
        const lvl = Math.max(1, Math.min(4, Math.ceil(strength / 25)))
        return sigGlyphs[lvl - 1]
    }

    // The connected network is pulled out into its own row at the top, so the list
    // below only has something to show when there is more than that one network.
    readonly property bool connected: Net.ssid !== ""
    readonly property bool hasAvailable: Net.networks.count > (connected ? 1 : 0)

    onShownChanged: {
        if (shown) { Net.acquire(); Net.scan() }
        else { Net.release(); Net.askFor = "" }
    }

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
                text: "Wi-Fi"
                color: Theme.fg
                font.pixelSize: 16
                font.weight: Font.DemiBold
            }
            GhostBtn {
                Layout.alignment: Qt.AlignVCenter
                visible: Net.wifiOn
                glyph: "\uf021"
                spinning: Net.scanning
                onClicked: Net.scan()
            }
            MintSwitch {
                Layout.alignment: Qt.AlignVCenter
                Layout.leftMargin: 4
                checked: Net.wifiOn
                onToggled: value => Net.setWifi(value)
            }
        }

        // ── connected network ──
        Column {
            id: connectedCol
            Layout.fillWidth: true
            visible: Net.wifiOn && root.connected

            Repeater {
                model: Net.networks
                delegate: Item {
                    id: crow
                    required property string ssid
                    required property int strength
                    required property bool secure
                    required property bool known
                    required property bool active

                    visible: active
                    width: connectedCol.width
                    height: active ? 56 : 0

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
                                glyph: root.sigGlyph(crow.strength)
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 1
                                Label {
                                    Layout.fillWidth: true
                                    text: crow.ssid
                                    color: Theme.fg
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    maximumLineCount: 1
                                    elide: Text.ElideRight
                                }
                                Label {
                                    text: "Connected"
                                    color: Theme.dim
                                    font.pixelSize: 11
                                }
                            }
                            PillBtn {
                                Layout.alignment: Qt.AlignVCenter
                                text: "Disconnect"
                                onClicked: Net.leave()
                            }
                        }
                    }
                }
            }
        }

        // ── available networks ──
        ColumnLayout {
            Layout.fillWidth: true
            visible: Net.wifiOn && root.hasAvailable
            spacing: 6

            Label {
                Layout.leftMargin: 6
                text: "Available networks"
                color: Theme.dim
                font.pixelSize: 11
                font.weight: Font.Medium
            }

            Flickable {
                id: flick
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(rows.implicitHeight, 288)
                clip: true
                contentWidth: width
                contentHeight: rows.implicitHeight
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: rows
                    width: flick.width
                    spacing: 2

                    Repeater {
                        model: Net.networks
                        delegate: Item {
                            id: row
                            required property string ssid
                            required property int strength
                            required property bool secure
                            required property bool known
                            required property bool active

                            readonly property bool asking: Net.askFor === ssid
                            readonly property bool busy: Net.busy === ssid

                            visible: !active
                            width: rows.width
                            height: active ? 0 : asking ? 98 : 46
                            clip: true
                            Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                            Rectangle {
                                anchors.fill: parent
                                radius: 16
                                antialiasing: true
                                color: row.asking || ma.containsMouse ? Qt.rgba(1, 1, 1, 0.05) : "transparent"
                                Behavior on color { ColorAnimation { duration: 120 } }
                            }

                            RowLayout {
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: 10
                                anchors.rightMargin: 14
                                height: 46
                                spacing: 12

                                IconChip {
                                    Layout.alignment: Qt.AlignVCenter
                                    bare: true
                                    dia: 28
                                    size: 17
                                    glyph: root.sigGlyph(row.strength)
                                }
                                Label {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    text: row.ssid
                                    color: Theme.fg
                                    font.pixelSize: 13
                                    maximumLineCount: 1
                                    elide: Text.ElideRight
                                }
                                Label {
                                    visible: row.busy || row.known
                                    text: row.busy ? "Connecting…" : "Saved"
                                    color: row.busy ? root.mint : Theme.dim
                                    font.pixelSize: 11
                                }
                                Label {
                                    visible: row.secure
                                    text: "\uf023"
                                    font.family: Theme.iconFont
                                    font.pixelSize: 11
                                    color: Theme.dim
                                }
                            }

                            MouseArea {
                                id: ma
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.right: parent.right
                                height: 46
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Net.join(row.ssid, row.known, row.secure)
                            }

                            // password prompt for new secured networks
                            Rectangle {
                                visible: row.asking
                                x: 10
                                y: 50
                                width: parent.width - 20
                                height: 38
                                radius: 19
                                antialiasing: true
                                color: Qt.rgba(1, 1, 1, 0.07)

                                TextInput {
                                    id: pw
                                    anchors.left: parent.left
                                    anchors.right: goBtn.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.leftMargin: 16
                                    anchors.rightMargin: 8
                                    echoMode: TextInput.Password
                                    color: Theme.fg
                                    selectionColor: Theme.accent
                                    font.family: Theme.font
                                    font.pixelSize: 13
                                    clip: true
                                    onAccepted: if (text.length > 0) Net.joinWithPassword(row.ssid, text)
                                    Keys.onEscapePressed: Net.askFor = ""
                                    onVisibleChanged: if (visible) { text = ""; forceActiveFocus() }
                                }
                                Label {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: pw.text.length === 0
                                    text: "Password"
                                    color: Theme.dim
                                    font.pixelSize: 13
                                }
                                PillBtn {
                                    id: goBtn
                                    anchors.right: parent.right
                                    anchors.rightMargin: 5
                                    anchors.verticalCenter: parent.verticalCenter
                                    kind: "solid"
                                    text: "Join"
                                    onClicked: if (pw.text.length > 0) Net.joinWithPassword(row.ssid, pw.text)
                                }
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
            visible: !Net.wifiOn || Net.networks.count === 0
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: Theme.dim
            font.pixelSize: 13
            text: !Net.wifiOn ? "Wi-Fi is off" : Net.scanning ? "Searching…" : "No networks found"
        }

        Label {
            Layout.fillWidth: true
            Layout.leftMargin: 6
            visible: Net.error !== ""
            text: Net.error
            color: Theme.warn
            font.pixelSize: 12
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
            maximumLineCount: 2
        }
    }
}
