import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import QtGraphs

ApplicationWindow {
    id: window

    width: 640
    height: 480
    visible: true
    title: "Savings"

    function money(value) { return Number(value).toLocaleString(Qt.locale(), "f", 2) }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12

        GridLayout {
            columns: 3
            Label { text: "Per month" }
            Slider {
                Layout.fillWidth: true
                Accessible.name: "Per month"
                from: 0; to: 1000; stepSize: 10
                value: Savings.monthly
                onMoved: Savings.monthly = value
            }
            Label { Layout.preferredWidth: 60; text: Savings.monthly }

            Label { text: "Interest, % a year" }
            Slider {
                Layout.fillWidth: true
                Accessible.name: "Interest"
                from: 0; to: 12; stepSize: 0.25
                value: Savings.rate
                onMoved: Savings.rate = value
            }
            Label { text: Savings.rate }

            Label { text: "Years" }
            Slider {
                Layout.fillWidth: true
                Accessible.name: "Years"
                from: 1; to: 30; stepSize: 1
                value: Savings.years
                onMoved: Savings.years = value
            }
            Label { text: Savings.years }
        }

        // GraphsView, BarSeries and BarSet are C++ classes from Qt Graphs.
        GraphsView {
            Layout.fillWidth: true
            Layout.fillHeight: true

            axisX: BarCategoryAxis { categories: Savings.labels.values }
            axisY: ValueAxis { max: Math.max(1, Savings.highest); labelDecimals: 0 }

            BarSeries {
                barsType: BarSeries.BarsType.Stacked
                barDelegate: Rectangle {
                    id: bar
                    property color barColor // set by the series
                    // Qt 6.8 doesn't tell a bar its number, but its place does.
                    readonly property int index: parent ? Math.floor((x + width / 2) / parent.width * Savings.years) : 0
                    color: barColor
                    opacity: index + 1 === Savings.selected ? 1 : 0.6
                    Accessible.name: "bar " + (index + 1)
                    TapHandler { onTapped: Savings.barClicked(bar.index) }
                }
                BarSet { label: "Paid in"; color: "steelblue"; values: Savings.paid.values }
                BarSet { label: "Interest"; color: "seagreen"; values: Savings.interest.values }
            }
        }

        Label {
            Layout.alignment: Qt.AlignHCenter
            Accessible.name: "year " + Savings.selected + ": " + Math.round(Savings.selected_total)
            text: "After " + Savings.selected + " years: " + window.money(Savings.selected_total)
                + ", of which " + window.money(Savings.selected_total - Savings.selected_paid) + " is interest"
        }
    }
}
