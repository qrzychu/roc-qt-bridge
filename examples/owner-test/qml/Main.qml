import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// EXPERIMENT: the items report to the board whose address is in their state.
ApplicationWindow {
    width: 600
    height: 400
    visible: true
    title: "Owner"

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        Row {
            spacing: 6
            Button { text: "Add"; onClicked: Board.add() }
            Button { text: "Poke first"; onClicked: Board.pokeFirst() }
            Button { text: "Remove first"; onClicked: Board.removeFirst() }
        }
        Label { text: "rows: " + Board.rows; Accessible.name: text }
        Label { text: "poked: " + Board.poked; Accessible.name: text }
        Label { text: "objects: " + ItemModel.count; Accessible.name: text }
    }
}
