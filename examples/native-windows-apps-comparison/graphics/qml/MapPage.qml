import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

Card {
    id: page

    spacing: 6

    RowLayout {
        Label { text: "Rainfall"; font.weight: Font.DemiBold }
        RangeSlider {
            Layout.preferredWidth: 260
            Accessible.name: "Annual rainfall (mm)"
            from: 400
            to: 1300
            stepSize: 50
            snapMode: RangeSlider.SnapAlways
            first.value: RegionMap.low
            first.onMoved: RegionMap.low = first.value
            second.value: RegionMap.high
            second.onMoved: RegionMap.high = second.value
        }
        Label { text: RegionMap.range }
        Item { Layout.fillWidth: true }
        Label { text: RegionMap.note; opacity: 0.7; font.pixelSize: 12 }
        // How the selection was made, for the tests.
        Text { objectName: "map-selection-mode"; text: RegionMap.chosen_by; visible: true; opacity: 0.01; Layout.preferredWidth: 1; clip: true }
    }

    RowLayout {
        spacing: 12

        ColumnLayout {
            Layout.fillWidth: true
            RowLayout {
                Repeater {
                    model: RegionMap.jumps
                    Button {
                        required property string modelData
                        text: modelData
                        onClicked: RegionMap.jump(modelData)
                    }
                }
                Item { Layout.fillWidth: true }
                Button { text: "−"; Accessible.name: "Zoom out"; onClicked: RegionMap.zoomOut() }
                Button { text: "+"; Accessible.name: "Zoom in"; onClicked: RegionMap.zoomIn() }
            }
            Drawing {
                objectName: "map"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 200
                Accessible.name: "Rainfall by region"
                clip: true
                world: Qt.size(520, 400)
                shapes: RegionMap.shapes
                view: RegionMap.view
                colors: page.colors
                onInput: event => RegionMap.canvas(event)

                Tip { about: RegionMap.tip; colors: page.colors }
            }
            RowLayout {
                Repeater {
                    model: RegionMap.legend
                    RowLayout {
                        id: entry
                        required property regionMapLegendRow modelData
                        Rectangle { implicitWidth: 12; implicitHeight: 12; color: page.colors[entry.modelData.color]; border.color: page.line }
                        Label { text: entry.modelData.text; font.pixelSize: 11 }
                    }
                }
            }
        }

        ColumnLayout {
            Layout.preferredWidth: 300
            Layout.maximumWidth: 300
            spacing: 0
            component Cell: Label { font.pixelSize: 13 }
            RowLayout {
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                Cell { text: "Region"; opacity: 0.7; Layout.preferredWidth: 100 }
                Cell { text: "Rainfall (mm)"; opacity: 0.7; Layout.preferredWidth: 90; horizontalAlignment: Text.AlignRight }
                Cell { text: "Band"; opacity: 0.7; Layout.leftMargin: 12; Layout.fillWidth: true }
            }
            ListView {
                id: table
                Layout.fillWidth: true
                Layout.fillHeight: true
                Accessible.name: "Regions"
                activeFocusOnTab: true
                clip: true
                model: RegionMap.regions
                currentIndex: RegionMap.row
                Keys.onUpPressed: RegionMap.selectNext(-1)
                Keys.onDownPressed: RegionMap.selectNext(1)
                Keys.onReturnPressed: RegionMap.showSelected()
                delegate: ItemDelegate {
                    id: row
                    required property regionMapRegionsRow modelData
                    objectName: modelData.id
                    width: ListView.view.width
                    height: 30
                    highlighted: modelData.selected
                    focusPolicy: Qt.NoFocus
                    text: modelData.name
                    onClicked: {
                        table.forceActiveFocus()
                        RegionMap.select(modelData.id)
                    }
                    contentItem: RowLayout {
                        opacity: row.modelData.shown ? 1 : 0.4
                        Cell { text: row.modelData.name; Layout.preferredWidth: 100 }
                        Cell { text: row.modelData.rainfall; Layout.preferredWidth: 90; horizontalAlignment: Text.AlignRight }
                        Cell { text: row.modelData.band; Layout.leftMargin: 12; Layout.fillWidth: true }
                    }
                }
            }
        }
    }

    RowLayout {
        ColumnLayout {
            Label { text: RegionMap.selected }
            Label { text: RegionMap.hovered; opacity: 0.7 }
            Label { text: RegionMap.readout; opacity: 0.7 }
        }
        Item { Layout.fillWidth: true }
        Button { text: "Clear selection"; onClicked: RegionMap.clearSelection() }
        Button { text: "Reset view"; enabled: RegionMap.moved; onClicked: RegionMap.reset() }
    }
}
