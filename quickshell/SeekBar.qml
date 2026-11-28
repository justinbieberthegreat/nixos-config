import QtQuick
import QtQuick.Layouts

// Draggable progress bar. position/length in seconds; emits seek(seconds) on release.
ColumnLayout {
    id: root
    property real position: 0
    property real length: 0
    property bool seekable: true
    property bool showTimes: true
    property bool compact: false
    signal seek(real seconds)

    property bool dragging: false
    property bool settling: false
    property real dragFrac: 0
    readonly property real frac: length > 0 ? Math.max(0, Math.min(1, position / length)) : 0
    readonly property real shown: (dragging || settling) ? dragFrac : frac

    function fmt(s) {
        s = Math.max(0, Math.floor(s))
        const h = Math.floor(s / 3600)
        const m = Math.floor(s % 3600 / 60)
        const x = s % 60
        return (h > 0 ? h + ":" + String(m).padStart(2, "0") : String(m)) + ":" + String(x).padStart(2, "0")
    }

    spacing: root.compact ? 2 : 6

    Timer { id: settleT; interval: 700; onTriggered: root.settling = false }

    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: root.compact ? 10 : 16

        Rectangle {
            id: track
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: root.compact ? (((ma.containsMouse || root.dragging) && root.seekable) ? 4 : 3) : (((ma.containsMouse || root.dragging) && root.seekable) ? 6 : 4)
            radius: height / 2
            color: Theme.faint
            Behavior on height { NumberAnimation { duration: 120 } }

            Rectangle {
                height: parent.height
                radius: parent.radius
                width: parent.width * root.shown
                color: root.compact ? Theme.accent : Theme.fg
            }
        }

        Rectangle {
            width: root.compact ? 8 : 12
            height: root.compact ? 8 : 12
            radius: width / 2
            color: root.compact ? Theme.accent : Theme.fg
            x: track.width * root.shown - width / 2
            anchors.verticalCenter: parent.verticalCenter
            opacity: root.seekable && (ma.containsMouse || root.dragging) ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 120 } }
        }

        MouseArea {
            id: ma
            anchors.fill: parent
            anchors.topMargin: -6
            anchors.bottomMargin: -6
            hoverEnabled: true
            enabled: root.seekable && root.length > 0
            cursorShape: Qt.PointingHandCursor
            onPressed: m => { root.dragging = true; root.dragFrac = Math.max(0, Math.min(1, m.x / width)) }
            onPositionChanged: m => { if (pressed) root.dragFrac = Math.max(0, Math.min(1, m.x / width)) }
            onReleased: {
                root.seek(root.dragFrac * root.length)
                root.dragging = false
                root.settling = true
                settleT.restart()
            }
            onCanceled: root.dragging = false
        }
    }

    RowLayout {
        visible: root.showTimes
        Layout.fillWidth: true
        Label { text: root.fmt(root.shown * root.length); color: Theme.dim; font.pixelSize: 12 }
        Item { Layout.fillWidth: true }
        Label { text: root.fmt(root.length); color: Theme.dim; font.pixelSize: 12 }
    }
}
