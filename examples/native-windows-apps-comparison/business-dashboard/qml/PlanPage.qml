import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// What the plan would bring this week, and the plan.
ScrollView {
    id: page

    required property Look look

    contentWidth: availableWidth

    ColumnLayout {
        width: page.availableWidth - 4
        spacing: 12

        RowLayout {
            spacing: 12
            uniformCellSizes: true
            Repeater {
                model: Quarter.metrics
                Rectangle {
                    id: card
                    required property quarterMetricsRow modelData
                    Layout.fillWidth: true
                    implicitHeight: numbers.implicitHeight + 24
                    radius: 8
                    color: page.look.card
                    border.color: page.look.line
                    ColumnLayout {
                        id: numbers
                        anchors { fill: parent; margins: 12; leftMargin: 16 }
                        spacing: 2
                        Label { text: card.modelData.name; color: page.look.quiet; font.weight: Font.DemiBold }
                        Label { text: card.modelData.value; font { pixelSize: 26; weight: Font.DemiBold } }
                        Label { text: card.modelData.note; color: page.look.quiet; font.pixelSize: 12; elide: Text.ElideRight; Layout.fillWidth: true }
                    }
                }
            }
        }

        RowLayout {
            spacing: 12

            ColumnLayout {
                spacing: 12
                Layout.alignment: Qt.AlignTop

                Panel {
                    look: page.look
                    heading: "Demand outlook"
                    RowLayout {
                        Note { look: page.look; text: "Orders by week  ·  Dashed forecast and 80% range  ·  Red line shows this week’s capacity" }
                        Label { text: Quarter.capacity_label; font.weight: Font.DemiBold; color: page.look.bad }
                    }
                    DemandPlot {
                        Layout.fillWidth: true
                        look: page.look
                        weeks: Quarter.weeks.values
                        capacity: Quarter.capacity
                        picked: Quarter.picked_week
                        onWeekClicked: week => Quarter.setPickedWeek(week)
                    }
                    Label { text: Quarter.week_note; font.weight: Font.DemiBold; Layout.fillWidth: true; wrapMode: Text.Wrap }
                }
                Panel {
                    look: page.look
                    heading: "Depot allocation"
                    Note { look: page.look; text: "Delivered / ordered pallets  ·  The vertical mark shows available spaces at each depot  ·  Click a depot for details" }
                    ColumnLayout {
                        spacing: 4
                        Repeater {
                            model: Quarter.depots
                            DepotBar {
                                required property quarterDepotsRow modelData
                                Layout.fillWidth: true
                                look: page.look
                                row: modelData
                                picked: Quarter.depot === modelData.key
                                onClicked: Quarter.setDepot(modelData.key)
                            }
                        }
                    }
                    Label { text: Quarter.depot_note; Layout.fillWidth: true; wrapMode: Text.Wrap }
                }
            }

            Panel {
                look: page.look
                heading: "Weekly decisions"
                Layout.fillWidth: false
                Layout.preferredWidth: Math.max(340, page.availableWidth * 0.36)
                Layout.alignment: Qt.AlignTop

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: incident.implicitHeight + 20
                    radius: 6
                    color: Qt.alpha(page.look.brand, 0.16)
                    ColumnLayout {
                        id: incident
                        anchors { fill: parent; margins: 10 }
                        spacing: 3
                        Label { text: Quarter.incident; font.weight: Font.DemiBold }
                        Label { text: Quarter.incident_detail; wrapMode: Text.Wrap; Layout.fillWidth: true }
                    }
                }

                Label { text: "Incident response"; Layout.topMargin: 4 }
                Choice {
                    Layout.fillWidth: true
                    Accessible.name: "Incident response"
                    enabled: !Quarter.finished
                    options: [
                        { key: "monitor", label: "Monitor only  ·  $0" },
                        { key: "reroute", label: "Reroute  ·  $2,200" },
                        { key: "expedite", label: "Expedite  ·  $5,000" }
                    ]
                    current: Quarter.response
                    onChosen: key => Quarter.response = key
                }
                Note { look: page.look; text: Quarter.response_note }

                Label { text: "Capacity priority"; Layout.topMargin: 4 }
                Choice {
                    Layout.fillWidth: true
                    Accessible.name: "Capacity priority"
                    enabled: !Quarter.finished
                    options: [
                        { key: "balanced", label: "Balanced across depots" },
                        { key: "north", label: "North Quay  ·  +24 spaces" },
                        { key: "central", label: "Central Market  ·  +24 spaces" },
                        { key: "south", label: "South Bay  ·  +24 spaces" }
                    ]
                    current: Quarter.priority
                    onChosen: key => Quarter.priority = key
                }
                Note { look: page.look; text: "Priority transfers 12 spaces from each other depot." }

                RowLayout {
                    Layout.topMargin: 4
                    Label { text: "Overtime shifts"; Layout.fillWidth: true }
                    Label { text: Quarter.overtime_label }
                }
                Slider {
                    Layout.fillWidth: true
                    Accessible.name: "Overtime shifts"
                    enabled: !Quarter.finished
                    to: 3
                    stepSize: 1
                    snapMode: Slider.SnapAlways
                    value: Quarter.overtime
                    onMoved: Quarter.overtime = value
                }
                Note { look: page.look; text: "Each shift adds 36 spaces across the network for $2,100." }

                Label { text: "Capital project"; Layout.topMargin: 4 }
                Choice {
                    Layout.fillWidth: true
                    Accessible.name: "Capital project"
                    enabled: !Quarter.finished
                    options: Quarter.projects.values
                    current: Quarter.project
                    onChosen: key => Quarter.project = key
                }
                Note { look: page.look; text: Quarter.project_note }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    font.weight: Font.DemiBold
                    text: Quarter.problem || Quarter.capital_after
                    color: Quarter.problem ? page.look.bad : page.look.text
                }
                Button { text: "Clear plan"; enabled: !Quarter.finished; onClicked: Quarter.clearPlan() }
            }
        }

        Goals { look: page.look }
    }
}
