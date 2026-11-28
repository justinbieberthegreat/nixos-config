import QtQuick
import QtQuick.Layouts

RowLayout {
    id: root
    property string kind: "volume"
    property real value: 0
    property bool muted: false
    property bool compact: false
    signal moved(real v)
    signal toggleMute()

    spacing: root.compact ? 7 : 12

    // Use small, hand-drawn icons so they look consistent regardless of which
    // icon-font version is installed on the system.
    Item {
        Layout.preferredWidth: root.compact ? 18 : 22
        Layout.preferredHeight: root.compact ? 18 : 22
        Layout.alignment: Qt.AlignVCenter

        Canvas {
            id: iconCanvas
            anchors.fill: parent
            onPaint: {
                const ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                ctx.save()
                ctx.scale(width / 22, height / 22)
                ctx.lineWidth = 1.55
                ctx.lineCap = "round"
                ctx.lineJoin = "round"

                const stroke = root.kind === "volume" && root.muted ? Theme.dim : Theme.accent
                ctx.strokeStyle = stroke
                ctx.fillStyle = stroke

                if (root.kind === "brightness") {
                    // Minimal sun: a clean circle with eight short rays.
                    ctx.beginPath()
                    ctx.arc(11, 11, 3.2, 0, Math.PI * 2)
                    ctx.stroke()
                    for (let i = 0; i < 8; i++) {
                        const a = i * Math.PI / 4
                        ctx.beginPath()
                        ctx.moveTo(11 + Math.cos(a) * 5.4, 11 + Math.sin(a) * 5.4)
                        ctx.lineTo(11 + Math.cos(a) * 7.2, 11 + Math.sin(a) * 7.2)
                        ctx.stroke()
                    }
                } else {
                    // Simple speaker silhouette and two restrained sound waves.
                    ctx.beginPath()
                    ctx.moveTo(3.5, 8.5)
                    ctx.lineTo(6.4, 8.5)
                    ctx.lineTo(10.3, 5.5)
                    ctx.lineTo(10.3, 16.5)
                    ctx.lineTo(6.4, 13.5)
                    ctx.lineTo(3.5, 13.5)
                    ctx.closePath()
                    ctx.fill()

                    if (root.muted) {
                        ctx.beginPath()
                        ctx.moveTo(13, 8)
                        ctx.lineTo(18, 14)
                        ctx.moveTo(18, 8)
                        ctx.lineTo(13, 14)
                        ctx.stroke()
                    } else {
                        ctx.beginPath()
                        ctx.moveTo(13, 8)
                        ctx.quadraticCurveTo(16.5, 11, 13, 14)
                        ctx.stroke()
                        ctx.beginPath()
                        ctx.moveTo(15, 5.5)
                        ctx.quadraticCurveTo(20, 11, 15, 16.5)
                        ctx.stroke()
                    }
                }
                ctx.restore()
            }
            Connections {
                target: root
                function onKindChanged() { iconCanvas.requestPaint() }
                function onMutedChanged() { iconCanvas.requestPaint() }
            }
            Component.onCompleted: requestPaint()
        }
        MouseArea {
            anchors.fill: parent
            visible: root.kind === "volume"
            cursorShape: Qt.PointingHandCursor
            onClicked: root.toggleMute()
        }
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: root.compact ? 4 : 6
        radius: height / 2
        color: Theme.faint

        Rectangle {
            height: parent.height
            radius: height / 2
            color: root.kind === "volume" && root.muted ? Theme.dim : Theme.accent
            width: parent.width * Math.max(0, Math.min(1, root.value))
            Behavior on width { enabled: !ma.pressed; NumberAnimation { duration: 120 } }
        }

        MouseArea {
            id: ma
            anchors.fill: parent
            anchors.topMargin: -10
            anchors.bottomMargin: -10
            cursorShape: Qt.PointingHandCursor
            onPressed: m => root.moved(Math.max(0, Math.min(1, m.x / width)))
            onPositionChanged: m => root.moved(Math.max(0, Math.min(1, m.x / width)))
        }
    }

    Label {
        Layout.preferredWidth: root.compact ? 30 : 40
        horizontalAlignment: Text.AlignRight
        text: Math.round(root.value * 100) + "%"
        color: Theme.dim
        font.pixelSize: root.compact ? 11 : 13
    }
}
