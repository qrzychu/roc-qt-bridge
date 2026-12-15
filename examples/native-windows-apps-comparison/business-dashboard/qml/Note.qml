import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// A line of explanation.
Label {
    required property Look look
    Layout.fillWidth: true
    color: look.quiet
    font.pixelSize: 12
    wrapMode: Text.Wrap
}
