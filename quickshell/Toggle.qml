import QtQuick

Item {
    id: root
    property bool checked: false
    signal toggled(bool value)

    implicitWidth: 38
    implicitHeight: 22

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: root.checked ? Theme.accent : Theme.faint
        Behavior on color { ColorAnimation { duration: 150 } }
    }
    Rectangle {
        y: 3
        x: root.checked ? parent.width - width - 3 : 3
        width: 16
        height: 16
        radius: 8
        color: root.checked ? Theme.bg : Theme.fg
        Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    }
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggled(!root.checked)
    }
}
