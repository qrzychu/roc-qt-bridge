import QtQuick
import QtQuick.Controls.FluentWinUI3

// One cell of a Table.
Label {
    property bool number: false

    height: 34
    leftPadding: 8
    rightPadding: 8
    elide: Text.ElideRight
    verticalAlignment: Text.AlignVCenter
    horizontalAlignment: number ? Text.AlignRight : Text.AlignLeft
    font.features: { "tnum": 1 }
}
