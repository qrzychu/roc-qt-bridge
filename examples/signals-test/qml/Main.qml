import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// The watcher writes down what it hears (see main.roc).
ApplicationWindow {
    width: 1000
    height: 400
    visible: true
    title: "Signals"

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        Row {
            spacing: 6
            Button { text: "Add"; onClicked: Board.add() }
            Button { text: "Remove first"; onClicked: Board.removeFirst() }
            Button { text: "Watch first"; onClicked: Board.watch(0) }
            Button { text: "Watch second"; onClicked: Board.watch(1) }
            Button { text: "Toggle first"; onClicked: Board.toggle(0) }
            Button { text: "Toggle second"; onClicked: Board.toggle(1) }
            Button { text: "Toggle and flash first"; onClicked: Board.toggleAndFlash(0) }
        }
        Row {
            spacing: 6
            // A write to the lamp's prop, as to a C++ object's.
            Button { text: "Level first"; onClicked: Board.first.level = 7 }
            Button { text: "Tick"; onClicked: Clock.tick() }
            Button { text: "Bump lonely"; onClicked: Lonely.bump() }
        }
        Label { text: "log: " + Watcher.log; Accessible.name: text }
        Label { text: "lamps: " + Board.count; Accessible.name: text }
        Label { text: "board heard: " + Board.heard; Accessible.name: text }
        Label { text: "blinks: " + (Board.first ? Board.first.blinks : "none"); Accessible.name: text }
        Label { text: "lonely: " + Lonely.count; Accessible.name: text }
    }
}
