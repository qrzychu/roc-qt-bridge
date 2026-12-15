import QtQuick
import QtQuick.Controls.FluentWinUI3

// Small text that explains something.
Label {
    font.pixelSize: 12
    color: Qt.alpha(palette.windowText, 0.72)
    wrapMode: Text.Wrap
    textFormat: Text.PlainText
}
