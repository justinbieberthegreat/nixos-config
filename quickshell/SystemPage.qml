import QtQuick
import QtQuick.Layouts

Page {
    id: root

    wantW: 532
    wantH: col.implicitHeight + 40

    function pct(v) { return Math.round(v * 100) }
    function tempColor(v) { return v >= 85 ? Theme.warn : v >= 70 ? Theme.amber : Theme.fg }

    readonly property var memStats: [
        { k: "Available", v: SysInfo.fmtKB(SysInfo.memAvail) },
        { k: "Cached", v: SysInfo.fmtKB(SysInfo.memCached) },
        { k: "Buffers", v: SysInfo.fmtKB(SysInfo.memBuffers) },
        { k: "Swap", v: SysInfo.swapTotal > 0 ? SysInfo.fmtKB(SysInfo.swapUsed) + " / " + SysInfo.fmtKB(SysInfo.swapTotal) : "None" }
    ]

    component Bar: Rectangle {
        property real value: 0
        property color tint: Theme.fg
        Layout.fillWidth: true
        Layout.preferredHeight: 7
        radius: 3.5
        color: Theme.faint
        Rectangle {
            height: parent.height
            radius: 3.5
            width: parent.width * Math.max(0, Math.min(1, parent.value))
            color: parent.tint
            Behavior on width { NumberAnimation { duration: 350; easing.type: Easing.OutCubic } }
        }
    }

    ColumnLayout {
        id: col
        anchors.horizontalCenter: parent.horizontalCenter
        y: 20
        width: root.wantW - 40
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            PageHeader { Layout.fillWidth: true; title: "System"; onBack: root.back() }
            Label { text: "Up " + SysInfo.fmtDur(SysInfo.uptime); color: Theme.dim; font.pixelSize: 13 }
        }

        // ── processor ──
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Label { text: "Processor"; color: Theme.dim; font.pixelSize: 13; font.weight: Font.DemiBold }
                Item { Layout.fillWidth: true }
                Label {
                    visible: SysInfo.cpuTemp > 0
                    text: SysInfo.fmtTemp(SysInfo.cpuTemp) + (Theme.fahrenheit ? "F" : "C")
                    color: root.tempColor(SysInfo.cpuTemp)
                    font.pixelSize: 13
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 16
                Label {
                    text: SysInfo.cpuReady ? root.pct(SysInfo.cpu) + "%" : "–"
                    font.pixelSize: 36
                    font.weight: Font.Light
                }
                ColumnLayout {
                    spacing: 2
                    Label {
                        color: Theme.dim
                        font.pixelSize: 13
                        text: "Load  " + SysInfo.load.map(v => v.toFixed(2)).join("   ")
                    }
                    Label {
                        color: Theme.dim
                        font.pixelSize: 13
                        text: SysInfo.freqMHz > 0 ? (SysInfo.freqMHz / 1000).toFixed(2) + " GHz average  ·  " + SysInfo.cores.length + " threads" : SysInfo.cores.length + " threads"
                    }
                }
                Item { Layout.fillWidth: true }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 3
                Repeater {
                    model: SysInfo.cores.length
                    Item {
                        required property int index
                        readonly property real v: SysInfo.cores[index] || 0
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 32
                        Rectangle { anchors.fill: parent; radius: 3; color: Theme.faint }
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: Math.max(2, parent.height * parent.v)
                            radius: 3
                            color: parent.v > 0.85 ? Theme.warn : parent.v > 0.6 ? Theme.amber : Theme.accent
                            Behavior on height { NumberAnimation { duration: 350; easing.type: Easing.OutCubic } }
                        }
                    }
                }
            }
        }

        // ── memory ──
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Label { text: "Memory"; color: Theme.dim; font.pixelSize: 13; font.weight: Font.DemiBold }
                Item { Layout.fillWidth: true }
                Label {
                    color: Theme.dim
                    font.pixelSize: 13
                    text: SysInfo.fmtKB(SysInfo.memUsed) + " of " + SysInfo.fmtKB(SysInfo.memTotal)
                }
            }
            Bar {
                value: SysInfo.memTotal > 0 ? SysInfo.memUsed / SysInfo.memTotal : 0
                tint: value > 0.9 ? Theme.warn : value > 0.75 ? Theme.amber : Theme.accent
            }
            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 28
                rowSpacing: 8
                Repeater {
                    model: root.memStats
                    ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        spacing: 1
                        Label { Layout.fillWidth: true; text: modelData.v; font.pixelSize: 14 }
                        Label { Layout.fillWidth: true; text: modelData.k; font.pixelSize: 12; color: Theme.dim }
                    }
                }
            }
            Label {
                Layout.fillWidth: true
                visible: SysInfo.topMem.length > 0
                color: Theme.dim
                font.pixelSize: 12
                text: "Most memory:  " + SysInfo.topMem.map(t => t.name + " " + t.pct.toFixed(1) + "%").join("    ")
            }
        }

        // ── temperatures ──
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            Label { text: "Temperatures"; color: Theme.dim; font.pixelSize: 13; font.weight: Font.DemiBold }
            Label {
                visible: SysInfo.temps.length === 0
                text: SysInfo.cpuReady ? "No temperature sensors found" : "Reading sensors…"
                color: Theme.dim
                font.pixelSize: 13
            }
            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 28
                rowSpacing: 6
                Repeater {
                    model: SysInfo.temps
                    RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Label { Layout.fillWidth: true; text: modelData.name; color: Theme.dim; font.pixelSize: 13 }
                        Label { text: SysInfo.fmtTemp(modelData.value); color: root.tempColor(modelData.value); font.pixelSize: 14 }
                    }
                }
            }
        }

        // ── storage ──
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8
            RowLayout {
                Layout.fillWidth: true
                Label { text: "Storage"; color: Theme.dim; font.pixelSize: 13; font.weight: Font.DemiBold }
                Item { Layout.fillWidth: true }
                Label {
                    color: Theme.dim
                    font.pixelSize: 13
                    text: SysInfo.fmtKB(SysInfo.diskUsed) + " of " + SysInfo.fmtKB(SysInfo.diskTotal)
                }
            }
            Bar {
                value: SysInfo.diskTotal > 0 ? SysInfo.diskUsed / SysInfo.diskTotal : 0
                tint: value > 0.92 ? Theme.warn : value > 0.8 ? Theme.amber : Theme.accent
            }
        }

        // ── battery ──
        RowLayout {
            Layout.fillWidth: true
            visible: Bat.present
            Label { text: "Battery"; color: Theme.dim; font.pixelSize: 13; font.weight: Font.DemiBold }
            Item { Layout.fillWidth: true }
            Label {
                color: Theme.dim
                font.pixelSize: 13
                text: {
                    const parts = [Bat.pct + "%", Bat.stateText]
                    if (Bat.etaSec > 0) parts.push(SysInfo.fmtDur(Bat.etaSec) + (Bat.charging ? " to full" : " left"))
                    if (Bat.watts > 0.1) parts.push(Bat.watts.toFixed(1) + " W")
                    return parts.filter(p => p !== "").join("  ·  ")
                }
            }
        }
    }
}
