import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets

// Power action with a short confirmation step.
Rectangle {
    id: root

    property string label: ""
    property string iconName: ""
    property bool armed: false
    signal confirmed()

    implicitWidth: 36
    implicitHeight: 36
    radius: 12
    color: armed ? Theme.accentSoft : (mouse.containsMouse ? Theme.cardHover : Theme.card)

    Behavior on color { ColorAnimation { duration: 140 } }

    IconImage {
        anchors.centerIn: parent
        width: 16
        height: 16
        source: root.iconName !== "" ? Quickshell.iconPath(root.iconName, root.iconName) : ""
        layer.enabled: true
        layer.effect: MultiEffect {
            colorization: 1.0
            colorizationColor: root.armed ? Theme.accent : Theme.text
        }
    }

    Timer {
        id: resetTimer
        interval: 3000
        onTriggered: root.armed = false
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        onClicked: {
            if (root.armed) {
                resetTimer.stop()
                root.armed = false
                root.confirmed()
            } else {
                root.armed = true
                resetTimer.restart()
            }
        }
    }
}
