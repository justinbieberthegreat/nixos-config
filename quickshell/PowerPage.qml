import QtQuick
import QtQuick.Layouts
import Quickshell

Page {
    id: root

    wantW: 512
    wantH: col.implicitHeight + 40

    ColumnLayout {
        id: col
        anchors.horizontalCenter: parent.horizontalCenter
        y: 20
        width: root.wantW - 40
        spacing: 14

        PageHeader { Layout.fillWidth: true; title: "Power"; onBack: root.back() }

        // A two-by-two grid keeps all four power actions comfortably clickable.
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: 10
            rowSpacing: 10

            Repeater {
                model: [
                    { glyph: "\uf011", label: "Shut down", cmd: ["systemctl", "poweroff"], danger: true },
                    { glyph: "\uf021", label: "Reboot", cmd: ["systemctl", "reboot"], danger: false },
                    { glyph: "\uf186", label: "Sleep", cmd: ["systemctl", "suspend"], danger: false },
                    { glyph: "\uf023", label: "Lock screen", cmd: ["loginctl", "lock-session"], danger: false }
                ]
                Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 110
                    radius: 22
                    color: pma.containsMouse ? (modelData.danger ? Theme.warn : Theme.surfaceHi) : Theme.surface
                    Behavior on color { ColorAnimation { duration: 140 } }

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 6
                        Label {
                            Layout.alignment: Qt.AlignHCenter
                            text: modelData.glyph
                            font.family: Theme.iconFont
                            font.pixelSize: 26
                        }
                        Label { Layout.alignment: Qt.AlignHCenter; text: modelData.label; font.pixelSize: 15 }
                    }
                    MouseArea {
                        id: pma
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Quickshell.execDetached(modelData.cmd)
                    }
                }
            }
        }
    }
}
