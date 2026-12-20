import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// Shelf.books is a list of Book objects; Shelf.selected is one, or null.
ApplicationWindow {
    id: window
    width: 1000
    height: 500
    visible: true
    title: "Object props"

    // Each delegate takes the next number when it is made: a row that moves
    // and keeps its delegate keeps its number.
    property int delegatesMade: 0

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        Row {
            spacing: 6
            Button { text: "Add"; onClicked: Shelf.add() }
            Button { text: "Select none"; onClicked: Shelf.selectNone() }
            Button { text: "Choose none"; onClicked: Shelf.chosen = null }
            Button { text: "Remove selected"; onClicked: Shelf.removeSelected() }
            Button { text: "Move last first"; onClicked: Shelf.moveLastFirst() }
        }
        Label { text: "selected: " + (Shelf.selected ? Shelf.selected.title : "none"); Accessible.name: text }
        Label { text: "books: " + Shelf.count; Accessible.name: text }
        Label { text: "objects: " + BookModel.count; Accessible.name: text }
        Label { text: "toggles: " + Shelf.toggles; Accessible.name: text }
        Label { text: "read changes: " + Shelf.read_changes; Accessible.name: text }
        Label { text: "delegates made: " + window.delegatesMade; Accessible.name: text }
        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: Shelf.books
            delegate: RowLayout {
                id: row
                required property Book modelData
                required property int index
                property int born: 0
                Component.onCompleted: { window.delegatesMade += 1; born = window.delegatesMade }
                Label {
                    text: "row " + row.index + ": " + row.modelData.title + (row.modelData.read ? " read" : "") + " #" + row.born
                    Accessible.name: text
                }
                Button { text: "Toggle " + row.modelData.title; onClicked: row.modelData.toggle() }
                Button { text: "Rename " + row.modelData.title; onClicked: row.modelData.rename(row.modelData.title + "x") }
                Button { text: "Select " + row.modelData.title; onClicked: Shelf.select(row.modelData) }
                Button { text: "Choose " + row.modelData.title; onClicked: Shelf.chosen = row.modelData }
                // A write to the object's prop, as to a C++ object's.
                Button { text: "Mark " + row.modelData.title + " read"; onClicked: row.modelData.read = true }
            }
        }
    }
}
