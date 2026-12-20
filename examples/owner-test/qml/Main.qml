import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// The items report to the board whose address is in their state.
ApplicationWindow {
    width: 1000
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
            Button { text: "Add pair"; onClicked: Board.addPair() }
            Button { text: "Poke first partner"; onClicked: Board.pokeFirstPartner() }
            Button { text: "Remove pairs"; onClicked: Board.removePairs() }
        }
        Label { text: "rows: " + Board.rows; Accessible.name: text }
        Label { text: "poked: " + Board.poked; Accessible.name: text }
        Label { text: "objects: " + ItemModel.count; Accessible.name: text }
        Label { text: "partners: " + PartnerModel.count; Accessible.name: text }
        Label { text: "pairs: " + Board.pairs; Accessible.name: text }
    }
}
