import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import QtGraphs

// The closed weeks: what happened, what was decided and what came of it.
ScrollView {
    id: page

    required property Look look

    contentWidth: availableWidth

    ColumnLayout {
        width: page.availableWidth - 4
        spacing: 12

        Goals { look: page.look }

        Panel {
            look: page.look
            heading: "Closed weeks"
            Label { visible: Quarter.closed_weeks.count === 0; text: "Advance a week to start the quarter log." }

            ColumnLayout {
                visible: Quarter.closed_weeks.count > 0
                spacing: 8

                Note { look: page.look; text: "Profit by week, in dollars  ·  Click a week to review it" }
                Plot {
                    look: page.look
                    Layout.preferredHeight: 170
                    axisX: BarCategoryAxis { categories: Quarter.week_names.values; gridVisible: false; lineVisible: false }
                    axisY: ValueAxis {
                        min: Math.floor(Math.min(0, ...Quarter.week_profits.values) / 10000) * 10000
                        max: Math.ceil(Math.max(10000, ...Quarter.week_profits.values) / 10000) * 10000
                        tickInterval: 10000
                        labelDecimals: 0
                        subGridVisible: false
                        lineVisible: false
                    }
                    BarSeries {
                        barWidth: Math.min(0.6, 0.06 * Quarter.week_names.count)
                        barDelegate: Rectangle {
                            id: bar
                            property color barColor // set by the series
                            // Qt 6.8 doesn't tell a bar its number, but its place does.
                            readonly property int week: parent ? Math.floor((x + width / 2) / parent.width * Quarter.week_names.count) + 1 : 0
                            color: barColor
                            topLeftRadius: 3
                            topRightRadius: 3
                            opacity: week === Quarter.log_week ? 1 : 0.55
                            Accessible.name: "profit of week " + week
                            TapHandler { onTapped: Quarter.setPickedWeek(bar.week) }
                        }
                        BarSet { color: page.look.first; values: Quarter.week_profits.values }
                    }
                }
                Label { text: Quarter.log_title; font { pixelSize: 16; weight: Font.DemiBold } Layout.topMargin: 8 }
                Label { text: Quarter.log_detail; Layout.fillWidth: true; wrapMode: Text.Wrap }
                Label { text: Quarter.log_choices; color: page.look.quiet; Layout.fillWidth: true; wrapMode: Text.Wrap }
                Label { text: Quarter.log_result; Layout.fillWidth: true; wrapMode: Text.Wrap }
                Table {
                    look: page.look
                    kind: "log"
                    keyField: "week"
                    textColumns: 2
                    columns: [
                        { title: "Week", field: "week", width: 70 },
                        { title: "Incident", field: "incident", width: 0 },
                        { title: "Ordered", field: "demand", width: 90 },
                        { title: "Delivered", field: "delivered", width: 90 },
                        { title: "Service", field: "service", width: 90 },
                        { title: "Margin", field: "margin", width: 90 },
                        { title: "Lost", field: "losses", width: 70 },
                        { title: "Profit", field: "profit", width: 100 },
                        { title: "Capital", field: "capital", width: 100 }
                    ]
                    rows: Quarter.closed_weeks.values
                    picked: Quarter.log_week
                    onRowClicked: week => Quarter.setPickedWeek(week)
                }
            }
        }
    }
}
