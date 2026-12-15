import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// One todo in the list. roc-qt makes the type `todosItemsRow` from the Roc
// records in `Todos.items`, so `modelData` has every field of `Todo` in main.roc.
RowLayout {
    id: row

    required property todosItemsRow modelData

    CheckBox {
        checked: row.modelData.done
        text: row.modelData.title
        Accessible.name: row.modelData.title + (row.modelData.done ? " (done)" : "")
        onClicked: Todos.send("Toggle", row.modelData.todo_id)
    }
    Item { Layout.fillWidth: true }
    Button {
        text: "x"
        Accessible.name: "remove " + row.modelData.title
        onClicked: Todos.send("Remove", row.modelData.todo_id)
    }
}
