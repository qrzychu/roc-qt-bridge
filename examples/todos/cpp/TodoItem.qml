import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// A row: the delegate behind it selects the todo, the controls on top of it
// change the todo. They are side by side, not inside the delegate, so that the
// UI tests and screen readers see each of them.
Item {
    id: root

    required property QtObject todo
    property bool selected: false
    // The todo is null for a moment when it is removed, until the row goes too.
    readonly property bool done: !!root.todo && root.todo.done
    readonly property string shownTitle: root.todo && root.todo.title.length > 0 ? root.todo.title : qsTr("(untitled)")

    signal clicked()
    signal removeRequested()

    implicitHeight: Math.max(row.implicitHeight, background.implicitHeight)

    ItemDelegate {
        id: background
        anchors.fill: parent
        highlighted: root.selected
        onClicked: root.clicked()
        Accessible.name: "select " + root.shownTitle
    }

    RowLayout {
        id: row
        anchors.fill: parent
        anchors.leftMargin: background.leftPadding
        anchors.rightMargin: background.rightPadding
        spacing: 8

        CheckBox {
            checked: root.done
            onToggled: root.todo.done = checked
            Accessible.name: root.shownTitle
        }

        Label {
            Layout.fillWidth: true
            text: root.shownTitle
            elide: Text.ElideRight
            font.strikeout: root.done
            opacity: root.done ? 0.5 : 1.0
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
