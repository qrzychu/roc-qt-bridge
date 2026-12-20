import QtQuick
import QtQuick.Controls.FluentWinUI3

// EXPERIMENT (owning-research): see main.roc.
ApplicationWindow {
    width: 400
    height: 200
    visible: true
    title: "View bench"

    Column {
        Button { text: "Run 10000"; onClicked: Bench.run(10000) }
        Button { text: "Run 100000"; onClicked: Bench.run(100000) }
        Label { text: "done: " + Bench.done; Accessible.name: text }
    }
}
