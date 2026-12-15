import QtQuick
import QtQuick.Controls.FluentWinUI3

// A combo box for keys: shows the label of `current`, and says which key was
// chosen. What it shows afterwards is up to Roc.
ComboBox {
    id: choice

    required property var options // [{ key, label }]
    required property string current
    signal chosen(string key)

    function show() { currentIndex = options.findIndex(option => option.key === current) }

    textRole: "label"
    model: options
    onActivated: index => { chosen(options[index].key); show() }
    onCurrentChanged: show()
    onOptionsChanged: Qt.callLater(show)
    Component.onCompleted: show()
}
