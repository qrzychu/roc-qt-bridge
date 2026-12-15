import QtQuick
import QtQuick.Controls.FluentWinUI3
import "series.js" as Series

// The names of a chart's series next to their colors.
Row {
    id: legend

    property var labels: []

    spacing: 14
    Repeater {
        model: legend.labels
        Row {
            required property string modelData
            required property int index
            spacing: 6
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 10; height: 10; radius: 2
                color: Series.color(parent.index, palette.windowText.hslLightness > 0.5)
            }
            Label { text: parent.modelData; font.pixelSize: 12; color: Qt.alpha(palette.windowText, 0.72) }
        }
    }
}
