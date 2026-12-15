import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import "fluent"

DemoPage {
    DemoCard {
        wide: true
        RowLayout {
            spacing: 8
            Label { Layout.fillWidth: true; text: Look.note; elide: Text.ElideRight }
            Button { text: "Save"; highlighted: true; onClicked: Look.save() }
            Button { text: "Revert"; onClicked: Look.revert() }
            Button { text: "Reset"; flat: true; onClicked: Look.reset() }
        }
    }
    DemoCard {
        title: "Accent and palette"
        caption: Look.summary
        Switch { text: "Custom palette"; checked: Look.custom_palette; onToggled: Look.custom_palette = checked }
        Switch { text: "Custom accent"; checked: Look.custom_accent; onToggled: Look.custom_accent = checked }
        RowLayout {
            enabled: Look.hue_used
            spacing: 12
            Label { text: "Accent hue" }
            Slider {
                Layout.fillWidth: true
                Accessible.name: "Accent hue"
                from: 0; to: 360
                value: Look.hue
                onMoved: Look.hue = Math.round(value)
            }
            Label { Layout.preferredWidth: 36; text: Look.hue + "°" }
        }
    }
    DemoCard {
        title: "Window frame"
        caption: "Drawn by Windows 11; other systems ignore it."
        Switch { text: "Accent title bar"; checked: Look.accent_title; onToggled: Look.accent_title = checked }
        RowLayout {
            spacing: Look.gap
            Choice {
                label: "Window border"
                options: [{ key: "system", label: "System" }, { key: "accent", label: "Accent" }, { key: "custom", label: "Custom hue" }, { key: "none", label: "None" }]
                key: Look.border
                onChosen: key => Look.border = key
            }
            Choice {
                label: "Window corners"
                options: [{ key: "system", label: "System" }, { key: "rounded", label: "Rounded" }, { key: "small", label: "Small rounded" }, { key: "square", label: "Square" }]
                key: Look.corners
                onChosen: key => Look.corners = key
            }
        }
    }
    DemoCard {
        wide: true
        title: "Window size"
        caption: "Drag an edge to test the limits. Maximized, the window fills the screen; the limits are back when you restore it."
        Flow {
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: [{ key: "unbounded", label: "Unbounded" }, { key: "min", label: "Min 640×480" }, { key: "compact", label: "Compact 480×360..800×600" }]
                Button {
                    required property var modelData
                    text: modelData.label
                    highlighted: Look.bounds === modelData.key
                    onClicked: Look.bounds = modelData.key
                }
            }
        }
        Label { Layout.fillWidth: true; text: Look.bounds_label; wrapMode: Text.Wrap }
        Caption { text: "Now " + Look.size + " DIP" }
    }
    DemoCard {
        title: "Live preview"
        caption: "The same controls in every theme. They keep their own state."
        CheckBox { text: "Show file previews"; checked: Samples.previews; onToggled: Samples.previews = checked }
        Switch { text: "Notifications"; checked: Samples.notifications; onToggled: Samples.notifications = checked }
        RowLayout {
            spacing: 12
            Label { text: "Volume" }
            Slider {
                Layout.fillWidth: true
                Accessible.name: "Volume"
                from: 0; to: 100
                value: Samples.volume
                onMoved: Samples.volume = Math.round(value)
            }
            Label { Layout.preferredWidth: 30; text: Samples.volume }
        }
        ProgressBar { Layout.fillWidth: true; Accessible.name: "Volume level"; from: 0; to: 100; value: Samples.volume }
        RowLayout {
            spacing: 14
            Switch { text: "Sync themes"; checked: Samples.syncing; onToggled: Samples.syncing = checked }
            ProgressRing { Accessible.name: "Theme sync"; indeterminate: Samples.syncing; to: 4; value: 3 }
        }
        Switch { text: "Animate placeholders"; checked: Samples.animate; onToggled: Samples.animate = checked }
        ColumnLayout {
            spacing: 8
            Skeleton { Layout.fillWidth: true; animated: Samples.animate }
            Skeleton { implicitWidth: 180; animated: Samples.animate }
        }
    }
    DemoCard {
        title: "Sample pages"
        TabBar {
            Layout.fillWidth: true
            Accessible.name: "Sample pages"
            currentIndex: ["recent", "components", "about"].indexOf(Samples.tab)
            Repeater {
                model: [{ key: "recent", label: "Recent" }, { key: "components", label: "Components" }, { key: "about", label: "About" }]
                TabButton {
                    required property var modelData
                    readonly property string key: modelData.key
                    width: implicitWidth
                    text: modelData.label
                    onClicked: Samples.tab = key
                }
            }
        }
        ListView {
            id: recent
            Layout.fillWidth: true
            visible: Samples.tab === "recent"
            implicitHeight: contentHeight
            interactive: false
            currentIndex: -1
            Accessible.name: "Recent files"
            model: [{ key: "report", label: "Quarterly report.docx" }, { key: "budget", label: "Budget.xlsx" }, { key: "photo", label: "Harbour at dusk.jpg" }, { key: "notes", label: "Meeting notes.txt" }]
            delegate: ItemDelegate {
                required property var modelData
                readonly property string key: modelData.key
                width: recent.width
                height: Look.row + 4
                text: modelData.label
                highlighted: Samples.recent === key
                onClicked: Samples.recent = key
            }
        }
        ColumnLayout {
            visible: Samples.tab === "components"
            spacing: Look.gap
            InfoBar {
                Layout.fillWidth: true
                visible: Samples.banner
                title: "Sample controls"
                message: "Try a different accent while the range is selected."
                closable: true
                onClosed: Samples.banner = false
            }
            Button { visible: !Samples.banner; text: "Restore info bar"; onClicked: Samples.banner = true }
            RangeSlider {
                Layout.fillWidth: true
                Accessible.name: "Accent contrast range"
                from: 0; to: 100
                first { value: Samples.low; onMoved: Samples.low = Math.round(first.value) }
                second { value: Samples.high; onMoved: Samples.high = Math.round(second.value) }
            }
            Caption { text: Samples.range_note }
        }
        Label {
            Layout.fillWidth: true
            visible: Samples.tab === "about"
            wrapMode: Text.Wrap
            text: "The preview keeps its state as you change the window. Save and Revert apply only to appearance and size limits."
        }
    }
}
