import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import QtQuick.Shapes
import "series.js" as Series

// The parts of a whole, with the first one in the middle. `slices`: a list of
// { label, value } that add up to 100.
RowLayout {
    id: chart

    property var slices: []
    readonly property bool dark: palette.windowText.hslLightness > 0.5

    spacing: 20

    Item {
        id: donut
        Layout.alignment: Qt.AlignVCenter
        implicitWidth: 150
        implicitHeight: 150
        Repeater {
            model: chart.slices
            Shape {
                id: slice
                required property var modelData
                required property int index
                readonly property real before: chart.slices.slice(0, index).reduce((sum, other) => sum + other.value, 0)
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                layer.enabled: true // without it, Qt 6.8 draws it outside the page too
                ShapePath {
                    strokeColor: Series.color(slice.index, chart.dark)
                    strokeWidth: 22
                    fillColor: "transparent"
                    capStyle: ShapePath.FlatCap
                    PathAngleArc {
                        centerX: donut.width / 2
                        centerY: donut.height / 2
                        radiusX: donut.width / 2 - 12
                        radiusY: radiusX
                        // A gap of two pixels.
                        startAngle: slice.before * 3.6 - 90 + 1
                        sweepAngle: slice.modelData.value * 3.6 - 2
                    }
                }
            }
        }
        Column {
            anchors.centerIn: parent
            Label { anchors.horizontalCenter: parent.horizontalCenter; text: chart.slices[0].value + "%"; font { pixelSize: 24; weight: Font.DemiBold } }
            Label { anchors.horizontalCenter: parent.horizontalCenter; text: chart.slices[0].label; font.pixelSize: 12; color: Qt.alpha(palette.windowText, 0.72) }
        }
    }
    ColumnLayout {
        Layout.alignment: Qt.AlignVCenter
        spacing: 8
        Repeater {
            model: chart.slices
            RowLayout {
                id: entry
                required property var modelData
                required property int index
                spacing: 8
                Rectangle { implicitWidth: 10; implicitHeight: 10; radius: 2; color: Series.color(entry.index, chart.dark) }
                Label { Layout.fillWidth: true; text: entry.modelData.label }
                Label { text: entry.modelData.value + "%"; font.weight: Font.DemiBold }
            }
        }
    }
}
