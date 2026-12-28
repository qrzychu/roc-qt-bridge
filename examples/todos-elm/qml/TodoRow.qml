import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// One todo in the list. `modelData` is a plain record from `Todos.items`
// (main.roc), so each change goes to Todos with the todo's id. The row is
// highlighted while the details show this todo (`showing`).
Rectangle {
    id: row

    required property todosItemsRow modelData

    implicitHeight: line.implicitHeight
    color: row.modelData.showing ? palette.highlight : "transparent"

    RowLayout {
        id: line
        anchors.fill: parent

        CheckBox {
            checked: row.modelData.done
            text: row.modelData.title
            Accessible.name: row.modelData.title + (row.modelData.done ? " (done)" : "")
            onClicked: Todos.setDone(row.modelData.id, checked)
        }
        Item { Layout.fillWidth: true }
        Button {
            text: row.modelData.showing ? "Hide" : "Details"
            Accessible.name: (row.modelData.showing ? "hide details of " : "details of ") + row.modelData.title
            onClicked: Todos.toggleDetails(row.modelData.id)
        }
        Button {
            text: "x"
            Accessible.name: "remove " + row.modelData.title
            onClicked: Todos.remove(row.modelData.id)
        }
    }
}
