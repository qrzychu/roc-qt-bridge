import QtQuick
import QtQuick.Controls.FluentWinUI3

// A button with a symbol from Windows' icon font in front of its text.
Button {
    id: button

    property string glyph
    property string hint

    ToolTip.visible: hovered && hint !== ""
    ToolTip.delay: 600
    ToolTip.text: hint
    contentItem: Row {
        spacing: 8
        Label { anchors.verticalCenter: parent.verticalCenter; text: button.glyph; font { family: "Segoe Fluent Icons"; pixelSize: 16 } }
        Label { anchors.verticalCenter: parent.verticalCenter; text: button.text }
    }
}
