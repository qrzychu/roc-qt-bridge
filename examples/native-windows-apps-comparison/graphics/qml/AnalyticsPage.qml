import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

ScrollView {
    id: page

    required property var colors
    required property color line

    contentWidth: availableWidth
    clip: true

    component Chart: Card {
        id: chart
        property string title
        property alias shapes: drawing.shapes
        property real chartWidth: 420
        property real chartHeight: 200

        colors: page.colors
        line: page.line
        Label { text: chart.title; font.weight: Font.DemiBold }
        Drawing {
            id: drawing
            Layout.fillWidth: true
            Layout.maximumWidth: chart.chartWidth
            Layout.preferredHeight: chart.chartHeight
            Layout.alignment: Qt.AlignHCenter
            Accessible.name: chart.title + " chart"
            world: Qt.size(chart.chartWidth, chart.chartHeight) // smaller if there is no room
            colors: page.colors
        }
    }

    ColumnLayout {
        width: page.availableWidth
        spacing: 12

        Card {
            Layout.fillWidth: true
            colors: page.colors
            line: page.line
            RowLayout {
                Label { text: "Quarterly telemetry"; font.weight: Font.DemiBold; Layout.fillWidth: true }
                Button { text: Report.table_shown ? "Hide data table" : "Show data table"; onClicked: Report.toggleTable() }
            }
            RowLayout {
                Repeater {
                    model: Report.legend
                    CheckBox {
                        id: entry
                        required property reportLegendRow modelData
                        text: modelData.name
                        checked: modelData.shown
                        onToggled: Report.toggleLine(modelData.name)
                        Rectangle {
                            anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                            height: 2
                            color: page.colors[entry.modelData.color]
                        }
                    }
                }
            }
            Drawing {
                Layout.fillWidth: true
                Layout.maximumWidth: 860
                Layout.preferredHeight: 220
                Layout.alignment: Qt.AlignHCenter
                Accessible.name: "Quarterly telemetry line chart"
                world: Qt.size(860, 220)
                shapes: Report.lines
                colors: page.colors
            }
            ListView {
                Layout.fillWidth: true
                Layout.preferredHeight: 6 * 30
                Accessible.name: "Telemetry table"
                visible: Report.table_shown
                clip: true
                model: Report.table
                delegate: ItemDelegate {
                    id: row
                    required property reportTableRow modelData
                    objectName: modelData.key
                    width: ListView.view.width
                    height: 30
                    highlighted: modelData.selected
                    text: modelData.month
                    onClicked: Report.selectRow(modelData.key)
                    contentItem: RowLayout {
                        Label { text: row.modelData.month; Layout.preferredWidth: 90 }
                        Label { text: row.modelData.requests; Layout.preferredWidth: 110; horizontalAlignment: Text.AlignRight }
                        Label { text: row.modelData.hits; Layout.preferredWidth: 120; horizontalAlignment: Text.AlignRight }
                        Item { Layout.fillWidth: true }
                    }
                }
            }
        }
        GridLayout {
            columns: 2
            columnSpacing: 12
            rowSpacing: 12
            Chart { Layout.fillWidth: true; title: "Stacked capacity"; shapes: Report.areas }
            Chart { Layout.fillWidth: true; title: "Regional throughput"; shapes: Report.bars }
            Chart { Layout.fillWidth: true; title: "Latency histogram"; shapes: Report.histogram }
            Chart { Layout.fillWidth: true; title: "Throughput vs latency"; shapes: Report.scatter }
        }
        Chart {
            Layout.fillWidth: true
            title: "Weekday load matrix"
            shapes: Report.heatmap
            chartWidth: 850
            chartHeight: 212
        }
    }
}
