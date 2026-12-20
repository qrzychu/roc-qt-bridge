import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// A combo box with its name above it. It shows the options and sends the tag
// at the same place, the option itself if there are no tags.
ColumnLayout {
    id: choice

    required property string label
    required property list<string> options
    property list<string> tags: options
    required property string value
    signal picked(string value)

    spacing: 4

    Label { text: choice.label; font.pixelSize: 12 }
    ComboBox {
        Layout.fillWidth: true
        Accessible.name: choice.label
        model: choice.options
        currentIndex: choice.tags.indexOf(choice.value)
        onActivated: index => choice.picked(choice.tags[index])
    }
}
