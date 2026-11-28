import QtQuick
import QtQuick.Layouts

// Back button + page title. Put extra controls next to it in your own RowLayout.
RowLayout {
    id: root
    property string title
    signal back()
    spacing: 4

    Btn { glyph: "\uf104"; size: 18; implicitWidth: 32; implicitHeight: 32; onClicked: root.back() }
    Label { Layout.fillWidth: true; text: root.title; font.pixelSize: 16; font.weight: Font.DemiBold }
}
