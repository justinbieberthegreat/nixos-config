import QtQuick
import QtQuick.Layouts

Page {
    id: root

    wantW: 336
    wantH: col.implicitHeight + 24

    property var today: new Date()
    property var month: new Date()
    property bool wheelLock: false
    property real wheelAcc: 0
    readonly property int fdow: Qt.locale().firstDayOfWeek % 7
    readonly property bool onCurrentMonth: month.getFullYear() === today.getFullYear() && month.getMonth() === today.getMonth()

    onShownChanged: if (shown) { today = new Date(); month = new Date() }

    // only as many week rows as the month needs (5 or 6), so there is no empty row at the bottom
    function cells() {
        const y = month.getFullYear()
        const m = month.getMonth()
        const lead = (new Date(y, m, 1).getDay() - fdow + 7) % 7
        const n = new Date(y, m + 1, 0).getDate()
        const rows = Math.ceil((lead + n) / 7)
        const out = []
        for (let i = 0; i < rows * 7; i++) {
            const d = i - lead + 1
            out.push(d >= 1 && d <= n ? d : 0)
        }
        return out
    }

    function step(delta) {
        month = new Date(month.getFullYear(), month.getMonth() + delta, 1)
    }

    function isToday(d) {
        return d > 0 && onCurrentMonth && d === today.getDate()
    }

    // Scroll down = next month, scroll up = previous. Deltas are accumulated so a touchpad
    // swipe moves one month instead of several, and a short lock swallows the tail of the swipe.
    function scrollBy(dy) {
        if (wheelLock) return
        wheelAcc += dy
        if (Math.abs(wheelAcc) < 100) return
        step(wheelAcc < 0 ? 1 : -1)
        wheelAcc = 0
        wheelLock = true
        wheelTimer.restart()
    }
    Timer { id: wheelTimer; interval: 260; onTriggered: root.wheelLock = false }

    // catches the wheel anywhere on the page (buttons off, so clicks are untouched)
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        onWheel: wheel => { wheel.accepted = true; root.scrollBy(wheel.angleDelta.y) }
    }
    WheelHandler {
        onWheel: event => root.scrollBy(event.angleDelta.y)
    }

    ColumnLayout {
        id: col
        anchors.horizontalCenter: parent.horizontalCenter
        y: 12
        // Use nearly the full popup width: the old narrow grid left large empty gutters.
        width: root.wantW - 32
        spacing: 4

        // back button on the left, month and year dead centre
        Item {
            Layout.fillWidth: true
            implicitHeight: 28

            Btn {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                glyph: ""
                size: 15
                onClicked: root.back()
            }
            Label {
                anchors.centerIn: parent
                text: Qt.formatDate(root.month, "MMMM yyyy")
                font.pixelSize: 14
                font.weight: Font.DemiBold
            }
        }

        Grid {
            id: heads
            Layout.fillWidth: true
            columns: 7
            Repeater {
                model: 7
                Label {
                    required property int index
                    width: heads.width / 7
                    horizontalAlignment: Text.AlignHCenter
                    text: Qt.locale().dayName((root.fdow + index) % 7, Locale.NarrowFormat)
                    color: Theme.dim
                    font.pixelSize: 12
                }
            }
        }

        Grid {
            id: grid
            Layout.fillWidth: true
            columns: 7
            Repeater {
                model: root.cells()
                Item {
                    id: cell
                    required property int modelData
                    width: grid.width / 7
                    height: 38
                    Rectangle {
                        anchors.centerIn: parent
                        width: 28
                        height: 28
                        radius: 14
                        color: Theme.accent
                        visible: root.isToday(cell.modelData)
                    }
                    Label {
                        anchors.centerIn: parent
                        text: cell.modelData > 0 ? cell.modelData : ""
                        font.pixelSize: 13
                        font.weight: root.isToday(cell.modelData) ? Font.DemiBold : Font.Normal
                        color: root.isToday(cell.modelData) ? Theme.bg : Theme.fg
                    }
                }
            }
        }

        // today's date; becomes a "jump back" link when browsing other months
        Label {
            Layout.fillWidth: true
            Layout.topMargin: 2
            horizontalAlignment: Text.AlignHCenter
            text: Qt.formatDate(root.today, "dddd, d MMMM")
            font.pixelSize: 12
            color: root.onCurrentMonth ? Theme.dim : Theme.accent
            MouseArea {
                anchors.fill: parent
                enabled: !root.onCurrentMonth
                cursorShape: Qt.PointingHandCursor
                onClicked: root.month = new Date()
            }
        }
    }
}
