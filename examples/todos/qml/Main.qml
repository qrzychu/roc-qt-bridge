import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Todos.items is a native list model: one row per Roc record, one role per
// field (`model.id`, `model.title`, `model.done`). Roc sends only changed
// props; the model diffs the rows, so toggling one todo updates one row.
ApplicationWindow {
    width: 400
    height: 420
    visible: true
    title: "test"

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12

        // Todos.draft is writable: each keystroke assigns it, Roc validates
        // it synchronously, and draft_error / can_add update before the next
        // key. Roc can also refuse an edit (over 40 characters); the field
        // then snaps back to Todos.draft through its binding.
        RowLayout {
            Layout.fillWidth: true
            TextField {
                id: input
                Layout.fillWidth: true
                placeholderText: "What needs doing?"
                Accessible.name: "new todo"
                text: Todos.draft
                onTextEdited: Todos.draft = text
                onAccepted: Todos.send("Add")
            }
            Button {
                text: "Add todo"
                enabled: Todos.can_add
                onClicked: Todos.send("Add")
            }
        }
        Label {
            visible: Todos.draft_error !== ""
            text: Todos.draft_error
            color: "firebrick"
            Accessible.name: "draft error: " + text
        }

        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: Todos.items
            delegate: RowLayout {
                width: ListView.view.width
                CheckBox {
                    checked: model.done
                    text: model.title
                    Accessible.name: model.title + (model.done ? " (done)" : "")
                    onClicked: Todos.send("Toggle", model.id)
                }
                Item { Layout.fillWidth: true }
                Button { text: "x"; Accessible.name: "remove " + model.title; onClicked: Todos.send("Remove", model.id) }
            }
        }

        RowLayout {
            Label { text: Todos.remaining + " remaining"; Accessible.name: text }
            Item { Layout.fillWidth: true }
            Button { text: "Clear done"; onClicked: Todos.send("ClearDone") }
        }
    }
}
