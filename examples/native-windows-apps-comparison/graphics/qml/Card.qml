import QtQuick
import QtQuick.Layouts

// A rounded box around its children, one below the other.
Rectangle {
    id: card

    required property var colors
    required property color line
    default property alias content: column.data
    property alias spacing: column.spacing

    implicitWidth: column.implicitWidth + 24
    implicitHeight: column.implicitHeight + 24
    radius: 8
    color: colors.card
    border.color: line

    ColumnLayout {
        id: column
        anchors.fill: parent
        anchors.margins: 12
        spacing: 8
    }
}
