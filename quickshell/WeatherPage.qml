import QtQuick
import QtQuick.Layouts

Page {
    id: root

    wantW: 640
    wantH: Weather.ready ? col.implicitHeight + 48 : 160

    readonly property real gmin: Weather.days.length ? Math.min.apply(null, Weather.days.map(d => d.min)) : 0
    readonly property real gmax: Weather.days.length ? Math.max.apply(null, Weather.days.map(d => d.max)) : 1
    readonly property real span: Math.max(1, gmax - gmin)

    readonly property color rainColor: "#7fb7ff"

    // Temperature colour scale for the 7-day bars: cold blue, mild teal, warm yellow,
    // hot orange. Stops are in °C; Fahrenheit values are converted first.
    readonly property var tempStops: [
        { t: -5, c: Qt.color("#6fb1ff") },
        { t: 8,  c: Qt.color("#7fd0c0") },
        { t: 18, c: Qt.color("#f5d547") },
        { t: 30, c: Qt.color("#ff8a5c") }
    ]
    function tempColor(value) {
        const c = Theme.fahrenheit ? (Number(value) - 32) * 5 / 9 : Number(value)
        const s = tempStops
        if (isNaN(c) || c <= s[0].t) return s[0].c
        for (let i = 1; i < s.length; i++) {
            if (c <= s[i].t) {
                const k = (c - s[i - 1].t) / (s[i].t - s[i - 1].t)
                const a = s[i - 1].c
                const b = s[i].c
                return Qt.rgba(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k,
                               a.b + (b.b - a.b) * k, 1)
            }
        }
        return s[s.length - 1].c
    }

    // A soft panel: same fill and corner as the pills on the home page.
    // Children go straight into the inner column.
    component Card: Item {
        id: card
        default property alias content: inner.data
        property int pad: 14
        property int innerSpacing: 6

        Layout.fillWidth: true
        implicitHeight: inner.implicitHeight + pad * 2

        Rectangle {
            anchors.fill: parent
            radius: 16
            color: Qt.rgba(1, 1, 1, 0.06)
        }
        ColumnLayout {
            id: inner
            x: card.pad
            y: card.pad
            width: card.width - card.pad * 2
            spacing: card.innerSpacing
        }
    }

    Label {
        visible: !Weather.ready
        anchors.centerIn: parent
        horizontalAlignment: Text.AlignHCenter
        color: Theme.dim
        text: Weather.failed ? "Can't reach the weather service.\nRetrying in a minute." : "Loading weather…"
    }

    ColumnLayout {
        id: col
        visible: Weather.ready
        anchors.horizontalCenter: parent.horizontalCenter
        y: 24
        width: root.wantW - 56
        spacing: 14

        // ── header ──
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            PageHeader { Layout.fillWidth: true; title: Weather.place || "Weather"; onBack: root.back() }
            Label {
                visible: !!Weather.updated
                text: Weather.updated ? "Updated " + Qt.formatTime(Weather.updated, "HH:mm") : ""
                color: Theme.dim
                font.pixelSize: 12
            }
            Btn { glyph: "\uf021"; size: 13; active: Weather.loading; onClicked: Weather.refresh() }
        }

        // ── now ──
        // Icon and temperature on the left, condition and feels-like beside them,
        // today's range on the right.
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 6
            Layout.rightMargin: 6
            spacing: 14

            Label {
                Layout.preferredWidth: 52
                horizontalAlignment: Text.AlignHCenter
                text: Weather.glyph(Weather.cur.code, Weather.night)
                font.family: Theme.iconFont
                font.pixelSize: 42
                color: Weather.tint(Weather.cur.code, Weather.night)
            }
            Label {
                text: Weather.cur.temp + "°"
                font.pixelSize: 56
                font.weight: Font.Light
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 6
                Layout.alignment: Qt.AlignVCenter
                spacing: 3
                Label {
                    Layout.fillWidth: true
                    text: Weather.cur.desc
                    font.pixelSize: 18
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Label {
                    Layout.fillWidth: true
                    text: "Feels like " + Weather.cur.feels + "°"
                    color: Theme.dim
                    font.pixelSize: 13
                }
            }
            GridLayout {
                Layout.alignment: Qt.AlignVCenter
                columns: 2
                columnSpacing: 14
                rowSpacing: 4
                Label { text: "High"; color: Theme.dim; font.pixelSize: 12 }
                Label {
                    Layout.alignment: Qt.AlignRight
                    text: Weather.today.max + "°"
                    font.pixelSize: 15
                    font.weight: Font.Medium
                }
                Label { text: "Low"; color: Theme.dim; font.pixelSize: 12 }
                Label {
                    Layout.alignment: Qt.AlignRight
                    text: Weather.today.min + "°"
                    font.pixelSize: 15
                    font.weight: Font.Medium
                }
            }
        }

        // ── next 24 hours, every 2 hours ──
        // Equal-width cells; the current hour sits on a tinted pill.
        Card {
            pad: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 0

                Repeater {
                    model: Weather.hours
                    delegate: Item {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: hourColumn.implicitHeight + 16

                        Rectangle {
                            anchors.fill: parent
                            radius: 11
                            color: Theme.accent
                            opacity: 0.16
                            visible: modelData.isNow
                        }

                        ColumnLayout {
                            id: hourColumn
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.topMargin: 8
                            spacing: 4

                            Label {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: modelData.isNow ? "Now" : String(modelData.hour).padStart(2, "0") + ":00"
                                font.pixelSize: 11
                                font.weight: modelData.isNow ? Font.DemiBold : Font.Normal
                                color: modelData.isNow ? Theme.fg : Theme.dim
                            }
                            Label {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: Weather.glyph(modelData.code, !modelData.isDay)
                                font.family: Theme.iconFont
                                font.pixelSize: 18
                                color: Weather.tint(modelData.code, !modelData.isDay)
                            }
                            Label {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: modelData.temp + "°"
                                font.pixelSize: 14
                                font.weight: Font.Medium
                            }
                            Label {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: modelData.rain >= 10 ? modelData.rain + "%" : "\u00a0"
                                font.pixelSize: 10
                                color: root.rainColor
                            }
                        }
                    }
                }
            }
        }

        // ── 7-day forecast ──
        // One bar per day on a shared scale, coloured from its low to its high.
        // Today's bar carries a white dot at the current temperature.
        Card {
            pad: 14
            innerSpacing: 0

            Repeater {
                model: Weather.days
                delegate: Item {
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34

                    RowLayout {
                        anchors.fill: parent
                        spacing: 12

                        Label {
                            Layout.preferredWidth: 76
                            text: Weather.dayLabel(index, modelData.date)
                            font.pixelSize: 13
                            font.weight: index === 0 ? Font.DemiBold : Font.Normal
                        }
                        Label {
                            Layout.preferredWidth: 22
                            horizontalAlignment: Text.AlignHCenter
                            text: Weather.glyph(modelData.code, false)
                            font.family: Theme.iconFont
                            font.pixelSize: 16
                            color: Weather.tint(modelData.code, false)
                        }
                        Label {
                            Layout.preferredWidth: 32
                            text: modelData.rain >= 10 ? modelData.rain + "%" : ""
                            font.pixelSize: 11
                            color: root.rainColor
                        }
                        Label {
                            Layout.preferredWidth: 30
                            horizontalAlignment: Text.AlignRight
                            text: modelData.min + "°"
                            color: Theme.dim
                            font.pixelSize: 13
                        }
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 6
                            Layout.alignment: Qt.AlignVCenter

                            Rectangle { anchors.fill: parent; radius: 3; color: Theme.faint }
                            Rectangle {
                                x: parent.width * (modelData.min - root.gmin) / root.span
                                width: Math.max(10, parent.width * (modelData.max - modelData.min) / root.span)
                                height: parent.height
                                radius: 3
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0; color: root.tempColor(modelData.min) }
                                    GradientStop { position: 1; color: root.tempColor(modelData.max) }
                                }
                            }
                            // where the temperature is right now
                            Rectangle {
                                visible: index === 0
                                width: 10
                                height: 10
                                radius: 5
                                anchors.verticalCenter: parent.verticalCenter
                                x: Math.max(0, Math.min(parent.width - width,
                                       parent.width * (Number(Weather.cur.temp) - root.gmin) / root.span - width / 2))
                                color: Theme.fg
                                border.width: 2
                                border.color: Qt.rgba(0, 0, 0, 0.6)
                            }
                        }
                        Label {
                            Layout.preferredWidth: 30
                            text: modelData.max + "°"
                            font.pixelSize: 13
                            font.weight: Font.Medium
                        }
                    }
                }
            }
        }
    }
}
