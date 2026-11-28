import QtQuick
import QtQuick.Layouts
import Quickshell.Bluetooth

Page {
    id: root

    wantW: 512
    wantH: col.implicitHeight + 40

    readonly property var adapter: Bluetooth.defaultAdapter

    onShownChanged: if (!shown && adapter) adapter.discovering = false

    function isMac(name) {
        return /^([0-9A-F]{2}[-:]){5}[0-9A-F]{2}$/i.test(name || "")
    }

    function glyphFor(icon) {
        const i = icon || ""
        if (/head(set|phone)|audio/.test(i)) return "\uf025"
        if (/keyboard/.test(i)) return "\uf11c"
        if (/mouse|pointer|tablet/.test(i)) return "\uf245"
        if (/phone/.test(i)) return "\uf10b"
        if (/computer|laptop/.test(i)) return "\uf109"
        if (/gaming|joystick/.test(i)) return "\uf11b"
        return ""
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
            PageHeader { Layout.fillWidth: true; title: "Bluetooth"; onBack: root.back() }
            Btn {
                visible: !!root.adapter && root.adapter.enabled
                glyph: "\uf021"
                size: 12
                active: !!root.adapter && root.adapter.discovering
                onClicked: root.adapter.discovering = !root.adapter.discovering
            }
            Toggle {
                visible: !!root.adapter
                checked: !!root.adapter && root.adapter.enabled
                onToggled: value => { if (root.adapter) root.adapter.enabled = value }
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: devs.implicitHeight > 0 ? Math.min(devs.implicitHeight, 238) : 64

            Flickable {
                id: flick
                anchors.fill: parent
                clip: true
                visible: !!root.adapter && root.adapter.enabled
                contentWidth: width
                contentHeight: devs.implicitHeight
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: devs
                    width: flick.width
                    spacing: 2

                    Repeater {
                        model: root.adapter ? root.adapter.devices : null
                        delegate: Item {
                            id: dRow
                            required property var modelData
                            readonly property var d: modelData
                            readonly property bool known: d.paired || d.bonded
                            readonly property bool show: d.connected || known
                                || (!!root.adapter && root.adapter.discovering && !root.isMac(d.name))

                            visible: show
                            width: devs.width
                            height: 44

                            Rectangle {
                                anchors.fill: parent
                                anchors.bottomMargin: 2
                                radius: 12
                                color: ma.containsMouse ? Theme.surface : "transparent"
                                Behavior on color { ColorAnimation { duration: 120 } }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 10
                                    spacing: 10

                                    Rectangle {
                                        Layout.preferredWidth: 28
                                        Layout.preferredHeight: 28
                                        radius: 14
                                        color: dRow.d.connected ? Theme.accent : Theme.surface
                                        Behavior on color { ColorAnimation { duration: 150 } }
                                        BtIcon {
                                            anchors.centerIn: parent
                                            visible: root.glyphFor(dRow.d.icon) === ""
                                            size: 14
                                            color: dRow.d.connected ? Theme.bg : Theme.dim
                                        }
                                        Label {
                                            anchors.centerIn: parent
                                            visible: root.glyphFor(dRow.d.icon) !== ""
                                            text: root.glyphFor(dRow.d.icon)
                                            font.family: Theme.iconFont
                                            font.pixelSize: 13
                                            color: dRow.d.connected ? Theme.bg : Theme.dim
                                        }
                                    }
                                    Label { Layout.fillWidth: true; text: dRow.d.name }
                                    Label {
                                        color: Theme.dim
                                        font.pixelSize: 12
                                        text: {
                                            if (dRow.d.state === BluetoothDeviceState.Connecting) return "Connecting…"
                                            if (dRow.d.connected) {
                                                if (ma.containsMouse) return "Disconnect"
                                                return dRow.d.batteryAvailable ? Math.round(dRow.d.battery * 100) + "%" : "Connected"
                                            }
                                            return dRow.known ? "" : "Pair"
                                        }
                                    }
                                }
                                MouseArea {
                                    id: ma
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (dRow.d.connected) dRow.d.disconnect()
                                        else if (dRow.known) dRow.d.connect()
                                        else dRow.d.pair()
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Label {
                anchors.centerIn: parent
                visible: !root.adapter || !root.adapter.enabled || devs.implicitHeight === 0
                horizontalAlignment: Text.AlignHCenter
                color: Theme.dim
                text: !root.adapter ? "No Bluetooth adapter found"
                    : !root.adapter.enabled ? "Bluetooth is off"
                    : root.adapter.discovering ? "Searching for devices…"
                    : "No paired devices.\nUse the refresh icon to search."
            }
        }
    }
}
