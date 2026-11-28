import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// macOS menu-bar style battery: thin translucent outline, small nub, inset level,
// and a charging bolt.
RowLayout {
    id: root
    property bool showText: false   // no longer used (the percentage is gone); kept so existing call sites don't break
    property int textSize: 12       // no longer used
    property real unit: 0.9         // overall size multiplier

    readonly property int pct: Bat.pct
    readonly property bool charging: Bat.charging

    // level colour: white on battery, green while charging, red at 20% or below (while not charging)
    // set normalColor: Theme.battery to keep it green all the time, or lowColor: Theme.warn to follow the theme
    property color normalColor: Theme.fg
    property color chargingColor: Theme.battery
    property color lowColor: "#ff453a"
    readonly property int lowThreshold: 20
    readonly property bool low: !charging && pct <= lowThreshold
    readonly property color tint: charging ? chargingColor : (low ? lowColor : normalColor)

    // outline and nub: the foreground colour at reduced opacity
    readonly property color outlineColor: Qt.alpha(Theme.fg, 0.4)

    visible: Bat.present
    spacing: 5

    // thin outline body, inset level and a small nub (25 x 12 footprint)
    Item {
        Layout.alignment: Qt.AlignVCenter
        implicitWidth: 25 * root.unit
        implicitHeight: 12 * root.unit

        Rectangle {
            id: body
            width: 22.5 * root.unit
            height: 12 * root.unit
            radius: 3.4 * root.unit
            color: "transparent"
            border.width: 1
            border.color: root.outlineColor
            antialiasing: true

            // battery level, inset from the outline
            Rectangle {
                x: 2 * root.unit
                y: 2 * root.unit
                height: parent.height - 4 * root.unit
                width: Math.max(3 * root.unit, (parent.width - 4 * root.unit) * Math.min(1, root.pct / 100))
                radius: 1.7 * root.unit
                color: root.tint
                antialiasing: true
                Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: 200 } }
            }

            // charging bolt, centred in the battery, with a thin dark halo so it reads over the level and the empty part
            Item {
                id: boltBox
                readonly property real k: root.unit * 0.8
                anchors.centerIn: parent
                width: 8 * k
                height: 11 * k
                opacity: root.charging ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: 200 } }

                // corner softness: stroke width of the white bolt; the bolt is pulled in by this much so its size stays the same
                readonly property real soft: 1.0 * root.unit
                function px(x) { return 4 * k + (x - 4) * k * (8 * k - soft) / (8 * k) }
                function py(y) { return 5.5 * k + (y - 5.5) * k * (11 * k - soft) / (11 * k) }

                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer

                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: Theme.bg
                        strokeWidth: 1.4 * root.unit
                        joinStyle: ShapePath.RoundJoin
                        startX: 5 * boltBox.k; startY: 0
                        PathLine { x: 0;                y: 6 * boltBox.k }
                        PathLine { x: 3.5 * boltBox.k;  y: 6 * boltBox.k }
                        PathLine { x: 2.5 * boltBox.k;  y: 11 * boltBox.k }
                        PathLine { x: 8 * boltBox.k;    y: 4.5 * boltBox.k }
                        PathLine { x: 4.5 * boltBox.k;  y: 4.5 * boltBox.k }
                        PathLine { x: 5 * boltBox.k;    y: 0 }
                    }
                    // white bolt: same silhouette as the halo path, but pulled in by half the stroke width
                    // and drawn with a round-joined stroke of its own colour, which softens the corners
                    ShapePath {
                        fillColor: Theme.fg
                        strokeColor: Theme.fg
                        strokeWidth: boltBox.soft
                        joinStyle: ShapePath.RoundJoin
                        startX: boltBox.px(5); startY: boltBox.py(0)
                        PathLine { x: boltBox.px(0);    y: boltBox.py(6) }
                        PathLine { x: boltBox.px(3.5);  y: boltBox.py(6) }
                        PathLine { x: boltBox.px(2.5);  y: boltBox.py(11) }
                        PathLine { x: boltBox.px(8);    y: boltBox.py(4.5) }
                        PathLine { x: boltBox.px(4.5);  y: boltBox.py(4.5) }
                        PathLine { x: boltBox.px(5);    y: boltBox.py(0) }
                    }
                }
            }
        }

        // nub
        Rectangle {
            x: 23.3 * root.unit
            y: 3.8 * root.unit
            width: 1.7 * root.unit
            height: 4.4 * root.unit
            radius: 0.85 * root.unit
            color: root.outlineColor
            antialiasing: true
        }
    }
}
