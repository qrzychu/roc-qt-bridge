import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

ColumnLayout {
    spacing: 8

    RowLayout {
        Accessible.role: Accessible.Grouping
        Accessible.name: "Preview format"
        RadioButton { objectName: "text"; text: "Text"; checked: true }
        RadioButton { id: hex; objectName: "hex"; text: "Hex" }
    }
    Contents {
        Layout.fillWidth: true
        Layout.fillHeight: true
        wrapMode: hex.checked ? TextEdit.WrapAnywhere : TextEdit.Wrap
        text: hex.checked ? Inspector.hex : Inspector.text
    }
    Label {
        visible: Inspector.more
        text: hex.checked ? "The first 256 bytes" : "The first 64 KB"
        opacity: 0.7
    }
}
