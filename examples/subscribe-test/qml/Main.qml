import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// The items tell the board that made them (see main.roc).
ApplicationWindow {
    width: 1000
    height: 400
    visible: true
    title: "Subscribe"

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        Row {
            spacing: 6
            Button { text: "Add"; onClicked: Board.add() }
            Button { text: "Toggle first"; onClicked: Board.toggleFirst() }
            Button { text: "Rename first"; onClicked: Board.renameFirst("x") }
            Button { text: "Rename first quietly"; onClicked: Board.renameFirst("quiet") }
            Button { text: "Bump first"; onClicked: Board.bumpFirst() }
            Button { text: "Ping first"; onClicked: Board.pingFirst() }
            Button { text: "Delete first"; onClicked: Board.deleteFirst() }
        }
        Row {
            spacing: 6
            Button { text: "Drop first"; onClicked: Board.dropFirst() }
            Button { text: "Toggle dropped"; onClicked: Board.toggleDropped() }
        }
        Label { text: "log: " + Board.log; Accessible.name: text }
        Label { text: "rows: " + Board.rows; Accessible.name: text }
        Label { text: "objects: " + ItemModel.count; Accessible.name: text }
    }
}
