import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// A card with a title, a badge and a sentence about it.
Rectangle {
    id: section

    property string title
    property alias badge: badge.text
    property alias tone: badge.tone
    property string about
    property bool dark
    default property alias content: body.data

    Layout.fillWidth: true
    implicitHeight: body.implicitHeight + 24
    radius: 8
    color: dark ? "#2b2b2b" : "#fbfbfb"
    border.color: dark ? "#3a3a3a" : "#e5e5e5"

    ColumnLayout {
        id: body
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
        spacing: 8
        RowLayout {
            Label { Layout.fillWidth: true; elide: Text.ElideRight; text: section.title; font { pixelSize: 16; weight: Font.DemiBold } }
            Badge { id: badge; dark: section.dark }
        }
        Label { Layout.fillWidth: true; wrapMode: Text.Wrap; opacity: 0.7; text: section.about }
    }
}
