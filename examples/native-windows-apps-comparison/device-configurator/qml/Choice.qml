import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// A combo box with its name above it.
ColumnLayout {
    id: choice

    required property string label
    required property list<string> options
    required property string value
    signal picked(string value)

    spacing: 4

    Label { text: choice.label; font.pixelSize: 12 }
    ComboBox {
        Layout.fillWidth: true
        Accessible.name: choice.label
        model: choice.options
        currentIndex: choice.options.indexOf(choice.value)
        onActivated: choice.picked(currentText)
    }
}
