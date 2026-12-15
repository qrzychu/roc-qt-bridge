import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// The name, size and kind of a file.
ColumnLayout {
    id: heading

    required property string name
    required property string size
    property string kind

    spacing: 2

    Label {
        Layout.fillWidth: true
        text: heading.name
        textFormat: Text.PlainText
        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        font { pixelSize: 16; weight: Font.DemiBold }
    }
    RowLayout {
        spacing: 12
        Label { text: heading.size; opacity: 0.7 }
        Label { text: heading.kind; opacity: 0.7; visible: text !== "" }
    }
}
