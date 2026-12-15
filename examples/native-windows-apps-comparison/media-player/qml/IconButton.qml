import QtQuick
import QtQuick.Controls.FluentWinUI3

// A symbol from Windows' icon font, with its name for the tooltip, screen
// readers and tests.
ToolButton {
    property string name
    property string shortcut

    implicitWidth: 40
    implicitHeight: 40
    font { family: "Segoe Fluent Icons"; pixelSize: 16 }
    Accessible.name: name
    ToolTip.visible: hovered
    ToolTip.delay: 600
    ToolTip.text: shortcut ? name + " (" + shortcut + ")" : name
}
