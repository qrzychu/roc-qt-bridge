import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// The four projects compared, to choose one for the plan.
ScrollView {
    id: page

    required property Look look

    contentWidth: availableWidth

    ColumnLayout {
        width: page.availableWidth - 4
        spacing: 12

        Label { text: Quarter.investment_summary; font { pixelSize: 18; weight: Font.DemiBold } }

        RowLayout {
            spacing: 18
            ColumnLayout {
                Label { text: "Review lens" }
                Choice {
                    id: lens
                    Accessible.name: "Review lens"
                    implicitWidth: 200
                    options: [
                        { key: "priority", label: "Impact and readiness" },
                        { key: "sensitivity", label: "Weight sensitivity" },
                        { key: "cost", label: "Cost per pallet" }
                    ]
                    current: Quarter.lens
                    onChosen: key => Quarter.lens = key
                }
            }
            ColumnLayout {
                Label { text: "Quadrant" }
                Choice {
                    Accessible.name: "Quadrant"
                    implicitWidth: 170
                    options: [
                        { key: "all", label: "All proposals" },
                        { key: "now", label: "Ready to invest" },
                        { key: "prepare", label: "Prepare first" },
                        { key: "quick", label: "Quick wins" },
                        { key: "wait", label: "Defer" }
                    ]
                    current: Quarter.filter
                    onChosen: key => Quarter.filter = key
                }
            }
            ColumnLayout {
                Label { text: "Impact " + Quarter.weight + "%  /  Readiness " + (100 - Quarter.weight) + "%" }
                Slider {
                    Layout.fillWidth: true
                    Accessible.name: "Impact weight"
                    to: 100
                    stepSize: 5
                    value: Quarter.weight
                    onMoved: Quarter.weight = value
                }
            }
            ColumnLayout {
                Label { text: "Threshold " + Quarter.threshold + "/100" }
                Slider {
                    Layout.fillWidth: true
                    Accessible.name: "Quadrant threshold"
                    to: 100
                    stepSize: 5
                    value: Quarter.threshold
                    onMoved: Quarter.threshold = value
                }
            }
            Button { text: "Reset weights"; Layout.alignment: Qt.AlignBottom; onClicked: Quarter.resetWeights() }
        }

        RowLayout {
            spacing: 12
            uniformCellSizes: true
            Panel {
                look: page.look
                heading: lens.currentText
                Layout.fillHeight: true
                ProposalMap {
                    visible: Quarter.lens === "priority"
                    Layout.fillWidth: true
                    look: page.look
                    proposals: Quarter.proposals.values
                }
                ProposalBars {
                    visible: Quarter.lens !== "priority"
                    Layout.fillWidth: true
                    look: page.look
                    proposals: Quarter.proposals.values
                    sensitivity: Quarter.lens === "sensitivity"
                }
                Item { Layout.fillHeight: true }
                Note {
                    look: page.look
                    text: Quarter.lens === "priority" ? "Out of 100. The lines are the threshold, which counts as reached on the line."
                        : Quarter.lens === "sensitivity" ? "What the score does with 20 points less and more weight on impact, in points."
                        : "The purchase divided by the pallets it handled in a year of the pilot. The line is at $2.50."
                }
            }
            Panel {
                look: page.look
                heading: "Underlying figures"
                Layout.fillHeight: true
                Table {
                    look: page.look
                    kind: "proposal"
                    columns: [
                        { title: "Proposal", field: "name", width: 0 },
                        { title: "Score", field: "score", width: 60 },
                        { title: "Impact", field: "impact", width: 66 },
                        { title: "Readiness", field: "readiness", width: 88 },
                        { title: "Cost", field: "cost", width: 78 },
                        { title: "Status", field: "status", width: 120 }
                    ].slice(0, page.width < 1150 ? 5 : 6) // the status is below it too
                    rows: Quarter.proposals.values
                    picked: Quarter.proposal
                    onRowClicked: key => Quarter.setProposal(key)
                }
                Label { text: Quarter.proposal_note; Layout.fillWidth: true; Layout.topMargin: 8; wrapMode: Text.Wrap }
                Button { text: "Add to weekly plan"; highlighted: true; enabled: Quarter.can_add; onClicked: Quarter.addToPlan() }
                Item { Layout.fillHeight: true }
            }
        }
    }
}
