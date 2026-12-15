import QtQuick
import QtQuick.Controls.FluentWinUI3

// What the pointer is on, above it, as Roc says: `{ shown, x, y, text }`.
Rectangle {
    id: tip

    required property var about
    required property var colors

    x: Math.max(0, Math.min(parent.width - width, about.x - width / 2))
    y: Math.max(0, about.y - height - 12)
    width: label.implicitWidth + 16
    height: label.implicitHeight + 8
    visible: about.shown
    radius: 4
    color: colors.card
    border.color: colors.axis

    Label {
        id: label
        anchors.centerIn: parent
        text: tip.about.text
        font.pixelSize: 12
    }
}
