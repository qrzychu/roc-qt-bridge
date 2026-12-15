import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// One todo in the list. `modelData` is its own Roc object (`qt_todo_item` in
// main.roc), so this talks to it directly, without an id.
ColumnLayout {
    id: row

    required property TodoItem modelData

    RowLayout {
        CheckBox {
            checked: row.modelData.done
            text: row.modelData.title
            Accessible.name: row.modelData.title + (row.modelData.done ? " (done)" : "")
            onClicked: row.modelData.done = checked
        }
        Item { Layout.fillWidth: true }
        Button {
            text: "Details"
            Accessible.name: "details of " + row.modelData.title
            onClicked: row.modelData.toggleDetails()
        }
        Button {
            text: "x"
            Accessible.name: "remove " + row.modelData.title
            onClicked: row.modelData.delete()
        }
    }
    TextArea {
        Layout.fillWidth: true
        visible: row.modelData.open
        placeholderText: "Anything to add?"
        Accessible.name: "details text"
        text: row.modelData.details
        onTextChanged: if (text !== row.modelData.details) row.modelData.details = text
    }
}
