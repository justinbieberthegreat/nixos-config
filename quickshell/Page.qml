import QtQuick

// Base for every expanded page: fills the island, fades in slightly after the
// island starts growing, and reports the size the island should grow to.
Item {
    id: page

    property bool shown: false
    property real wantW: 420
    property real wantH: 200
    signal back()

    anchors.fill: parent
    opacity: shown ? 1 : 0
    visible: opacity > 0.01

    Behavior on opacity {
        SequentialAnimation {
            PauseAnimation { duration: page.shown ? 30 : 0 }
            NumberAnimation { duration: page.shown ? 160 : 100; easing.type: Easing.OutCubic }
        }
    }
}
