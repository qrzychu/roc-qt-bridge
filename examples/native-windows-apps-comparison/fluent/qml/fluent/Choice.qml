import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// A ComboBox with a label. `options` is a list of { key, label }; `key` stays
// what the app says: change it when `chosen`.
FieldFrame {
    id: choice

    property var options: []
    property string key

    signal chosen(string key)

    function indexOfKey() { return options.findIndex(option => option.key === key) }

    ComboBox {
        id: box
        Layout.fillWidth: true
        Layout.preferredWidth: 120
        Accessible.name: choice.label
        model: choice.options
        textRole: "label"
        valueRole: "key"
        currentIndex: choice.indexOfKey()
        onActivated: index => {
            choice.chosen(choice.options[index].key)
            currentIndex = Qt.binding(() => choice.indexOfKey())
        }
    }
}
