import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// Todos is the whole app: one Roc object (main.roc). `Todos.items` are plain
// records, one per row, shown by TodoRow.qml, which calls Todos with the id.
ApplicationWindow {
    width: 400
    height: 420
    visible: true
    title: "test"

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12

        // Todos.draft is writable: each keystroke assigns it, Roc validates
        // it synchronously, and draft_error / can_add update before the next
        // key. Roc can also refuse an edit (over 40 characters); the field
        // then snaps back to Todos.draft through its binding.
        RowLayout {
            Layout.fillWidth: true
            TextField {
                id: input
                Layout.fillWidth: true
                placeholderText: "Type a todo"
                Accessible.name: "new todo"
                text: Todos.draft
                onTextEdited: Todos.draft = text
                onAccepted: Todos.add()
            }
            Button {
                text: "Add"
                enabled: Todos.can_add
                onClicked: Todos.add()
            }
        }
        Label {
            visible: Todos.draft_error !== ""
            text: Todos.draft_error
            color: "firebrick"
            Accessible.name: "draft error: " + text
        }

        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: Todos.items
            delegate: TodoRow { width: ListView.view.width }
        }

        // The details: the description of the todo shown, if there is one.
        // It is writable: `Todos.description = text` sets the shown todo's.
        TextArea {
            id: description
            Layout.fillWidth: true
            visible: Todos.details_shown
            placeholderText: "Anything to add?"
            Accessible.name: "details text"
            text: Todos.description
            onTextChanged: if (visible && text !== Todos.description) Todos.description = text
        }

        RowLayout {
            Label { text: Todos.remaining + " remaining"; Accessible.name: text }
            Item { Layout.fillWidth: true }
            Button { text: "Mark all done"; onClicked: Todos.markAllDone() }
            Button { text: "Clear done"; onClicked: Todos.clearDone() }
        }
    }
}
