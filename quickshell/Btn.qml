import QtQuick

Item {
    id: root
    property string glyph
    property int size: 15
    property bool active: false
    property bool badge: false
    property bool btIcon: false         // draw the custom Bluetooth mark instead of a glyph
    property bool pill: false           // capsule background for connectivity controls
    property color tint: Theme.dim
    property color activeTint: Theme.accent
    signal clicked()

    readonly property color iconColor: active ? activeTint : ma.containsMouse ? Theme.fg : tint

    implicitWidth: 32
    implicitHeight: 32

    Rectangle {
        anchors.fill: parent
        radius: root.pill ? height / 2 : width / 2
        color: root.pill
            ? ((root.active || ma.containsMouse) ? Theme.surfaceHi : Theme.surface)
            : Theme.surface
        opacity: root.pill ? 1 : ma.containsMouse ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 120 } }
        Behavior on color { ColorAnimation { duration: 120 } }
    }

    Text {
        anchors.centerIn: parent
        visible: !root.btIcon
        text: root.glyph
        font.family: Theme.iconFont
        font.pixelSize: root.size
        color: root.iconColor
        scale: ma.pressed ? 0.88 : 1
        Behavior on scale { NumberAnimation { duration: 90 } }
        Behavior on color { ColorAnimation { duration: 120 } }
    }

    BtIcon {
        anchors.centerIn: parent
        visible: root.btIcon
        size: root.size + 2
        color: root.iconColor
        scale: ma.pressed ? 0.88 : 1
        Behavior on scale { NumberAnimation { duration: 90 } }
    }

    Rectangle {
        visible: root.badge
        width: 8
        height: 8
        radius: 4
        color: Theme.accent
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: 6
        anchors.rightMargin: 6
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
