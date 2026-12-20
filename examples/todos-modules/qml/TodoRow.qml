import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// One todo in the list. `modelData` is its own Roc object (`TodoItem.qt` in
// TodoItem.roc), so this talks to it directly, without an id. The row is
// highlighted while the details show this todo (`showing`).
Rectangle {
    id: row

    required property TodoItem modelData

    implicitHeight: line.implicitHeight
    color: row.modelData.showing ? palette.highlight : "transparent"

    RowLayout {
        id: line
        anchors.fill: parent

        CheckBox {
            checked: row.modelData.done
            text: row.modelData.title
            Accessible.name: row.modelData.title + (row.modelData.done ? " (done)" : "")
            onClicked: row.modelData.done = checked
        }
        Item { Layout.fillWidth: true }
        Button {
            text: row.modelData.showing ? "Hide" : "Details"
            Accessible.name: (row.modelData.showing ? "hide details of " : "details of ") + row.modelData.title
            onClicked: row.modelData.toggleDetails()
        }
        Button {
            text: "x"
            Accessible.name: "remove " + row.modelData.title
            onClicked: row.modelData.delete()
        }
    }
}
