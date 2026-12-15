import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Dialogs
import QtQuick.Layouts
import "fluent"

DemoPage {
    id: page

    function orderOf(column, sorted, order) { return column === sorted ? order : "" }

    component Line: Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Qt.alpha(palette.windowText, 0.09) }

    FileDialog {
        id: exportDialog
        fileMode: FileDialog.SaveFile
        defaultSuffix: "csv"
        nameFilters: ["CSV (*.csv)"]
        onAccepted: Collections.export(selectedFile)
    }

    DemoCard {
        title: "ListBox & TreeView"
        caption: "One choice from a list, and a tree that Roc unfolds."
        RowLayout {
            spacing: Look.gap
            ListView {
                id: palettes
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                implicitHeight: contentHeight
                interactive: false
                currentIndex: -1
                Accessible.name: "Pinned palettes"
                model: [{ key: "default", label: "Windows 11 Default" }, { key: "iris", label: "Iris Indigo" }, { key: "forest", label: "Forest Green" }, { key: "amber", label: "Amber Warm" }, { key: "rose", label: "Rose Orchid" }]
                delegate: ItemDelegate {
                    required property var modelData
                    readonly property string key: modelData.key
                    width: palettes.width
                    height: Look.row + 2
                    text: modelData.label
                    highlighted: Collections.palette === key
                    onClicked: Collections.palette = key
                }
            }
            TreeList {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                Accessible.name: "Project explorer"
                rowHeight: Look.row
                model: Collections.nodes
                key: Collections.node
                onChosen: key => Collections.node = key
                onToggled: key => Collections.toggleNode(key)
            }
        }
    }
    DemoCard {
        title: "Sortable ListView"
        caption: "Press a heading to sort: up, down, and back."
        ColumnLayout {
            spacing: 0
            RowLayout {
                Layout.leftMargin: 6
                spacing: 0
                ColumnHeader { Layout.fillWidth: true; text: "Control"; order: page.orderOf("name", Collections.control_sort, Collections.control_order); onClicked: Collections.sortControls("name") }
                ColumnHeader { text: "Group"; order: page.orderOf("category", Collections.control_sort, Collections.control_order); onClicked: Collections.sortControls("category") }
                ColumnHeader { implicitWidth: 100; text: "Status"; order: page.orderOf("status", Collections.control_sort, Collections.control_order); onClicked: Collections.sortControls("status") }
                ColumnHeader { implicitWidth: 64; text: "Version"; order: page.orderOf("version", Collections.control_sort, Collections.control_order); onClicked: Collections.sortControls("version") }
            }
            Line { }
            ListView {
                id: catalog
                Layout.fillWidth: true
                Layout.topMargin: 4
                implicitHeight: contentHeight
                interactive: false
                currentIndex: -1
                Accessible.name: "Control catalog"
                model: Collections.controls
                delegate: ItemDelegate {
                    id: control
                    required property collectionsControlsRow modelData
                    readonly property string key: modelData.key
                    width: catalog.width
                    height: Look.row + 2
                    text: modelData.name
                    highlighted: Collections.control === key
                    onClicked: Collections.control = key
                    contentItem: RowLayout {
                        spacing: 0
                        Label { Layout.fillWidth: true; Layout.leftMargin: 2; text: control.text; elide: Text.ElideRight }
                        Label { Layout.preferredWidth: 80; text: control.modelData.category; opacity: 0.8 }
                        Item {
                            Layout.preferredWidth: 100
                            Layout.fillHeight: true
                            Badge { anchors.verticalCenter: parent.verticalCenter; text: control.modelData.status; tone: control.modelData.tone }
                        }
                        Label { Layout.preferredWidth: 44; text: control.modelData.version }
                    }
                }
            }
        }
    }
    DemoCard {
        wide: true
        title: "Editable DataGrid"
        caption: "Change a score: Roc checks it, and works out the health and the average."
        ColumnLayout {
            spacing: 0
            RowLayout {
                spacing: 0
                ColumnHeader { Layout.fillWidth: true; Layout.preferredWidth: 160; text: "Component"; order: page.orderOf("component", Collections.metric_sort, Collections.metric_order); onClicked: Collections.sortMetrics("component") }
                ColumnHeader { implicitWidth: 100; text: "Category"; order: page.orderOf("group", Collections.metric_sort, Collections.metric_order); onClicked: Collections.sortMetrics("group") }
                ColumnHeader { implicitWidth: 84; text: "Score"; order: page.orderOf("score", Collections.metric_sort, Collections.metric_order); onClicked: Collections.sortMetrics("score") }
                ColumnHeader { Layout.fillWidth: true; Layout.preferredWidth: 100; text: "Coverage"; order: page.orderOf("coverage", Collections.metric_sort, Collections.metric_order); onClicked: Collections.sortMetrics("coverage") }
                ColumnHeader { implicitWidth: 100; text: "Health"; enabled: false }
            }
            Line { }
            ListView {
                id: grid
                Layout.fillWidth: true
                implicitHeight: contentHeight
                interactive: false
                currentIndex: -1
                Accessible.name: "Component quality metrics"
                model: Collections.metrics
                delegate: Item {
                    id: metric
                    required property collectionsMetricsRow modelData
                    width: grid.width
                    height: cells.implicitHeight + 8
                    ColumnLayout {
                        id: cells
                        y: 4
                        width: parent.width
                        spacing: 0
                        RowLayout {
                            spacing: 0
                            Label { Layout.fillWidth: true; Layout.preferredWidth: 160; leftPadding: 8; text: metric.modelData.component; font.weight: Font.DemiBold; elide: Text.ElideRight }
                            Label { Layout.preferredWidth: 100; leftPadding: 8; text: metric.modelData.group; opacity: 0.8; elide: Text.ElideRight }
                            TextField {
                                Layout.preferredWidth: 68
                                Layout.rightMargin: 16
                                Layout.preferredHeight: Look.row
                                Accessible.name: metric.modelData.component + " score"
                                text: metric.modelData.score
                                // When done and not while typing: rows move when sorted by score.
                                onEditingFinished: if (text !== metric.modelData.score) Collections.editScore(metric.modelData.id, text)
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 100
                                spacing: 8
                                ProgressBar { Layout.fillWidth: true; Accessible.name: metric.modelData.component + " coverage"; from: 0; to: 100; value: metric.modelData.coverage }
                                Caption { Layout.rightMargin: 12; text: metric.modelData.coverage + "%" }
                            }
                            Item {
                                implicitWidth: 100
                                Layout.fillHeight: true
                                Badge { x: 8; anchors.verticalCenter: parent.verticalCenter; text: metric.modelData.health; tone: metric.modelData.tone }
                            }
                        }
                        Caption { Layout.leftMargin: 8; visible: text !== ""; text: metric.modelData.problem; color: palette.accent }
                    }
                }
            }
            Line { }
        }
        RowLayout {
            spacing: 12
            Label { text: Collections.average; font.weight: Font.DemiBold }
            Caption { Layout.fillWidth: true; text: Collections.export_note; horizontalAlignment: Text.AlignRight }
            Button { text: "Export CSV..."; onClicked: exportDialog.open() }
        }
    }
    DemoCard {
        title: "Multi-Column TreeGrid"
        caption: "The same tree, with more columns."
        TreeList {
            Layout.fillWidth: true
            Accessible.name: "Design system hierarchy"
            columns: true
            rowHeight: Look.row
            model: Collections.system_nodes
            key: Collections.system_node
            onChosen: key => Collections.system_node = key
            onToggled: key => Collections.toggleSystemNode(key)
        }
    }
    DemoCard {
        title: "In-Scene Drag-Reorder & Anchored Flyout"
        caption: Collections.queue_note
        ListView {
            id: queue
            Layout.fillWidth: true
            implicitHeight: contentHeight
            interactive: false
            spacing: 4
            Accessible.name: "Palette queue"
            model: Collections.queue
            delegate: DropArea {
                id: place
                required property collectionsQueueRow modelData
                width: queue.width
                height: Look.row + 8
                onDropped: drop => Collections.moveInQueue((drop.source as QueueRow).key, modelData.key)

                component QueueRow: Rectangle {
                    property string key
                }
                QueueRow {
                    id: row
                    key: place.modelData.key
                    width: place.width
                    height: place.height
                    radius: 4
                    z: handle.drag.active ? 1 : 0
                    color: place.containsDrag ? Qt.alpha(palette.accent, 0.16) : Qt.tint(palette.alternateBase, Qt.alpha(palette.windowText, 0.04))
                    border.color: handle.drag.active || place.containsDrag ? palette.accent : Qt.alpha(palette.windowText, 0.09)
                    Accessible.role: Accessible.ListItem
                    Accessible.name: "drag " + key
                    Drag.active: handle.drag.active
                    Drag.hotSpot: Qt.point(width / 2, height / 2)
                    states: State {
                        when: handle.drag.active
                        ParentChange { target: row; parent: queue }
                    }
                    MouseArea {
                        id: handle
                        anchors.fill: parent
                        cursorShape: Qt.SizeVerCursor
                        drag { target: row; axis: Drag.YAxis }
                        onReleased: {
                            row.Drag.drop()
                            row.x = 0
                            row.y = 0
                        }
                    }
                    RowLayout {
                        anchors { fill: parent; leftMargin: 10; rightMargin: 4 }
                        spacing: 10
                        FontIcon { text: ""; font.pixelSize: 12; opacity: 0.5 }
                        Rectangle { implicitWidth: 16; implicitHeight: 16; radius: 4; color: place.modelData.color }
                        Label { Layout.fillWidth: true; text: place.modelData.label; elide: Text.ElideRight }
                        Caption { text: place.modelData.role }
                        IconButton { implicitHeight: 26; implicitWidth: 26; glyph: ""; glyphSize: 10; name: "Move " + row.key + " up"; onClicked: Collections.stepInQueue(row.key, -1) }
                        IconButton { implicitHeight: 26; implicitWidth: 26; glyph: ""; glyphSize: 10; name: "Move " + row.key + " down"; onClicked: Collections.stepInQueue(row.key, 1) }
                    }
                }
            }
        }
        Caption { Layout.fillWidth: true; text: Collections.queue_order }
        RowLayout {
            spacing: 12
            Button {
                text: "Open anchored flyout"
                onClicked: Collections.flyout = !Collections.flyout
                Flyout {
                    shown: Collections.flyout
                    onDismissed: Collections.flyout = false
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
                    y: -height - 6
                    width: 280
                    contentItem: ColumnLayout {
                        Label { text: "Palette queue details"; font.weight: Font.DemiBold }
                        Caption { Layout.fillWidth: true; text: "A Popup placed at its button. Roc knows whether it is open." }
                    }
                }
            }
            Caption { text: Collections.flyout ? "Flyout: Open" : "Flyout: Closed" }
        }
    }
}
