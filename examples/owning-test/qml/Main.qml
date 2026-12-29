import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// EXPERIMENT (owning-research): buttons for the slots of main.roc, and what
// the state holds, as texts the UI tests read. "objects" is how many items
// the host has.
ApplicationWindow {
    width: 900
    height: 700
    visible: true
    title: "Owning"

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12

        Flow {
            Layout.fillWidth: true
            spacing: 6
            Button { text: "Add left"; onClicked: Board.addLeft() }
            Button { text: "Insert left front"; onClicked: Board.insertLeftFront() }
            Button { text: "Poke left first"; onClicked: Board.pokeLeftFirst() }
            Button { text: "Remove left first"; onClicked: Board.removeLeftFirst() }
            Button { text: "Poke and remove left first"; onClicked: Board.pokeAndRemoveLeftFirst() }
            Button { text: "Set left first"; onClicked: Board.setLeftFirst() }
            Button { text: "Rename left first"; onClicked: Board.renameLeftFirst() }
            Button { text: "Turn left"; onClicked: Board.turnLeft() }
            Button { text: "Map left"; onClicked: Board.mapLeft() }
            Button { text: "Replace left"; onClicked: Board.replaceLeft() }
            Button { text: "Clear left"; onClicked: Board.clearLeft() }
            Button { text: "Move to right"; onClicked: Board.moveToRight() }
            Button { text: "Remove right first"; onClicked: Board.removeRightFirst() }
            Button { text: "Remove left and fail"; onClicked: Board.removeLeftAndFail() }
            Button { text: "Add left and fail"; onClicked: Board.addLeftAndFail() }
            Button { text: "Cache add"; onClicked: Board.cacheAdd() }
            Button { text: "Cache poke and remove first"; onClicked: Board.cachePokeAndRemoveFirst() }
            Button { text: "Cache rename first"; onClicked: Board.cacheRenameFirst() }
            Button { text: "Cache replace first"; onClicked: Board.cacheReplaceFirst() }
            Button { text: "Cache remove two"; onClicked: Board.cacheRemoveTwo() }
            Button { text: "Cache load without first"; onClicked: Board.cacheLoadWithoutFirst() }
            Button { text: "Cache clear"; onClicked: Board.cacheClear() }
            Button { text: "Plain add"; onClicked: Board.plainAdd() }
            Button { text: "Plain slice first"; onClicked: Board.plainSliceFirst() }
            Button { text: "Plain drop first"; onClicked: Board.plainDropFirst() }
            Button { text: "Watch left"; onClicked: Board.watchLeft() }
            Button { text: "Keep and remove left first"; onClicked: Board.keepAndRemoveLeftFirst() }
            Button { text: "Poke kept"; onClicked: Board.pokeKept() }
        }

        Label { text: "left: " + Board.left; Accessible.name: text }
        Label { text: "right: " + Board.right; Accessible.name: text }
        Label { text: "cached: " + Board.cached; Accessible.name: text }
        Label { text: "plain: " + Board.plain; Accessible.name: text }
        Label { text: "poked: " + Board.poked; Accessible.name: text }
        Label { text: "measured: " + Board.measured; Accessible.name: text }
        Label { text: "made: " + Board.made; Accessible.name: text }
        Label { text: "version: " + Board.version; Accessible.name: text }
        Label { text: "objects: " + ItemModel.count; Accessible.name: text }
    }
}
