import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Dialogs
import QtQuick.Layouts
import QtGraphs

// The week's plan against doing nothing, and a copy of it to export.
ScrollView {
    id: page

    required property Look look

    readonly property var columns: [
        { title: "Driver", field: "label", width: 0 }, { title: "Plan", field: "plan", width: 0 },
        { title: "Forecast", field: "forecast", width: 0 }, { title: "Profit impact", field: "impact", width: 0 }
    ]

    contentWidth: availableWidth

    FileDialog {
        id: csvDialog
        fileMode: FileDialog.SaveFile
        defaultSuffix: "csv"
        nameFilters: ["CSV (*.csv)"]
        onAccepted: Quarter.exportCsv(selectedFile)
    }

    ColumnLayout {
        width: page.availableWidth - 4
        spacing: 12

        RowLayout {
            spacing: 12
            Label { text: "Weekly ledger"; font { pixelSize: 18; weight: Font.DemiBold } }
            Label { text: Quarter.ledger_week; color: page.look.quiet; Layout.fillWidth: true }
            Label { text: Quarter.ledger_headline; font { pixelSize: 18; weight: Font.DemiBold } }
        }
        RowLayout {
            spacing: 18
            Choice {
                Accessible.name: "Dataset"
                implicitWidth: 180
                options: [
                    { key: "posted", label: "Weekly ledger" },
                    { key: "missing", label: "Missing invoice" },
                    { key: "bad", label: "Unbalanced close" }
                ]
                current: Quarter.source
                onChosen: key => Quarter.source = key
            }
            Label { text: "Freight recovery" }
            Slider {
                Layout.fillWidth: true
                Accessible.name: "Freight recovery"
                to: 15
                stepSize: 1
                value: Quarter.recovery
                onMoved: Quarter.recovery = value
            }
            Label { text: Quarter.recovery_label; font.weight: Font.DemiBold }
            CheckBox { text: "Largest impact first"; checked: Quarter.by_impact; onToggled: Quarter.by_impact = checked }
            Button { text: "Reset"; onClicked: Quarter.resetLedger() }
        }

        Rectangle {
            visible: Quarter.ledger_problem !== ""
            Layout.fillWidth: true
            implicitHeight: problem.implicitHeight + 20
            radius: 8
            color: page.look.dark ? "#433519" : "#fff4ce"
            border.color: page.look.line
            Label {
                id: problem
                anchors { left: parent.left; right: parent.right; margins: 12; verticalCenter: parent.verticalCenter }
                text: Quarter.ledger_problem
                wrapMode: Text.Wrap
            }
        }
        Note {
            visible: Quarter.ledger_problem === ""
            look: page.look
            text: "Plan assumes no intervention this week. Freight credits are a what-if adjustment to this report only."
        }

        RowLayout {
            spacing: 12
            uniformCellSizes: true
            Panel {
                look: page.look
                heading: "Driver ledger"
                Layout.fillHeight: true
                Table {
                    look: page.look
                    kind: "driver"
                    columns: page.columns
                    rows: Quarter.ledger.values
                    picked: Quarter.driver
                    onRowClicked: key => Quarter.setDriver(key)
                }
                ColumnLayout {
                    Layout.topMargin: 8
                    spacing: 4
                    RowLayout {
                        spacing: 16
                        Label { text: Quarter.driver_heading; Accessible.name: "selected: " + text; font { pixelSize: 16; weight: Font.DemiBold } Layout.fillWidth: true }
                        Label { text: Quarter.driver_impact; font.weight: Font.DemiBold }
                    }
                    Label { text: Quarter.driver_amount }
                    Note { look: page.look; text: Quarter.driver_source }
                    Button { text: "Operating profit"; enabled: Quarter.driver !== "profit"; onClicked: Quarter.setDriver("profit") }
                }
                Item { Layout.fillHeight: true }
            }
            Panel {
                look: page.look
                heading: "Comparison"
                Layout.fillHeight: true
                TabBar {
                    id: tabs
                    TabButton { text: "Plan vs forecast"; width: implicitWidth }
                    TabButton { text: "Profit bridge"; width: implicitWidth }
                    TabButton { text: "Frozen"; width: implicitWidth }
                }
                StackLayout {
                    Layout.minimumWidth: 0
                    currentIndex: tabs.currentIndex
                    ColumnLayout {
                        RowLayout {
                            spacing: 6
                            Rectangle { implicitWidth: 12; implicitHeight: 12; radius: 2; color: page.look.first }
                            Label { text: "Plan"; font.pixelSize: 12; rightPadding: 12 }
                            Rectangle { implicitWidth: 12; implicitHeight: 12; radius: 2; color: page.look.second }
                            Label { text: "Forecast"; font.pixelSize: 12 }
                        }
                        Plot {
                            look: page.look
                            Layout.preferredHeight: 250
                            axisX: BarCategoryAxis { categories: Quarter.ledger.values.map(row => row.label); gridVisible: false; lineVisible: false }
                            axisY: ValueAxis {
                                max: Math.ceil(Math.max(20000, ...Quarter.ledger.values.map(row => Math.max(row.plan_value, row.forecast_value))) / 20000) * 20000
                                tickInterval: max / 4
                                labelDecimals: 0
                                subGridVisible: false
                                lineVisible: false
                            }
                            BarSeries {
                                barDelegate: Rectangle {
                                    id: bar
                                    property color barColor // set by the series
                                    // Qt 6.8 doesn't tell a bar its number, but its place does.
                                    readonly property int index: parent ? Math.floor((x + width / 2) / parent.width * Quarter.ledger.count) : 0
                                    readonly property string key: Quarter.ledger.values[index]?.key ?? ""
                                    color: barColor
                                    topLeftRadius: Math.min(3, height)
                                    topRightRadius: Math.min(3, height)
                                    opacity: Quarter.driver === "profit" || Quarter.driver === key ? 1 : 0.6
                                    TapHandler { onTapped: Quarter.setDriver(bar.key) }
                                }
                                BarSet { color: page.look.first; values: Quarter.ledger.values.map(row => row.plan_value) }
                                BarSet { color: page.look.second; values: Quarter.ledger.values.map(row => row.forecast_value) }
                            }
                        }
                    }
                    ColumnLayout {
                        BridgePlot { visible: Quarter.bridge.count > 0; Layout.fillWidth: true; look: page.look; steps: Quarter.bridge.values }
                        Label { visible: Quarter.bridge.count === 0; text: "Resolve the reconciliation issue to see the profit bridge."; Layout.fillWidth: true; wrapMode: Text.Wrap }
                        Item { Layout.fillHeight: true }
                    }
                    ColumnLayout {
                        Label { text: Quarter.frozen || "Nothing is frozen yet."; Layout.fillWidth: true; wrapMode: Text.Wrap; font.weight: Font.DemiBold }
                        Table { visible: Quarter.frozen !== ""; look: page.look; kind: "frozen"; columns: page.columns; rows: Quarter.frozen_rows.values }
                        Item { Layout.fillHeight: true }
                    }
                }
            }
        }

        RowLayout {
            spacing: 12
            CheckBox { text: "Selected driver only"; checked: Quarter.subset; onToggled: Quarter.subset = checked }
            Button { text: "Freeze for export"; highlighted: true; enabled: Quarter.can_freeze; onClicked: { Quarter.freeze(); tabs.currentIndex = 2 } }
            Button { text: "Export CSV…"; enabled: Quarter.frozen !== ""; onClicked: csvDialog.open() }
            Label { text: Quarter.finance_status; color: page.look.quiet; Layout.fillWidth: true; elide: Text.ElideRight }
        }
    }
}
