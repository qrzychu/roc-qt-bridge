import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// A text field with its label and note. `text` stays what the app says: give it
// the new text when `edited`, and whatever it makes of that is shown.
FieldFrame {
    id: input

    property string text
    property alias placeholderText: field.placeholderText
    property alias echoMode: field.echoMode

    signal edited(string text)
    signal accepted
    signal finished

    TextField {
        id: field
        Layout.fillWidth: true
        Layout.preferredWidth: 120
        Layout.preferredHeight: 32
        Accessible.name: input.label
        text: input.text
        onTextEdited: {
            input.edited(text)
            if (text !== input.text)
                text = Qt.binding(() => input.text)
        }
        onAccepted: input.accepted()
        onEditingFinished: input.finished()
    }
}
