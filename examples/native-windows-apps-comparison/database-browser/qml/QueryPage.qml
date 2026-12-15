import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

ColumnLayout {
    id: page

    signal exportRequested

    spacing: 8

    RowLayout {
        Repeater {
            model: ["Events", "Summary", "Typed values", "Slow recursive query"]
            Button {
                required property string modelData
                flat: true
                text: modelData
                onClicked: Database.choosePreset(modelData)
            }
        }
    }
    TextArea {
        Layout.fillWidth: true
        Layout.preferredHeight: 84
        wrapMode: Text.Wrap
        font.family: "Consolas"
        Accessible.name: "SQL"
        text: Database.sql
        onTextChanged: if (text !== Database.sql) Database.sql = text
    }
    RowLayout {
        TextField {
            Layout.fillWidth: true
            placeholderText: "?1 · number, NULL, :text"
            Accessible.name: "Parameter ?1"
            text: Database.parameter
            onTextEdited: Database.parameter = text
        }
        Button { text: "Run"; highlighted: true; enabled: Database.can_run; onClicked: Database.run() }
        Button { text: "Cancel"; enabled: Database.running; onClicked: Database.cancel() }
        Button { text: "Save query"; onClicked: Database.save() }
    }
    RowLayout {
        Label { text: Database.page; Layout.rightMargin: 8 }
        Button { text: "Previous"; enabled: Database.earlier && !Database.running; onClicked: Database.previous() }
        Button { text: "Next"; enabled: Database.more && !Database.running; onClicked: Database.next() }
        Item { Layout.fillWidth: true }
        Button { text: "Export CSV"; enabled: Database.columns.count > 0; onClicked: page.exportRequested() }
    }

    // Wider than the page if there are many columns: scroll sideways.
    Flickable {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        contentWidth: Math.max(width, header.width)
        flickableDirection: Flickable.HorizontalFlick
        ScrollBar.horizontal: ScrollBar { }

        Row {
            id: header
            Repeater {
                model: Database.columns
                Cell {
                    required property string modelData
                    text: modelData
                    font.weight: Font.DemiBold
                }
            }
        }
        ListView {
            anchors { top: header.bottom; left: parent.left; right: parent.right }
            height: parent.height - header.height
            clip: true
            model: Database.rows
            ScrollBar.vertical: ScrollBar { }
            delegate: Row {
                id: row
                required property databaseRowsRow modelData
                Repeater {
                    model: row.modelData.cells
                    Cell {
                        required property string modelData
                        text: modelData
                    }
                }
            }
        }
    }
}
