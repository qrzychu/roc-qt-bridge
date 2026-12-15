import QtQuick
import QtQuick.Controls.FluentWinUI3

Label {
    id: pill

    property color tone: "#2f8dcb"

    leftPadding: 8
    rightPadding: 8
    topPadding: 2
    bottomPadding: 2
    horizontalAlignment: Text.AlignHCenter
    font.pixelSize: 12
    color: "white"
    background: Rectangle { radius: height / 2; color: pill.tone }
}
