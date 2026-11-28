import QtQuick
import QtQuick.Layouts

Page {
    id: root
    required property var host
    property bool syncing: false
    wantW: 512
    wantH: col.implicitHeight + 42

    function syncFromHost() {
        if (!root.host || noteEditor.activeFocus) return
        syncing = true
        noteEditor.text = root.host.notesText || ""
        syncing = false
    }

    onShownChanged: if (shown) syncFromHost()

    Connections {
        target: root.host
        function onNotesTextChanged() { root.syncFromHost() }
    }

    ColumnLayout {
        id: col
        anchors.horizontalCenter: parent.horizontalCenter
        y: 20
        width: root.wantW - 44
        spacing: 12

        PageHeader { Layout.fillWidth: true; title: "Notes"; onBack: root.back() }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 174
            radius: 18
            color: Theme.surface
            clip: true

            Flickable {
                id: noteFlick
                anchors.fill: parent
                anchors.margins: 13
                clip: true
                contentWidth: width
                contentHeight: noteEditor.contentHeight
                boundsBehavior: Flickable.StopAtBounds

                TextEdit {
                    id: noteEditor
                    width: noteFlick.width
                    height: Math.max(noteFlick.height, contentHeight)
                    text: ""
                    wrapMode: TextEdit.Wrap
                    color: Theme.fg
                    selectionColor: Theme.accentDim
                    selectedTextColor: Theme.fg
                    font.family: Theme.font
                    // Larger note text for easier reading.
                    font.pixelSize: 16
                    selectByMouse: true
                    cursorVisible: activeFocus
                    onTextChanged: {
                        if (!root.syncing && root.host) root.host.saveNotes(text)
                    }
                    Label {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        visible: noteEditor.text.length === 0 && !noteEditor.activeFocus
                        text: "Write a quick note…"
                        color: Theme.dim
                        font.pixelSize: 15
                    }
                }
            }
        }

        Label {
            Layout.fillWidth: true
            text: "Saved automatically on this device"
            color: Theme.dim
            font.pixelSize: 12
        }
    }
}
