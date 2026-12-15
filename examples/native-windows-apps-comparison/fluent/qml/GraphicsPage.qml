import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import QtQuick.Shapes
import "fluent"
import "charts"

DemoPage {
    DemoCard {
        wide: true
        title: "Retained Vector Canvas"
        caption: "Drag to move, turn the wheel to zoom, click a stage."
        Rectangle {
            id: canvas
            Layout.fillWidth: true
            implicitHeight: 220
            radius: 6
            clip: true
            color: Qt.alpha(palette.windowText, 0.03)
            border.color: Qt.alpha(palette.windowText, 0.09)

            // Where the scene is while it is dragged; Roc is told at the end.
            DragHandler {
                id: pan
                target: null
                grabPermissions: PointerHandler.TakeOverForbidden // a press on a stage is a click
                onActiveChanged: if (!active) Graphics.panTo(Math.round(scene.x), Math.round(scene.y))
            }
            WheelHandler { onWheel: event => Graphics.zoomBy(event.angleDelta.y > 0 ? 1.1 : 0.9) }

            Item {
                id: scene
                x: Graphics.x + (pan.active ? pan.activeTranslation.x : 0)
                y: Graphics.y + (pan.active ? pan.activeTranslation.y : 0)
                scale: Graphics.zoom
                transformOrigin: Item.TopLeft
                width: 660
                height: 220
                Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    layer.enabled: true // without it, Qt 6.8 draws it outside the page too
                    ShapePath {
                        strokeColor: Qt.alpha(palette.windowText, 0.35)
                        strokeWidth: 2
                        fillColor: "transparent"
                        PathPolyline { path: Graphics.nodes.values.map(node => Qt.point(node.x, node.y)) }
                    }
                }
                Repeater {
                    model: Graphics.nodes
                    AbstractButton {
                        id: node
                        required property graphicsNodesRow modelData
                        readonly property bool chosen: modelData.id === Graphics.node
                        x: modelData.x - width / 2
                        y: modelData.y - 22
                        width: 110
                        height: 70
                        text: modelData.label
                        onClicked: Graphics.node = modelData.id
                        background: Item {
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 44; height: 44; radius: 22
                                color: palette.alternateBase
                                border { width: node.chosen ? 3 : 1; color: node.chosen ? palette.accent : Qt.alpha(palette.windowText, 0.35) }
                                Rectangle { anchors.centerIn: parent; width: 26; height: 26; radius: 13; color: palette.accent; opacity: node.chosen ? 1 : node.hovered ? 0.7 : 0.45 }
                            }
                        }
                        contentItem: Label { text: node.text; topPadding: 46; horizontalAlignment: Text.AlignHCenter; font.weight: node.chosen ? Font.DemiBold : Font.Normal }
                    }
                }
            }
        }
        RowLayout {
            spacing: 8
            ColumnLayout {
                spacing: 2
                Label { Layout.fillWidth: true; text: Graphics.selected; elide: Text.ElideRight }
                Caption { text: Graphics.view }
            }
            Button { text: "Zoom 1.5x"; onClicked: Graphics.zoomTo(1.5) }
            Button { text: "Reset view"; onClicked: Graphics.resetView() }
        }
    }
    DemoCard {
        title: "Micro-Charts & Format Readouts"
        caption: "Small pictures of values, and numbers as three countries write them."
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: Look.gap
            Label { Layout.fillWidth: true; Layout.preferredWidth: 1; text: "Frame rate" }
            Label { Layout.fillWidth: true; Layout.preferredWidth: 1; text: "Frame time" }
            Sparkline { Layout.fillWidth: true; Layout.preferredWidth: 1; values: Graphics.frame_rates.values }
            Row {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignBottom
                spacing: 2
                Repeater {
                    model: Graphics.frame_times
                    Rectangle {
                        required property double modelData
                        anchors.bottom: parent?.bottom
                        width: 14
                        height: modelData * 6
                        topLeftRadius: 3
                        topRightRadius: 3
                        color: palette.accent
                    }
                }
            }
        }
        Choice {
            label: "Format locale"
            options: [{ key: "en-US", label: "English (US)" }, { key: "de-DE", label: "Deutsch (DE)" }, { key: "ja-JP", label: "Japanese (JP)" }]
            key: Graphics.locale
            onChosen: key => Graphics.locale = key
        }
        Label { text: Graphics.amounts }
        Caption { text: Graphics.sizes }
    }
    DemoCard {
        title: "Platform Mix (DonutChart)"
        caption: "Sample values."
        DonutChart { Layout.fillWidth: true; slices: Graphics.donut.values }
    }
    DemoCard {
        title: "Render Throughput (LineChart)"
        caption: "Frames per second, week by week. Sample values."
        LineChart {
            Layout.fillWidth: true
            unit: "FPS"
            series: [{ label: "Scene graph", values: Graphics.throughput.values }, { label: "Before", values: Graphics.throughput_before.values }]
        }
    }
    DemoCard {
        title: "Controls vs Specs (BarChart)"
        caption: "How many of each a category has. Sample values."
        BarChart {
            Layout.fillWidth: true
            groups: Graphics.bar_groups.values
            series: [{ label: "Controls", values: Graphics.bar_controls.values }, { label: "Specs", values: Graphics.bar_specs.values }]
        }
    }
}
