import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import "fluent"
import "fluent/tones.js" as Tones

DemoPage {
    component Figure: Rectangle {
        id: figure
        property string name
        property string value
        property string note
        property string tone: "success"
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredWidth: 1
        implicitHeight: 96
        radius: 6
        color: Qt.alpha(palette.windowText, 0.04)
        border.color: Qt.alpha(palette.windowText, 0.09)
        Column {
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 14 }
            spacing: 2
            Caption { text: figure.name }
            Label { text: figure.value; font { pixelSize: 26; weight: Font.DemiBold } }
            Caption { width: parent.width; text: figure.note; color: Tones.ink(figure.tone, Look.dark, palette.accent) }
        }
    }

    DemoCard {
        wide: true
        title: "Dashboard KPI Cards, Stat Strip & Gauges"
        caption: "Choose a period: the figures come from Roc."
        Flow {
            Layout.fillWidth: true
            spacing: 14
            Segmented {
                Accessible.name: "Telemetry window"
                options: [{ key: "1h", label: "1H" }, { key: "24h", label: "24H" }, { key: "7d", label: "7D" }]
                key: Layouts.period
                onChosen: key => Layouts.period = key
            }
            Row {
                spacing: 6
                height: 34
                Repeater {
                    model: Layouts.chips
                    Chip { required property layoutsChipsRow modelData; anchors.verticalCenter: parent.verticalCenter; text: modelData.label; on: modelData.on; onClicked: Layouts.toggleChip(modelData.key) }
                }
            }
        }
        RowLayout {
            spacing: 10
            Figure { name: "Fluent 2 Controls"; value: "42 ready"; note: "+14 since the last release" }
            Figure { name: "Frame Budget"; value: Layouts.frames; note: Layouts.change; tone: Layouts.change.startsWith("+") ? "warning" : "success" }
            Figure {
                name: "UIA Parity"
                value: Layouts.parity + "%"
                note: "Ring gauge"
                tone: "accent"
                ProgressRing { anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter } width: 56; height: 56; thickness: 6; Accessible.name: "UIA Parity"; to: 100; value: Layouts.parity }
            }
        }
        RowLayout {
            spacing: 8
            IconButton { glyph: ""; name: "Previous page"; enabled: !Layouts.first_page; onClicked: Layouts.page = Layouts.page - 1 }
            Label { text: Layouts.page_note }
            IconButton { glyph: ""; name: "Next page"; enabled: !Layouts.last_page; onClicked: Layouts.page = Layouts.page + 1 }
        }
    }
    DemoCard {
        title: "Tabs — Underline & Segmented"
        caption: "The same choice in two dresses."
        TabBar {
            Layout.fillWidth: true
            Accessible.name: "Underline navigation"
            currentIndex: ["overview", "specs", "tokens"].indexOf(Layouts.tab)
            Repeater {
                model: [{ key: "overview", label: "Overview" }, { key: "specs", label: "Specs" }, { key: "tokens", label: "Tokens" }]
                TabButton {
                    required property var modelData
                    readonly property string key: modelData.key
                    width: implicitWidth
                    text: modelData.label
                    onClicked: Layouts.tab = key
                }
            }
        }
        Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: Layouts.tab_note }
        Segmented {
            Accessible.name: "Segmented view switcher"
            options: [{ key: "desktop", label: "Desktop" }, { key: "compact", label: "Compact" }]
            key: Layouts.view
            onChosen: key => Layouts.view = key
        }
        Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: Layouts.view_note }
    }
    DemoCard {
        title: "Document workspace"
        caption: "Tabs that can be closed; a dot marks one that isn't saved."
        Flow {
            Layout.fillWidth: true
            spacing: 4
            Accessible.role: Accessible.PageTabList
            Accessible.name: "Document workspace"
            Repeater {
                model: Layouts.docs
                Item {
                    id: doc
                    required property layoutsDocsRow modelData
                    width: docTab.implicitWidth
                    height: docTab.implicitHeight
                    AbstractButton {
                        id: docTab
                        readonly property string key: doc.modelData.key
                        checked: key === Layouts.doc
                        text: doc.modelData.title
                        implicitHeight: 32
                        implicitWidth: docRow.implicitWidth + 44
                        onClicked: Layouts.doc = key
                        background: Rectangle {
                            topLeftRadius: 6
                            topRightRadius: 6
                            color: Qt.alpha(palette.windowText, docTab.checked ? 0.08 : docTab.hovered ? 0.04 : 0)
                            border.color: Qt.alpha(palette.windowText, docTab.checked ? 0.12 : 0)
                        }
                        contentItem: Item {
                            Row {
                                id: docRow
                                x: 10
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 6
                                Rectangle { anchors.verticalCenter: parent.verticalCenter; visible: doc.modelData.dirty; width: 6; height: 6; radius: 3; color: palette.accent }
                                Label { text: docTab.text }
                            }
                        }
                    }
                    IconButton { x: doc.width - 28; implicitWidth: 24; implicitHeight: 32; glyph: ""; glyphSize: 9; name: "Close " + doc.modelData.title; onClicked: Layouts.closeDoc(doc.modelData.key) }
                }
            }
            IconButton { glyph: ""; glyphSize: 12; name: "New tab"; onClicked: Layouts.newDoc() }
        }
        Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: Layouts.doc_note }
        Button { visible: Layouts.docs.count === 0; text: "Restore tabs"; onClicked: Layouts.restoreDocs() }
    }
    DemoCard {
        title: "Toolbar & Expander"
        caption: Layouts.note
        ToolBar {
            Layout.fillWidth: true
            RowLayout {
                spacing: 2
                ToolButton { text: "New"; onClicked: Layouts.newDoc() }
                ToolButton { text: "Save"; onClicked: Layouts.saveDoc() }
                ToolSeparator { }
                ToolButton { text: "Refresh"; onClicked: Layouts.refresh() }
            }
        }
        Expander {
            Layout.fillWidth: true
            glyph: ""
            title: "Layout spacing guidelines"
            caption: "4 / 8 / 12 / 16 / 24 DIP"
            expanded: Layouts.expanded
            onToggled: expanded => Layouts.expanded = expanded
            Label { text: "Cards have corners of 8 DIP, controls of 4." }
            Caption { Layout.fillWidth: true; text: "Cards lie on the backdrop; wells group things inside a card." }
        }
    }
    DemoCard {
        title: "Nested SplitPane & FileDropTarget"
        caption: "Drag the line between the panes, or files from Explorer."
        SplitView {
            Layout.fillWidth: true
            implicitHeight: 90
            component Pane: Rectangle {
                id: pane
                property string title
                property string detail
                clip: true
                radius: 6
                color: Qt.alpha(palette.windowText, 0.05)
                Column {
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                    Label { text: pane.title; font.weight: Font.DemiBold }
                    Caption { text: pane.detail }
                }
            }
            Pane { SplitView.preferredWidth: 150; SplitView.minimumWidth: 90; title: "Primary pane"; detail: "Drag the splitter" }
            Pane { SplitView.fillWidth: true; SplitView.minimumWidth: 90; title: "Secondary pane"; detail: "Takes what is left" }
        }
        DropArea {
            id: drop
            Layout.fillWidth: true
            implicitHeight: 72
            keys: ["text/uri-list"]
            onDropped: drop => Layouts.drop(drop.urls.map(url => url.toString()))
            Rectangle {
                anchors.fill: parent
                radius: 6
                color: Qt.alpha(palette.accent, drop.containsDrag ? 0.16 : 0.04)
                border { color: drop.containsDrag ? palette.accent : Qt.alpha(palette.windowText, 0.25) }
                RowLayout {
                    anchors.centerIn: parent
                    spacing: 10
                    FontIcon { text: "" }
                    Label { text: Layouts.dropped }
                }
            }
        }
    }
}
