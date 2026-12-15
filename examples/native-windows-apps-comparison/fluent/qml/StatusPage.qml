import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import "fluent"

DemoPage {
    DemoCard {
        wide: true
        title: "InfoBar Severities"
        caption: "Messages that stay, for four kinds of news."
        InfoBar {
            Layout.fillWidth: true
            visible: Overlays.banner
            title: "Informational"
            message: "Colors follow light and dark."
            action: "Tokens"
            closable: true
            onActionPressed: Gallery.page = "tokens"
            onClosed: Overlays.banner = false
        }
        Button { visible: !Overlays.banner; text: "Restore informational banner"; onClicked: Overlays.banner = true }
        InfoBar { Layout.fillWidth: true; severity: "success"; title: "Success"; message: "All gallery tests passed." }
        InfoBar { Layout.fillWidth: true; severity: "warning"; title: "Warning"; message: "Windows 10 has no Mica." }
        InfoBar { Layout.fillWidth: true; severity: "critical"; title: "Critical"; message: "Contrast fell below 4.5:1 on an override." }
    }
    DemoCard {
        title: "Badges & Progress Indicators"
        caption: "Five tones, and progress with and without an end."
        Flow {
            Layout.fillWidth: true
            spacing: 6
            Badge { text: "Neutral"; tone: "neutral" }
            Badge { text: "Accent" }
            Badge { text: "Positive"; tone: "success" }
            Badge { text: "Review"; tone: "warning" }
            Badge { text: "Blocked"; tone: "critical" }
        }
        Caption { text: Overlays.progress_note }
        ProgressBar { Layout.fillWidth: true; Accessible.name: "Determinate bar"; from: 0; to: 100; value: Overlays.progress }
        Slider { Layout.fillWidth: true; Accessible.name: "Progress"; from: 0; to: 100; value: Overlays.progress; onMoved: Overlays.progress = Math.round(value) }
        ProgressBar { Layout.fillWidth: true; Accessible.name: "Indeterminate bar"; from: 0; to: 100; value: 100; indeterminate: Overlays.animate }
        RowLayout {
            spacing: 14
            ProgressRing { Accessible.name: "Determinate ring"; to: 100; value: Overlays.progress }
            ProgressRing { Accessible.name: "Indeterminate ring"; to: 100; value: 100; indeterminate: Overlays.animate }
            BusyIndicator { layer.enabled: true; running: Overlays.animate; visible: running }
            Item { Layout.fillWidth: true }
            Switch { text: "Animate"; checked: Overlays.animate; onToggled: Overlays.animate = checked }
        }
    }
    DemoCard {
        title: "Menus, Tooltips & ContentDialog"
        caption: Overlays.note
        Flow {
            Layout.fillWidth: true
            spacing: 8
            Button { text: "Open ContentDialog"; highlighted: true; onClicked: Overlays.openDialog() }
            Button {
                text: "Theme actions"
                onClicked: themeMenu.open()
                Menu {
                    id: themeMenu
                    y: parent.height + 4
                    MenuItem { text: "Switch to Iris"; onTriggered: Overlays.chooseTheme("iris") }
                    MenuItem { text: "Switch to Forest"; onTriggered: Overlays.chooseTheme("forest") }
                    MenuSeparator { }
                    MenuItem { text: "Windows 11 Default"; onTriggered: Overlays.chooseTheme("default") }
                }
            }
            Button { text: "Push Success Toast"; onClicked: Overlays.pushSuccess() }
            Button { text: "Trigger Critical Alert"; onClicked: Overlays.triggerAlert() }
            Button {
                text: "Toggle TeachingTip"
                onClicked: Overlays.tip = !Overlays.tip
                Flyout {
                    shown: Overlays.tip
                    onDismissed: Overlays.tip = false
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
                    y: -height - 8
                    width: 300
                    contentItem: ColumnLayout {
                        spacing: 8
                        Label { text: "Try Ctrl+K"; font.weight: Font.DemiBold }
                        Caption { Layout.fillWidth: true; text: "Jump to any category, theme or density without leaving the keyboard." }
                        Button { text: "Open Palette"; onClicked: { Overlays.tip = false; Gallery.commands_open = true } }
                    }
                }
            }
        }
        InfoBar { Layout.fillWidth: true; visible: Overlays.alert !== ""; severity: "critical"; message: Overlays.alert }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 64
            radius: 6
            color: Qt.alpha(palette.windowText, 0.05)
            Accessible.role: Accessible.Pane
            Accessible.name: "Context menu area"
            Column {
                anchors.centerIn: parent
                Label { anchors.horizontalCenter: parent.horizontalCenter; text: "Context menu target"; font.weight: Font.DemiBold }
                Caption { text: "Right-click here" }
            }
            HoverHandler { id: overTarget }
            ToolTip.visible: overTarget.hovered
            ToolTip.delay: 600
            ToolTip.text: "A tooltip with more than one line:\nright-click for a menu."
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: contextMenu.popup() }
            Menu {
                id: contextMenu
                MenuItem { text: "Light mode"; onTriggered: Overlays.chooseMode("light") }
                MenuItem { text: "Dark mode"; onTriggered: Overlays.chooseMode("dark") }
                MenuSeparator { }
                MenuItem { text: "Open ContentDialog…"; onTriggered: Overlays.openDialog() }
            }
        }
    }
    DemoCard {
        title: "Skeleton Loading States"
        caption: "Where a person, a line and a card will be."
        RowLayout {
            spacing: 12
            Skeleton { implicitWidth: 40; implicitHeight: 40; radius: 20; animated: Overlays.animate }
            ColumnLayout {
                spacing: 8
                Skeleton { implicitWidth: 160; animated: Overlays.animate }
                Skeleton { implicitWidth: 100; animated: Overlays.animate }
            }
        }
        Skeleton { Layout.fillWidth: true; animated: Overlays.animate }
        Skeleton { Layout.fillWidth: true; implicitHeight: 60; radius: 8; animated: Overlays.animate }
    }
    DemoCard {
        title: "Empty State Surface"
        EmptyState {
            Layout.fillWidth: true
            glyph: ""
            title: "No pending overrides"
            message: "Every control follows the active theme."
            action: "Open Inspector"
            onActionPressed: Gallery.inspector = true
        }
    }
}
