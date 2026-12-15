import QtQuick
import QtQuick.Controls.FluentWinUI3
import "series.js" as Series

// Groups of bars next to each other. `series`: a list of { label, values }, with
// a value for each group.
Item {
    id: chart

    property var groups: []
    property var series: []
    property real highest: 20
    property real tick: 5
    readonly property bool dark: palette.windowText.hslLightness > 0.5

    implicitHeight: 190

    Legend { id: legend; labels: chart.series.map(bars => bars.label) }

    Item {
        id: plot
        anchors { fill: parent; leftMargin: 28; topMargin: legend.height + 14; bottomMargin: 20 }

        Repeater {
            model: Math.floor(chart.highest / chart.tick) + 1
            Rectangle {
                required property int index
                y: plot.height * (1 - index * chart.tick / chart.highest)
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
            model: chart.groups
            Item {
                id: group
                required property string modelData
                required property int index
                width: plot.width / chart.groups.length
                height: plot.height
                x: index * width
                Row {
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                    spacing: 2
                    Repeater {
                        model: chart.series
                        Rectangle {
                            id: bar
                            required property var modelData
                            required property int index
                            readonly property real value: modelData.values[group.index]
                            anchors.bottom: parent.bottom
                            width: Math.min(24, group.width / 3)
                            height: plot.height * value / chart.highest
                            topLeftRadius: 4
                            topRightRadius: 4
                            color: Series.color(index, chart.dark)
                            opacity: hover.hovered ? 0.8 : 1
                            HoverHandler { id: hover }
                            ToolTip.visible: hover.hovered
                            ToolTip.text: group.modelData + " · " + modelData.label + ": " + value
                        }
                    }
                }
                Label {
                    anchors { horizontalCenter: parent.horizontalCenter; top: parent.bottom; topMargin: 4 }
                    text: group.modelData
                    font.pixelSize: 11
                    color: Qt.alpha(palette.windowText, 0.6)
                }
            }
        }
    }
}
