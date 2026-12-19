import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import TodoApp

ItemDelegate {
    id: root

    required property Todo todo
    property bool selected: false

    signal removeRequested()

    highlighted: selected

    contentItem: RowLayout {
        spacing: 8

        CheckBox {
            checked: root.todo.done
            onToggled: root.todo.done = checked
        }

        Label {
            Layout.fillWidth: true
            text: root.todo.title.length > 0 ? root.todo.title : qsTr("(untitled)")
            elide: Text.ElideRight
            font.strikeout: root.todo.done
            opacity: root.todo.done ? 0.5 : 1.0
        }

        ToolButton {
            text: "✕"
            onClicked: root.removeRequested()
            ToolTip.visible: hovered
            ToolTip.text: qsTr("Remove")
        }
    }
}
