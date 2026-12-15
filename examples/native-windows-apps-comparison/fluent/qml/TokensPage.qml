import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import "fluent"

DemoPage {
    id: page

    component Swatch: Rectangle {
        id: swatch
        property string title
        property string detail
        Layout.fillWidth: true
        Layout.preferredWidth: 150
        implicitHeight: 64
        radius: 8
        border.color: Qt.alpha(palette.windowText, 0.09)
        Column {
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 }
            Label { text: swatch.title; font.weight: Font.DemiBold }
            Caption { width: parent.width; text: swatch.detail }
        }
    }

    DemoCard {
        title: "Typography Ramp"
        caption: "The sizes of Windows 11, in Segoe UI."
        Label { text: "Aa Display"; color: palette.accent; font { pixelSize: 52; weight: Font.DemiBold } }
        Label { text: "Title — page header"; font { pixelSize: 28; weight: Font.DemiBold } }
        Label { text: "Subtitle — section lead"; font { pixelSize: 20; weight: Font.DemiBold } }
        Label { text: "Body Strong — emphasized label"; font { pixelSize: 14; weight: Font.DemiBold } }
        Label { text: "Body — reading copy for descriptions"; font.pixelSize: 14 }
        Caption { text: "Caption — helper text and metadata" }
        Label { text: "Monospace · 0123456789 · 16.67 ms"; font { family: "Consolas"; pixelSize: 13 } }
    }
    DemoCard {
        title: "Accent & Semantic Palette"
        caption: Look.mode_label + " · " + Look.backdrop_label
        Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: Look.summary }
        Flow {
            Layout.fillWidth: true
            spacing: 6
            Badge { text: "Neutral"; tone: "neutral" }
            Badge { text: "Accent" }
            Badge { text: "Success"; tone: "success" }
            Badge { text: "Warning"; tone: "warning" }
            Badge { text: "Critical"; tone: "critical" }
        }
        Row {
            spacing: 14
            Repeater {
                model: ["", "", "", "", "", "", "", ""]
                FontIcon { required property string modelData; text: modelData; font.pixelSize: 20 }
            }
        }
        Item { Layout.fillHeight: true }
    }
    DemoCard {
        title: "Surface & Elevation Swatches"
        caption: "Layers, hairlines and rounded corners on the backdrop."
        GridLayout {
            columns: 2
            rowSpacing: 8
            columnSpacing: 8
            Swatch { title: "Elevated"; detail: "A card with a thin line."; color: palette.alternateBase }
            Swatch { title: "Inset"; detail: "A well for a group."; color: Qt.alpha(palette.windowText, 0.05) }
            Swatch { title: "Outline"; detail: "No fill at all."; color: "transparent"; border.color: Qt.alpha(palette.windowText, 0.35) }
            Swatch { title: "Accent tint"; detail: "For what is featured."; color: Qt.alpha(palette.accent, 0.16) }
        }
    }
    DemoCard {
        title: "Subtree Density Scope"
        caption: "These keep their own density when the window's changes."
        RowLayout {
            spacing: 8
            Repeater {
                model: [{ name: "Compact", size: 28 }, { name: "Standard", size: 32 }, { name: "Comfortable", size: 40 }]
                ColumnLayout {
                    id: scope
                    required property var modelData
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    spacing: 6
                    Caption { Layout.fillWidth: true; text: scope.modelData.name + " scope (" + scope.modelData.size + " DIP)" }
                    Button {
                        Layout.fillWidth: true
                        Layout.preferredHeight: scope.modelData.size
                        text: scope.modelData.name
                        Accessible.name: scope.modelData.name + " action"
                        onClicked: Gallery.showToast({ title: scope.modelData.name + " density", message: "This control is " + scope.modelData.size + " pixels tall.", severity: "info", action: "" })
                    }
                }
            }
        }
    }
    DemoCard {
        wide: true
        title: "Advanced Custom Control"
        caption: "A control of its own: an AbstractButton with a color, a label and a flyout."
        RowLayout {
            spacing: 14
            AbstractButton {
                id: swatchButton
                padding: 10
                implicitWidth: swatchRow.implicitWidth + 24
                implicitHeight: 40
                Accessible.name: "Inspect token swatch"
                onClicked: Samples.swatch_open = !Samples.swatch_open
                background: Rectangle {
                    radius: 8
                    color: Qt.alpha(palette.accent, swatchButton.pressed ? 0.1 : swatchButton.hovered ? 0.22 : 0.16)
                    border.color: palette.accent
                }
                contentItem: Row {
                    id: swatchRow
                    spacing: 10
                    Rectangle { width: 20; height: 20; radius: 4; color: palette.accent }
                    Label { text: "Swatch · " + Look.accent_hex; font.weight: Font.DemiBold }
                }
                Flyout {
                    shown: Samples.swatch_open
                    onDismissed: Samples.swatch_open = false
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
                    y: parent.height + 6
                    width: 300
                    contentItem: ColumnLayout {
                        Label { text: Look.theme_label; font.weight: Font.DemiBold }
                        Caption { Layout.fillWidth: true; text: "The accent is " + Look.accent_hex + "; shown as " + Look.accent + ", so that text on it can be read." }
                    }
                }
            }
            Caption { text: Samples.swatch_note }
        }
    }
}
