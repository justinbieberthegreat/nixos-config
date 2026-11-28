import QtQuick
import QtQuick.Layouts

// Tappable summary tile: glyph + two lines of text.
Rectangle {
    id: root
    property string glyph
    property color glyphColor: Theme.fg
    property string title
    property string subtitle
    signal clicked()

    implicitHeight: 52
    radius: 16
    color: ma.containsMouse ? Theme.surfaceHi : Theme.surface
    Behavior on color { ColorAnimation { duration: 140 } }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 13
        anchors.rightMargin: 13
        spacing: 9

        Label {
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredWidth: 24
            horizontalAlignment: Text.AlignHCenter
            text: root.glyph
            font.family: Theme.iconFont
            font.pixelSize: 20
            color: root.glyphColor
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 0
            Label { Layout.fillWidth: true; text: root.title; font.pixelSize: 14; font.weight: Font.DemiBold }
            Label { Layout.fillWidth: true; text: root.subtitle; font.pixelSize: 13; color: Theme.dim }
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
