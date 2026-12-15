import QtQuick
import QtQuick.Controls.FluentWinUI3

// The text of a file, to read and copy.
ScrollView {
    property alias text: area.text
    property alias wrapMode: area.wrapMode

    TextArea {
        id: area
        readOnly: true
        wrapMode: TextEdit.Wrap
        verticalAlignment: TextEdit.AlignTop
        textFormat: TextEdit.PlainText
        font.family: "Consolas"
        Accessible.name: "Contents"
    }
}
