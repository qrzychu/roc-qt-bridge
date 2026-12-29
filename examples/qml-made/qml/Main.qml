import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import Roc

// Counters that QML makes: each has its own state in Roc, found by its key.
ApplicationWindow {
    id: window
    width: 900
    height: 520
    visible: true
    title: "QML-made"

    property int rows: 3
    property bool extraShown: true

    // `step: 2` goes through the slot SetStep, as a later write does.
    Counter { id: apples; key: "apples"; step: 2 }
    // What it calls before Roc has it waits, and goes after.
    Counter { id: pears; key: "pears"; Component.onCompleted: increment() }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        Row {
            spacing: 6
            Button { text: "Apples +"; onClicked: apples.increment() }
            Button { text: "Pears +"; onClicked: pears.increment() }
            Button { text: "Step apples"; onClicked: apples.step = 5 }
            Button { text: "Rename apples"; onClicked: apples.key = "plums" }
            Label { text: "apples: " + apples.count + " step " + apples.step + " key " + apples.key; Accessible.name: text }
            Label { text: "pears: " + pears.count; Accessible.name: text }
        }
        Row {
            spacing: 6
            Button { text: "Fewer rows"; onClicked: window.rows = 2 }
            Button { text: "More rows"; onClicked: window.rows = 3 }
            Button { text: "Hide extra"; onClicked: window.extraShown = false }
            Button { text: "Show extra"; onClicked: window.extraShown = true }
            Button { text: "Poke all"; onClicked: Tally.pokeAll() }
        }
        Row {
            spacing: 6
            // Made from text, where qmllint doesn't see the missing key.
            Button { text: "Make keyless"; onClicked: Qt.createQmlObject("import Roc; Counter {}", window, "keyless.qml") }
            Button { text: "Make another apples"; onClicked: Qt.createQmlObject("import Roc; Counter { key: \"apples\" }", window, "twice.qml") }
        }
        Repeater {
            model: window.rows
            delegate: Row {
                id: row
                required property int index
                spacing: 6
                Counter { id: counter; key: "row-" + row.index; step: row.index + 1 }
                Button { text: "Row " + row.index + " +"; onClicked: counter.increment() }
                Label { text: "row " + row.index + ": " + counter.count; Accessible.name: text }
            }
        }
        Loader {
            active: window.extraShown
            sourceComponent: Row {
                spacing: 6
                Counter { id: extra; key: "extra" }
                Button { text: "Extra +"; onClicked: extra.increment() }
                Label { text: "extra: " + extra.count; Accessible.name: text }
            }
        }
        Label { text: "counters: " + CounterModel.count; Accessible.name: text }
        Label { text: "joined: " + Tally.joined; Accessible.name: text }
        Label { text: "poked: " + Tally.poked; Accessible.name: text }
        Item { Layout.fillHeight: true }
    }
}
