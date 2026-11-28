import QtQuick
import QtQuick.Layouts

Page {
    id: root

    wantW: 512
    wantH: col.implicitHeight + 40

    onShownChanged: {
        if (shown) { Net.acquire(); Net.scan() }
        else { Net.release(); Net.askFor = "" }
    }

    ColumnLayout {
        id: col
        anchors.horizontalCenter: parent.horizontalCenter
        y: 20
        width: root.wantW - 40
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            PageHeader { Layout.fillWidth: true; title: "Wi-Fi"; onBack: root.back() }
            Btn { visible: Net.wifiOn; glyph: "\uf021"; size: 12; active: Net.scanning; onClicked: Net.scan() }
            Toggle { checked: Net.wifiOn; onToggled: value => Net.setWifi(value) }
        }

        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: Net.wifiOn && Net.networks.count > 0 ? Math.min(rows.implicitHeight, 238) : 56

            Flickable {
                id: flick
                anchors.fill: parent
                clip: true
                visible: Net.wifiOn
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

                            width: rows.width
                            height: asking ? 84 : 42
                            clip: true
                            Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                            Rectangle {
                                width: parent.width
                                height: 40
                                radius: 13
                                color: ma.containsMouse ? Theme.surface : "transparent"
                                Behavior on color { ColorAnimation { duration: 120 } }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 10
                                    SignalBars {
                                        Layout.alignment: Qt.AlignVCenter
                                        level: Math.max(1, Math.ceil(row.strength / 25))
                                        lit: row.active ? Theme.accent : Theme.fg
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        text: row.ssid
                                        color: row.active ? Theme.accent : Theme.fg
                                    }
                                    Label {
                                        visible: row.secure && !row.active
                                        text: "\uf023"
                                        font.family: Theme.iconFont
                                        font.pixelSize: 12
                                        color: Theme.dim
                                    }
                                    Label {
                                        visible: row.active || Net.busy === row.ssid
                                        color: Theme.dim
                                        font.pixelSize: 12
                                        text: Net.busy === row.ssid ? "Connecting…" : ma.containsMouse ? "Disconnect" : "Connected"
                                    }
                                }
                                MouseArea {
                                    id: ma
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: row.active ? Net.leave() : Net.join(row.ssid, row.known, row.secure)
                                }
                            }

                            // password prompt for new secured networks
                            Rectangle {
                                visible: row.asking
                                x: 10
                                y: 46
                                width: parent.width - 20
                                height: 34
                                radius: 17
                                color: Theme.surface

                                TextInput {
                                    id: pw
                                    anchors.left: parent.left
                                    anchors.right: go.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 6
                                    echoMode: TextInput.Password
                                    color: Theme.fg
                                    selectionColor: Theme.accent
                                    font.family: Theme.font
                                    font.pixelSize: 14
                                    clip: true
                                    onAccepted: if (text.length > 0) Net.joinWithPassword(row.ssid, text)
                                    Keys.onEscapePressed: Net.askFor = ""
                                    onVisibleChanged: if (visible) { text = ""; forceActiveFocus() }
                                }
                                Label {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 14
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: pw.text.length === 0
                                    text: "Password"
                                    color: Theme.dim
                                }
                                Label {
                                    id: go
                                    anchors.right: parent.right
                                    anchors.rightMargin: 14
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Join"
                                    color: Theme.accent
                                    font.weight: Font.DemiBold
                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -6
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: if (pw.text.length > 0) Net.joinWithPassword(row.ssid, pw.text)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Label {
                anchors.centerIn: parent
                visible: !Net.wifiOn || Net.networks.count === 0
                color: Theme.dim
                text: !Net.wifiOn ? "Wi-Fi is off" : Net.scanning ? "Searching…" : "No networks found"
            }
        }

        Label {
            Layout.fillWidth: true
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
