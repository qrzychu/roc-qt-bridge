import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ItemDelegate {
    id: root

    required property QtObject todo
    property bool selected: false
    readonly property string shownTitle: root.todo.title.length > 0 ? root.todo.title : qsTr("(untitled)")

    signal removeRequested()

    highlighted: selected
    // The names are for the UI tests and screen readers.
    Accessible.name: "select " + shownTitle

    contentItem: RowLayout {
        spacing: 8

        CheckBox {
            checked: root.todo.done
            onToggled: root.todo.done = checked
            Accessible.name: root.shownTitle
        }

        Label {
            Layout.fillWidth: true
            text: root.shownTitle
            elide: Text.ElideRight
            font.strikeout: root.todo.done
            opacity: root.todo.done ? 0.5 : 1.0
        }

        ToolButton {
            text: "✕"
            onClicked: root.removeRequested()
            ToolTip.visible: hovered
            ToolTip.text: qsTr("Remove")
            Accessible.name: "remove " + root.shownTitle
        }
    }
}
