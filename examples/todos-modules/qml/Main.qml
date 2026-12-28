import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// Todos is the list, and each todo is an object of its own: TodoItemModel has
// them all, one per row, shown by TodoRow.qml. Both are Roc objects (Todos.roc, TodoItem.roc).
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
            model: TodoItemModel
            delegate: TodoRow { width: ListView.view.width }
        }

        // The details: an object of its own (`Todos.details`), showing one todo
        // or none (`todo` is null). The text is the todo's own `description`.
        TextArea {
            id: description
            readonly property TodoItem todo: Todos.details ? Todos.details.todo : null
            Layout.fillWidth: true
            visible: todo !== null
            placeholderText: "Anything to add?"
            Accessible.name: "details text"
            text: todo ? todo.description : ""
            onTextChanged: if (todo && text !== todo.description) todo.description = text
        }

        RowLayout {
            Label { text: Todos.remaining + " remaining"; Accessible.name: text }
            Item { Layout.fillWidth: true }
            Button { text: "Mark all done"; onClicked: Todos.markAllDone() }
            Button { text: "Clear done"; onClicked: Todos.clearDone() }
        }
    }
}
