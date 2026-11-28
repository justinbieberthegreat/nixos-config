import QtQuick
import QtQuick.Layouts

Page {
    id: root
    required property var host
    property bool stopwatchMode: false
    wantW: 512
    wantH: col.implicitHeight + 42

    readonly property int maxMinutes: 600

    // Minutes currently typed or built up with the + buttons (0 when empty).
    readonly property int minutes: {
        const n = parseInt(customMinutes.text)
        return isNaN(n) ? 0 : Math.min(maxMinutes, Math.max(0, n))
    }

    // Countdown state. Exactly one of these is true.
    readonly property bool cdFinished: host.timerFinished
    readonly property bool cdActive: !cdFinished && (host.timerRunning || host.timerRemaining > 0)
    readonly property bool cdIdle: !cdFinished && !cdActive

    function formatDuration(totalSeconds) {
        const s = Math.max(0, Math.floor(totalSeconds))
        const h = Math.floor(s / 3600)
        const m = Math.floor((s % 3600) / 60)
        const r = s % 60
        const mm = (m < 10 ? "0" : "") + m
        const ss = (r < 10 ? "0" : "") + r
        return h > 0 ? h + ":" + mm + ":" + ss : mm + ":" + ss
    }

    // The +/- buttons build the duration up or down (0 leaves the field empty);
    // nothing starts until Start is pressed.
    function addMinutes(n) {
        const v = Math.min(maxMinutes, Math.max(0, root.minutes + n))
        customMinutes.text = v > 0 ? String(v) : ""
    }
    function beginCountdown() {
        if (root.minutes > 0) root.host.startCountdown(root.minutes)
    }

    // Filled button (primary) or soft button. Dims and ignores clicks when disabled.
    component TimerButton: Rectangle {
        id: tb
        property string label
        property bool primary: false
        signal clicked()

        Layout.fillWidth: true
        Layout.preferredHeight: 42
        radius: 14
        color: primary ? (enabled ? Theme.accent : Theme.surface)
                       : (tbArea.containsMouse ? Theme.surfaceHi : Theme.surface)
        opacity: tbArea.pressed ? 0.85 : 1
        Behavior on color { ColorAnimation { duration: 140 } }

        Label {
            anchors.centerIn: parent
            text: tb.label
            color: !tb.enabled ? Theme.dim : tb.primary ? Theme.bg : Theme.fg
            font.pixelSize: 14
            font.weight: Font.DemiBold
        }
        MouseArea {
            id: tbArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: tb.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: tb.clicked()
        }
    }

    ColumnLayout {
        id: col
        anchors.horizontalCenter: parent.horizontalCenter
        y: 20
        width: root.wantW - 44
        spacing: 12

        PageHeader { Layout.fillWidth: true; title: "Timer"; onBack: root.back() }

        // Compact mode switch for countdown and stopwatch.
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: ["Countdown", "Stopwatch"]
                Rectangle {
                    required property string modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    radius: 12
                    property bool selected: (modelData === "Stopwatch") === root.stopwatchMode
                    color: selected ? Theme.accent : Theme.surface
                    Behavior on color { ColorAnimation { duration: 140 } }
                    Label {
                        anchors.centerIn: parent
                        text: parent.modelData
                        color: parent.selected ? Theme.bg : Theme.dim
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.stopwatchMode = modelData === "Stopwatch"
                    }
                }
            }
        }

        // ── display ──
        // Idle countdown previews the duration being built; running shows what is left.
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 108
            radius: 20
            color: Theme.surface
            ColumnLayout {
                anchors.centerIn: parent
                spacing: 4
                Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: root.stopwatchMode
                        ? root.formatDuration(root.host.stopwatchElapsed)
                        : root.cdFinished ? "Time's up"
                        : root.cdActive ? root.formatDuration(root.host.timerRemaining)
                        : root.formatDuration(root.minutes * 60)
                    color: (!root.stopwatchMode && root.cdFinished) ? Theme.accent
                         : (!root.stopwatchMode && root.cdIdle && root.minutes === 0) ? Theme.dim
                         : Theme.fg
                    font.pixelSize: 44
                    font.weight: Font.Light
                    Behavior on color { ColorAnimation { duration: 140 } }
                }
                Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: root.stopwatchMode
                        ? (root.host.stopwatchRunning ? "Running" : root.host.stopwatchStarted ? "Paused" : "Ready to start")
                        : root.cdFinished ? "Countdown complete"
                        : root.cdActive ? (root.host.timerRunning
                            ? "Ends at " + Qt.formatTime(new Date(Date.now() + root.host.timerRemaining * 1000), "HH:mm")
                            : "Paused")
                        : root.minutes > 0 ? "Ready to start" : "Choose a duration"
                    color: Theme.dim
                    font.pixelSize: 13
                }
            }
        }

        // ── countdown setup (only while nothing is running) ──
        GridLayout {
            Layout.fillWidth: true
            visible: !root.stopwatchMode && root.cdIdle
            columns: 5
            columnSpacing: 8
            rowSpacing: 8
            Repeater {
                model: [-5, 5, 10, 15, 25]
                Rectangle {
                    id: chip
                    required property int modelData
                    // nothing to take away from an empty field
                    enabled: modelData > 0 || root.minutes > 0
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 40
                    radius: 14
                    color: presetMouse.containsMouse ? Theme.surfaceHi : Theme.surface
                    opacity: !enabled ? 0.4 : presetMouse.pressed ? 0.85 : 1
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Label {
                        anchors.centerIn: parent
                        text: (chip.modelData > 0 ? "+" : "\u2212") + Math.abs(chip.modelData) + " min"
                        font.weight: Font.DemiBold
                        font.pixelSize: 13
                    }
                    MouseArea {
                        id: presetMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: chip.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: root.addMinutes(chip.modelData)
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            visible: !root.stopwatchMode && root.cdIdle

            // One field holding the number, its unit and a clear button.
            Rectangle {
                Layout.preferredWidth: 1
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                radius: 14
                color: Theme.surface
                border.width: customMinutes.activeFocus ? 1 : 0
                border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.5)

                // a click anywhere in the field focuses the input
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.IBeamCursor
                    onClicked: customMinutes.forceActiveFocus()
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 12
                    spacing: 10

                    TextInput {
                        id: customMinutes
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: 17
                        font.weight: Font.Medium
                        text: ""
                        selectByMouse: true
                        inputMethodHints: Qt.ImhDigitsOnly
                        validator: IntValidator { bottom: 0; top: root.maxMinutes }
                        onAccepted: root.beginCountdown()
                        Keys.onUpPressed: root.addMinutes(1)
                        Keys.onDownPressed: root.addMinutes(-1)

                        Label {
                            visible: customMinutes.text === ""
                            anchors.verticalCenter: parent.verticalCenter
                            text: "0"
                            color: Theme.dim
                            font.pixelSize: 17
                        }
                    }

                    Label { text: "minutes"; color: Theme.dim; font.pixelSize: 13 }

                    // clears the built-up duration; fades out (but keeps its space) when empty
                    Item {
                        Layout.preferredWidth: 18
                        Layout.preferredHeight: 18
                        opacity: customMinutes.text === "" ? 0 : 1
                        Behavior on opacity { NumberAnimation { duration: 120 } }
                        Text {
                            anchors.centerIn: parent
                            text: "\uf00d"
                            font.family: Theme.iconFont
                            font.pixelSize: 12
                            color: clearArea.containsMouse ? Theme.fg : Theme.dim
                        }
                        MouseArea {
                            id: clearArea
                            anchors.fill: parent
                            anchors.margins: -4
                            enabled: customMinutes.text !== ""
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: customMinutes.text = ""
                        }
                    }
                }
            }

            TimerButton {
                Layout.fillWidth: false
                Layout.preferredWidth: 100
                Layout.preferredHeight: 44
                primary: true
                label: "Start"
                enabled: root.minutes > 0
                onClicked: root.beginCountdown()
            }
        }

        // ── countdown controls (once it has been started) ──
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            visible: !root.stopwatchMode && !root.cdIdle

            TimerButton {
                visible: !root.cdFinished
                primary: true
                label: root.host.timerRunning ? "Pause" : "Resume"
                onClicked: {
                    if (root.host.timerRunning) root.host.pauseCountdown()
                    else root.host.resumeCountdown()
                }
            }
            TimerButton {
                label: "Reset"
                onClicked: root.host.resetCountdown()
            }
        }

        // ── stopwatch controls ──
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            visible: root.stopwatchMode

            TimerButton {
                primary: true
                label: root.host.stopwatchRunning ? "Pause" : root.host.stopwatchStarted ? "Resume" : "Start"
                onClicked: {
                    if (root.host.stopwatchRunning) root.host.pauseStopwatch()
                    else if (root.host.stopwatchStarted) root.host.resumeStopwatch()
                    else root.host.startStopwatch()
                }
            }
            TimerButton {
                visible: root.host.stopwatchStarted
                label: "Reset"
                onClicked: root.host.resetStopwatch()
            }
        }
    }
}
