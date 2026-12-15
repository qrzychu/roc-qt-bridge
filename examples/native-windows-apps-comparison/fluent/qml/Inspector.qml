import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import "fluent"

// Ctrl+I: the theme as it is now.
Rectangle {
    id: inspector

    color: palette.alternateBase
    border.color: Qt.alpha(palette.windowText, 0.15)

    component Fact: RowLayout {
        property string name
        property string value
        Caption { Layout.preferredWidth: 100; text: parent.name }
        Label { Layout.fillWidth: true; text: parent.value; elide: Text.ElideRight }
    }

    ColumnLayout {
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
        spacing: 12
        RowLayout {
            Label { Layout.fillWidth: true; text: "Theme Inspector"; font { pixelSize: 20; weight: Font.DemiBold } }
            IconButton { glyph: ""; name: "Close inspector"; onClicked: Gallery.inspector = false }
        }
        RowLayout {
            spacing: 4
            Repeater {
                model: [palette.window, palette.alternateBase, palette.accent, palette.windowText]
                Rectangle {
                    required property color modelData
                    Layout.fillWidth: true
                    implicitHeight: 40
                    radius: 4
                    color: modelData
                    border.color: Qt.alpha(palette.windowText, 0.2)
                }
            }
        }
        Fact { name: "Active theme"; value: Look.theme_label }
        Fact { name: "Accent token"; value: Look.accent_hex }
        Fact { name: "Accent shown"; value: Look.accent }
        Fact { name: "Color scheme"; value: Look.mode_label }
        Fact { name: "Backdrop"; value: Look.backdrop_label }
        Fact { name: "Density"; value: Look.density_label }
        Fact { name: "Breakpoint"; value: Look.shell }
        Fact { name: "Window"; value: Look.size }
        Button { text: "Push status toast"; onClicked: Overlays.pushSuccess() }
    }
}
