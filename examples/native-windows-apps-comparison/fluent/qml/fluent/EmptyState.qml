import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// What to show where there is nothing, with a way on.
ColumnLayout {
    id: empty

    property alias glyph: icon.text
    property string title
    property string message
    property string action

    signal actionPressed

    spacing: 8
    FontIcon { id: icon; Layout.alignment: Qt.AlignHCenter; font.pixelSize: 32; opacity: 0.6 }
    Label { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; text: empty.title; wrapMode: Text.Wrap; font { pixelSize: 16; weight: Font.DemiBold } }
    Caption { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; text: empty.message }
    Button { Layout.alignment: Qt.AlignHCenter; Layout.topMargin: 4; visible: text !== ""; text: empty.action; onClicked: empty.actionPressed() }
}
