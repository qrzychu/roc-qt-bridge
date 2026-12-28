import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

Pane {
    id: root

    property QtObject todo: null

    Label {
        anchors.centerIn: parent
        visible: !root.todo
        text: qsTr("Select a todo to see its details")
        opacity: 0.6
    }

    ColumnLayout {
        anchors.fill: parent
        visible: !!root.todo
        spacing: 12

        TextField {
            Layout.fillWidth: true
            font.pixelSize: 20
            placeholderText: qsTr("Title")
            text: root.todo ? root.todo.title : ""
            // textEdited only fires on user input, so this never loops with the binding
            onTextEdited: root.todo.title = text
        }

        CheckBox {
            text: qsTr("Done")
            checked: root.todo ? root.todo.done : false
            onToggled: root.todo.done = checked
        }

        Label {
            text: qsTr("Description")
            font.bold: true
        }

        ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true

            TextArea {
                placeholderText: qsTr("Add some details…")
                Accessible.name: "description"
                wrapMode: TextEdit.Wrap
                text: root.todo ? root.todo.description : ""
                // TextArea has no textEdited signal; the equality check prevents
                // writing back the value that the binding itself just set
                onTextChanged: {
                    if (root.todo && text !== root.todo.description)
                        root.todo.description = text
                }
            }
        }
    }
}
