import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import "tones.js" as Tones

// A message that stays until it is closed. `severity`: "info", "success",
// "warning" or "critical".
Rectangle {
    id: bar

    property string title
    property string message
    property string severity: "info"
    property string action // the text of its button, if it has one
    property bool closable: false
    readonly property bool dark: palette.windowText.hslLightness > 0.5

    signal actionPressed
    signal closed

    implicitWidth: row.implicitWidth + 28
    implicitHeight: Math.max(48, row.implicitHeight + 16)
    radius: 6
    color: Tones.ground(severity, dark, Qt.tint(palette.alternateBase, Qt.alpha(palette.windowText, 0.04)))
    border.color: Qt.alpha(palette.windowText, 0.09)

    RowLayout {
        id: row
        anchors { fill: parent; leftMargin: 14; rightMargin: 6; topMargin: 8; bottomMargin: 8 }
        spacing: 12

        FontIcon {
            text: ({ success: "", warning: "", critical: "" })[bar.severity] ?? ""
            color: Tones.ink(bar.severity, bar.dark, palette.accent)
        }
        ColumnLayout {
            spacing: 0
            Label {
                Layout.fillWidth: true
                visible: text !== ""
                text: bar.title
                elide: Text.ElideRight
                font.weight: Font.DemiBold
            }
            Label {
                Layout.fillWidth: true
                Layout.preferredWidth: 220
                visible: text !== ""
                text: bar.message
                wrapMode: Text.Wrap
            }
        }
        Button {
            visible: bar.action !== ""
            text: bar.action
            onClicked: bar.actionPressed()
        }
        IconButton {
            visible: bar.closable
            glyph: ""
            name: "Close " + bar.title
            onClicked: bar.closed()
        }
    }
}
