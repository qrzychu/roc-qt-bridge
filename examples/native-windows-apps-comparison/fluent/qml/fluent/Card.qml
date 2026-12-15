import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// A group of things on a surface of its own, with an optional title. Its color
// is the palette's `alternateBase`.
Rectangle {
    id: card

    property string title
    property string caption
    property real spacing: 12
    property real padding: 16
    default property alias content: body.data

    implicitWidth: column.implicitWidth + 2 * padding
    implicitHeight: column.implicitHeight + 2 * padding
    radius: 8
    color: palette.alternateBase
    border.color: Qt.alpha(palette.windowText, 0.09)

    ColumnLayout {
        id: column
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: card.padding }
        spacing: card.spacing

        ColumnLayout {
            visible: card.title !== ""
            spacing: 2
            Label {
                Layout.fillWidth: true
                text: card.title
                elide: Text.ElideRight
                font { pixelSize: 16; weight: Font.DemiBold }
            }
            Caption { Layout.fillWidth: true; visible: text !== ""; text: card.caption }
        }
        ColumnLayout {
            id: body
            spacing: card.spacing
        }
    }
}
