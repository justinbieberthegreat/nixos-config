import QtQuick
import QtQuick.Layouts

Page {
    id: root

    wantW: 512
    wantH: col.implicitHeight + 40

    property real now: Date.now()

    onShownChanged: {
        Notifs.listOpen = shown
        if (shown) { Notifs.markRead(); now = Date.now() }
    }

    Timer { running: root.shown; interval: 30000; repeat: true; onTriggered: root.now = Date.now() }

    function ago(t) {
        const s = Math.max(0, (now - t) / 1000)
        return s < 60 ? "now" : s < 3600 ? Math.floor(s / 60) + "m" : s < 86400 ? Math.floor(s / 3600) + "h" : Math.floor(s / 86400) + "d"
    }

    ColumnLayout {
        id: col
        anchors.horizontalCenter: parent.horizontalCenter
        y: 20
        width: root.wantW - 40
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            PageHeader { Layout.fillWidth: true; title: "Notifications"; onBack: root.back() }
            Label {
                visible: Notifs.history.length > 0
                text: "Clear all"
                font.pixelSize: 14
                color: cma.containsMouse ? Theme.fg : Theme.dim
                MouseArea {
                    id: cma
                    anchors.fill: parent
                    anchors.margins: -6
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Notifs.clearAll()
                }
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: Notifs.history.length > 0 ? Math.min(list.implicitHeight, 290) : 56

            Flickable {
                id: flick
                anchors.fill: parent
                clip: true
                contentWidth: width
                contentHeight: list.implicitHeight
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: list
                    width: flick.width
                    spacing: 6

                    Repeater {
                        model: Notifs.history
                        delegate: Rectangle {
                            id: card
                            required property var modelData
                            width: list.width
                            height: inner.implicitHeight + 18
                            radius: 14
                            color: ma.containsMouse ? Theme.surfaceHi : Theme.surface
                            Behavior on color { ColorAnimation { duration: 120 } }

                            ColumnLayout {
                                id: inner
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 1

                                RowLayout {
                                    Layout.fillWidth: true
                                    Rectangle {
                                        visible: card.modelData.critical
                                        Layout.preferredWidth: 6
                                        Layout.preferredHeight: 6
                                        radius: 3
                                        color: Theme.warn
                                    }
                                    Label { Layout.fillWidth: true; text: card.modelData.appName; color: Theme.dim; font.pixelSize: 12 }
                                    Label {
                                        text: ma.containsMouse ? "Dismiss" : root.ago(card.modelData.time)
                                        color: Theme.dim
                                        font.pixelSize: 12
                                    }
                                }
                                Label { Layout.fillWidth: true; text: card.modelData.summary; color: Theme.notificationAccent; font.weight: Font.DemiBold; font.pixelSize: 14 }
                                Label {
                                    Layout.fillWidth: true
                                    visible: card.modelData.body !== ""
                                    text: card.modelData.body.replace(/\n/g, " ")
                                    color: Theme.dim
                                    font.pixelSize: 13
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }
                            }
                            MouseArea {
                                id: ma
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Notifs.remove(card.modelData.key)
                            }
                        }
                    }
                }
            }

            Label {
                anchors.centerIn: parent
                visible: Notifs.history.length === 0
                text: "No notifications"
                color: Theme.dim
            }
        }
    }
}
