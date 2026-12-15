import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import "fluent"

// Ctrl+K: type to find a page, theme or setting, Enter to go there.
Flyout {
    id: commands

    shown: Gallery.commands_open
    onDismissed: Gallery.commands_open = false
    parent: Overlay.overlay
    x: Math.round((parent.width - width) / 2)
    y: 70
    width: Math.min(560, parent.width - 32)
    modal: true
    focus: true
    padding: 12
    onOpened: {
        list.currentIndex = 0
        search.forceActiveFocus()
    }

    contentItem: ColumnLayout {
        Accessible.role: Accessible.Dialog
        Accessible.name: "Command Palette"
        spacing: 8
        SearchBox {
            id: search
            Layout.fillWidth: true
            placeholderText: "Jump to a page, theme or setting"
            Accessible.name: "Command palette search"
            text: Gallery.command_query
            onEdited: text => {
                Gallery.command_query = text
                list.currentIndex = 0
            }
            Keys.onDownPressed: list.incrementCurrentIndex()
            Keys.onUpPressed: list.decrementCurrentIndex()
            onAccepted: if (list.currentItem) (list.currentItem as ItemDelegate).clicked()
        }
        ListView {
            id: list
            Layout.fillWidth: true
            Layout.preferredHeight: 360
            clip: true
            Accessible.name: "Commands"
            model: Gallery.commands
            section.property: "group"
            section.delegate: Caption { required property string section; padding: 8; text: section; font.weight: Font.DemiBold }
            ScrollBar.vertical: ScrollBar { }
            delegate: ItemDelegate {
                id: command
                required property galleryCommandsRow modelData
                required property int index
                readonly property string key: modelData.key
                width: list.width
                height: 40
                text: modelData.title
                highlighted: ListView.isCurrentItem
                onClicked: Gallery.runCommand(key)
                contentItem: RowLayout {
                    Label { text: command.text }
                    Caption { Layout.fillWidth: true; horizontalAlignment: Text.AlignRight; wrapMode: Text.NoWrap; elide: Text.ElideRight; text: command.modelData.detail }
                }
            }
            Caption { x: 12; y: 12; visible: list.count === 0; text: "Nothing found." }
        }
    }
}
