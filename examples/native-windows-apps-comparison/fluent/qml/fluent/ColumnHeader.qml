import QtQuick
import QtQuick.Controls.FluentWinUI3

// The heading of a column, to sort by. `order`: "ascending", "descending" or "".
AbstractButton {
    id: header

    property string order

    implicitHeight: 28
    implicitWidth: 80
    leftPadding: 8
    Accessible.name: order ? text + ", " + order : text
    background: Rectangle { radius: 4; color: Qt.alpha(palette.windowText, header.hovered ? 0.05 : 0) }
    contentItem: Row {
        spacing: 6
        Label {
            anchors.verticalCenter: parent.verticalCenter
            text: header.text
            color: Qt.alpha(palette.windowText, 0.72)
            font { pixelSize: 12; weight: Font.DemiBold }
        }
        FontIcon {
            anchors.verticalCenter: parent.verticalCenter
            visible: header.order !== ""
            text: header.order === "ascending" ? "" : ""
            font.pixelSize: 9
        }
    }
}
