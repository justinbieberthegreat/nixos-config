import QtQuick

// Four ascending bars; `level` is how many are lit (0-4).
Item {
    id: root
    property int level: 0
    property color lit: Theme.fg
    property color off: Theme.faint

    implicitWidth: 15
    implicitHeight: 12

    Repeater {
        model: 4
        Rectangle {
            required property int index
            x: index * 4
            width: 3
            height: 4 + index * 2.6
            y: root.height - height
            radius: 1
            color: index < root.level ? root.lit : root.off
            Behavior on color { ColorAnimation { duration: 150 } }
        }
    }
}
