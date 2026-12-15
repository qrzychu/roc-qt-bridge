import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// One todo in the list. The type `todo` is `Todo` in main.roc, so `modelData` has
// all of its fields.
RowLayout {
    id: row

    required property todo modelData

    CheckBox {
        checked: row.modelData.done
        text: row.modelData.title
        Accessible.name: row.modelData.title + (row.modelData.done ? " (done)" : "")
        onClicked: Todos.toggle(row.modelData.todo_id)
    }
    Item { Layout.fillWidth: true }
    Button {
        text: "Details"
        Accessible.name: "details of " + row.modelData.title
        onClicked: TodoDetails.show(row.modelData)
    }
    Button {
        text: "x"
        Accessible.name: "remove " + row.modelData.title
        onClicked: Todos.remove(row.modelData.todo_id)
    }
}
