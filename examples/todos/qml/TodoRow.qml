import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// One todo in the list. The ListView fills each required property from the
// Roc record field with the same name (`Todo` in main.roc).
RowLayout {
    id: row

    required property int todo_id
    required property string title
    required property bool done

    CheckBox {
        checked: row.done
        text: row.title
        Accessible.name: row.title + (row.done ? " (done)" : "")
        onClicked: Todos.send("Toggle", row.todo_id)
    }
    Item { Layout.fillWidth: true }
    Button {
        text: "x"
        Accessible.name: "remove " + row.title
        onClicked: Todos.send("Remove", row.todo_id)
    }
}
