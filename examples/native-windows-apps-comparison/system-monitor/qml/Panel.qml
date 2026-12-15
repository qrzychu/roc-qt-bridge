import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// A card with a heading.
Rectangle {
    id: panel

    required property Look look
    property alias heading: heading.text
    default property alias content: column.data

    Layout.fillWidth: true
    implicitHeight: column.implicitHeight + 24
    radius: 8
    color: look.card
    border.color: look.line

    ColumnLayout {
        id: column
        anchors { fill: parent; margins: 12 }
        spacing: 6
        Label {
            id: heading
            Layout.fillWidth: true
            elide: Text.ElideRight
            font.weight: Font.DemiBold
        }
    }
}
