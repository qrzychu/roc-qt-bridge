import QtQuick
import QtQuick.Controls.FluentWinUI3

// A small button with only an icon. `name` is for its tooltip and screen readers.
ToolButton {
    id: button

    property alias glyph: icon.text
    property alias glyphSize: icon.font.pixelSize
    property string name

    implicitWidth: 32
    implicitHeight: 32
    padding: 0
    Accessible.name: name
    ToolTip.visible: hovered && name !== ""
    ToolTip.delay: 600
    ToolTip.text: name
    contentItem: FontIcon {
        id: icon
        font.pixelSize: 14
        opacity: button.enabled ? 1 : 0.4
    }
}
