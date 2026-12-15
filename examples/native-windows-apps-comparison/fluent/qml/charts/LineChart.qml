import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Shapes
import "series.js" as Series

// Lines over the same steps. `series`: a list of { label, values }. Point at it
// for the values of a step.
Item {
    id: chart

    property var series: []
    property real highest: 60
    property real tick: 20
    property string unit
    readonly property bool dark: palette.windowText.hslLightness > 0.5
    readonly property int steps: series.length ? series[0].values.length : 0
    readonly property int pointed: hover.hovered ? Math.max(0, Math.min(steps - 1, Math.round((hover.point.position.x - plot.x) / plot.width * (steps - 1)))) : -1

    function xOf(step) { return steps > 1 ? step / (steps - 1) * plot.width : 0 }
    function yOf(value) { return plot.height * (1 - value / highest) }

    implicitHeight: 190

    HoverHandler { id: hover }

    Legend { id: legend; labels: chart.series.map(line => line.label) }

    Item {
        id: plot
        anchors { fill: parent; leftMargin: 28; rightMargin: 34; topMargin: legend.height + 14; bottomMargin: 20 }

        Repeater {
            model: Math.floor(chart.highest / chart.tick) + 1
            Rectangle {
                required property int index
                y: chart.yOf(index * chart.tick)
                width: plot.width
                height: 1
                color: Qt.alpha(palette.windowText, 0.1)
                Label {
                    anchors { right: parent.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    text: parent.index * chart.tick
                    font.pixelSize: 11
                    color: Qt.alpha(palette.windowText, 0.6)
                }
            }
        }
        Repeater {
            model: chart.steps
            Label {
                required property int index
                x: chart.xOf(index) - width / 2
                y: plot.height + 4
                text: index + 1
                font.pixelSize: 11
                color: Qt.alpha(palette.windowText, 0.6)
            }
        }
        Rectangle {
            visible: chart.pointed >= 0
            x: chart.xOf(chart.pointed)
            width: 1
            height: plot.height
            color: Qt.alpha(palette.windowText, 0.4)
        }
        Repeater {
            model: chart.series
            Item {
                id: line
                required property var modelData
                required property int index
                readonly property color color: Series.color(index, chart.dark)
                readonly property real last: modelData.values[chart.steps - 1]
                anchors.fill: parent
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    layer.enabled: true // without it, Qt 6.8 draws it outside the page too
                    ShapePath {
                        strokeColor: line.color
                        strokeWidth: 2
                        fillColor: "transparent"
                        joinStyle: ShapePath.RoundJoin
                        capStyle: ShapePath.RoundCap
                        PathPolyline { path: line.modelData.values.map((value, step) => Qt.point(chart.xOf(step), chart.yOf(value))) }
                    }
                }
                Rectangle {
                    readonly property int step: chart.pointed >= 0 ? chart.pointed : chart.steps - 1
                    x: chart.xOf(step) - width / 2
                    y: chart.yOf(line.modelData.values[step]) - height / 2
                    width: 10; height: 10; radius: 5
                    color: line.color
                    border { width: 1; color: palette.alternateBase }
                }
                Label {
                    x: plot.width + 8
                    y: chart.yOf(line.last) - height / 2
                    text: line.last
                    font { pixelSize: 12; weight: Font.DemiBold }
                }
            }
        }
    }
    ToolTip {
        visible: chart.pointed >= 0
        x: Math.min(chart.width - width, plot.x + chart.xOf(chart.pointed) + 10)
        y: plot.y
        text: chart.series.map(line => line.label + ": " + line.values[Math.max(0, chart.pointed)] + " " + chart.unit).join("\n")
    }
}
