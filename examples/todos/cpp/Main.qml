import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import TodoApp

ApplicationWindow {
    id: window
    width: 900
    height: 560
    visible: true
    title: qsTr("Todos")

    MainViewModel { id: vm }

    function addFromInput() {
        vm.addTodo(newTitle.text)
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
            model: vm.todos

            // `todo` here is TodoItem's required property, filled from the model's "todo" role
            delegate: TodoItem {
                width: ListView.view.width
                selected: todo === vm.selected
                onClicked: vm.selected = todo
                onRemoveRequested: vm.removeTodo(todo)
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
            todo: vm.selected
        }
    }

    footer: ToolBar {
        RowLayout {
            anchors.fill: parent
            anchors.margins: 8

            Label {
                text: qsTr("Done: %1").arg(vm.doneCount)
            }
            Label {
                text: qsTr("Pending: %1").arg(vm.pendingCount)
            }
            Item { Layout.fillWidth: true }
            Label {
                text: qsTr("Total: %1").arg(vm.todos.count)
                opacity: 0.6
            }
        }
    }
}
