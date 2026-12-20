import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

ApplicationWindow {
    id: window
    width: 900
    height: 560
    visible: true
    title: qsTr("Todos")

    function addFromInput() {
        MainViewModel.addTodo(newTitle.text)
        newTitle.clear()
    }

    header: ToolBar {
        RowLayout {
            anchors.fill: parent
            anchors.margins: 6

            TextField {
                id: newTitle
                Layout.fillWidth: true
                placeholderText: qsTr("What needs doing?")
                onAccepted: window.addFromInput()
            }
            Button {
                text: qsTr("Add")
                enabled: newTitle.text.trim().length > 0
                onClicked: window.addFromInput()
            }
        }
    }

    SplitView {
        anchors.fill: parent

        ListView {
            id: list
            SplitView.preferredWidth: 320
            SplitView.minimumWidth: 200
            clip: true
            model: MainViewModel.todos

            // `todo` here is TodoItem's required property, filled from the model's "todo" role
            delegate: TodoItem {
                width: ListView.view.width
                selected: todo === MainViewModel.selected
                onClicked: MainViewModel.selected = todo
                onRemoveRequested: MainViewModel.removeTodo(todo)
            }

            Label {
                anchors.centerIn: parent
                visible: list.count === 0
                text: qsTr("Nothing to do 🎉")
                opacity: 0.6
            }
        }

        TodoDetails {
            SplitView.fillWidth: true
            todo: MainViewModel.selected
        }
    }

    footer: ToolBar {
        RowLayout {
            anchors.fill: parent
            anchors.margins: 8

            Label {
                text: qsTr("Done: %1").arg(MainViewModel.doneCount)
            }
            Label {
                text: qsTr("Pending: %1").arg(MainViewModel.pendingCount)
            }
            Item { Layout.fillWidth: true }
            Label {
                text: qsTr("Total: %1").arg(MainViewModel.todos.count)
                opacity: 0.6
            }
        }
    }
}
