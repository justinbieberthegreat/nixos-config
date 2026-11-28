import QtQuick

// Notification badge for the dock, six selectable styles:
//   0 flat classic   1 squircle   2 magenta   3 dark chip   4 minimal dot (no number)
//   5 macOS: flat system red, regular white number, no ring, capsule for 2+ digits
//
// Why the old badge looked low quality: its body used `layer.enabled` + MultiEffect inside an
// item that is scaled by the icon magnification. A layer is drawn once into a texture at 1x
// (without multisampling) and that texture is then stretched, which blurs the edge and the digit.
// This component uses no layers and no effects: the size follows `zoom`, so Qt redraws the
// shape and the digit at the real on-screen size every frame.
Item {
    id: b

    property int count: 0
    property int style: 5
    property real zoom: 1                    // pass slot.zoom
    property real slotSize: 56               // pass win.slotSize
    property real sizeFraction: 0.48         // badge diameter as a fraction of the icon size
    property color ringColor: "#1b1530"      // dock body colour, the ring cuts the badge out of the icon
    property string fontFamily: ""           // pass Theme.font
    property bool ripple: style !== 5        // ripple ring on new notifications (not macOS-like)

    readonly property bool isDot: style === 4
    readonly property bool isMac: style === 5
    readonly property real d: slotSize * sizeFraction * (isDot ? 0.75 : 1) * zoom
    readonly property real ringW: isMac ? 0 : Math.max(1, (style === 3 ? 1.5 : 2) * zoom)
    readonly property color fillColor: isMac ? "#ff453a" : (style === 2 ? "#f0397a" : (style === 3 ? "#0e0a1c" : "#ff3b30"))
    readonly property color edgeColor: style === 3 ? "#ff3b30" : ringColor
    readonly property real fillW: isDot ? d : Math.max(d, label.implicitWidth + d * (isMac ? 0.5 : 0.55))
    readonly property real cornerR: style === 1 ? d * 0.32 : d / 2

    width: fillW + 2 * ringW
    height: d + 2 * ringW
    transformOrigin: Item.Center

    // call when a new notification arrives while the badge is already showing
    function pulse() { bump.restart(); if (ripple) rippleAnim.restart() }
    onVisibleChanged: if (visible) { pop.restart(); if (ripple) rippleAnim.restart() }
    Component.onCompleted: { pop.restart(); if (ripple) rippleAnim.restart() }   // created by a Loader when the first notification arrives

    // ripple ring sent out on every new notification
    Rectangle {
        id: halo
        anchors.fill: parent
        radius: b.cornerR + b.ringW
        color: "transparent"
        border.width: 2
        border.color: "#ff3b30"
        opacity: 0
        antialiasing: true
        transformOrigin: Item.Center
    }

    // outer ring (dock colour, or red for the dark chip)
    Rectangle {
        visible: b.ringW > 0
        anchors.fill: parent
        radius: b.cornerR + b.ringW
        color: b.edgeColor
        antialiasing: true
    }

    // fill + number
    Rectangle {
        anchors.centerIn: parent
        width: b.fillW
        height: b.d
        radius: b.cornerR
        color: b.fillColor
        antialiasing: true

        // The number is centred by its real glyph bounds, not by the text line box. The line box carries
        // ascender/descender space, which is what left the digits sitting a little off-centre.
        // Vertical: the height of a digit ("0" as the reference, so every count lines up identically).
        // Horizontal: the ink width of the actual text.
        TextMetrics { id: inkText;  font: label.font; text: label.text }
        TextMetrics { id: inkDigit; font: label.font; text: "0" }

        Text {
            id: label
            visible: !b.isDot
            x: parent.width / 2 - (inkText.tightBoundingRect.x + inkText.tightBoundingRect.width / 2)
            y: parent.height / 2 - (baselineOffset + inkDigit.tightBoundingRect.y + inkDigit.tightBoundingRect.height / 2)
            text: b.count > 99 ? "99+" : b.count
            font.family: b.fontFamily !== "" ? b.fontFamily : Qt.application.font.family
            font.pixelSize: Math.max(8, Math.round(b.d * (b.isMac ? 0.60 : 0.62)))
            font.weight: b.isMac ? Font.Normal : Font.DemiBold
            color: "white"
            renderType: Text.QtRendering
        }
    }

    NumberAnimation { id: pop; target: b; property: "scale"; from: 0.3; to: 1; duration: 260; easing.type: Easing.OutBack; easing.overshoot: 1.8 }
    SequentialAnimation {
        id: bump
        NumberAnimation { target: b; property: "scale"; to: 1.25; duration: 110; easing.type: Easing.OutCubic }
        NumberAnimation { target: b; property: "scale"; to: 1; duration: 200; easing.type: Easing.OutBack }
    }
    ParallelAnimation {
        id: rippleAnim
        NumberAnimation { target: halo; property: "scale"; from: 1; to: 2.1; duration: 800; easing.type: Easing.OutCubic }
        NumberAnimation { target: halo; property: "opacity"; from: 0.7; to: 0; duration: 800; easing.type: Easing.OutQuad }
    }
}
