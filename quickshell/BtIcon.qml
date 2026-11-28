import QtQuick
import QtQuick.Shapes

// Thin rounded-stroke Bluetooth mark, drawn so it doesn't depend on any icon font.
Shape {
    id: root
    property color color: Theme.fg
    property real size: 16
    readonly property real k: size / 24

    width: size
    height: size
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        strokeColor: root.color
        strokeWidth: Math.max(1.5, root.size / 11)
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        joinStyle: ShapePath.RoundJoin
        startX: 6.5 * root.k; startY: 7.5 * root.k
        PathLine { x: 17 * root.k;  y: 16.5 * root.k }
        PathLine { x: 12 * root.k;  y: 21 * root.k }
        PathLine { x: 12 * root.k;  y: 3 * root.k }
        PathLine { x: 17 * root.k;  y: 7.5 * root.k }
        PathLine { x: 6.5 * root.k; y: 16.5 * root.k }
    }
}
