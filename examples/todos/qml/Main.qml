import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Todos.items is a native list model: one row per Roc record, one role per
// field (`todo_id`, `title`, `done`), shown by TodoRow.qml. Roc sends only changed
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
                placeholderText: "Type a todo"
                Accessible.name: "new todo"
                text: Todos.draft
                onTextEdited: Todos.draft = text
                onAccepted: Todos.add()
            }
            Button {
                text: "Add"
                enabled: Todos.can_add
                onClicked: Todos.add()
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
            delegate: TodoRow { width: ListView.view.width }
        }

        // Another Roc object: the todo whose details are open. Its `text` is
        // writable like Todos.draft, and each edit also ends up in Todos.items.
        ColumnLayout {
            visible: TodoDetails.open
            RowLayout {
                Label { text: "Details: " + TodoDetails.title; Accessible.name: text }
                Item { Layout.fillWidth: true }
                Button { text: "Close"; onClicked: TodoDetails.close() }
            }
            TextArea {
                Layout.fillWidth: true
                placeholderText: "Anything to add?"
                Accessible.name: "details text"
                text: TodoDetails.text
                onTextChanged: if (text !== TodoDetails.text) TodoDetails.text = text
            }
        }

        RowLayout {
            Label { text: Todos.remaining + " remaining"; Accessible.name: text }
            Item { Layout.fillWidth: true }
            Button { text: "Clear done"; onClicked: Todos.clearDone() }
        }
    }
}
