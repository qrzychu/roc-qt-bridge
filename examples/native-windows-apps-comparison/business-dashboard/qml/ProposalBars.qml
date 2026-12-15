import QtQuick
import QtQuick.Controls.FluentWinUI3

// Bars for each proposal: either what two other weights do to its score, or
// what a pallet costs.
Column {
    id: plot

    required property Look look
    required property var proposals
    required property bool sensitivity

    readonly property var changes: [].concat(...proposals.map(p => [Math.abs(p.low_change), Math.abs(p.high_change)]))
    readonly property real most: sensitivity ? Math.max(1, ...changes) : Math.max(2.5, ...proposals.map(p => p.per_pallet))
    readonly property real start: 170
    // Changes go both ways from the middle. Both leave room for the numbers.
    readonly property real zero: sensitivity ? start + (width - start) / 2 : start
    readonly property real unit: (sensitivity ? (width - start) / 2 - 44 : width - start - 56) / most

    spacing: 6

    Row {
        visible: plot.sensitivity
        spacing: 6
        Rectangle { width: 12; height: 12; radius: 2; color: plot.look.first; anchors.verticalCenter: parent.verticalCenter }
        Label { text: "Impact " + Quarter.low_weight + "%"; font.pixelSize: 12; rightPadding: 12 }
        Rectangle { width: 12; height: 12; radius: 2; color: plot.look.second; anchors.verticalCenter: parent.verticalCenter }
        Label { text: "Impact " + Quarter.high_weight + "%"; font.pixelSize: 12 }
    }
    Repeater {
        model: plot.proposals
        Rectangle {
            id: row
            required property var modelData
            width: plot.width
            height: 54
            radius: 4
            color: Qt.alpha(plot.look.text, Quarter.proposal === modelData.key ? 0.08 : 0)
            Label { x: 8; anchors.verticalCenter: parent.verticalCenter; text: row.modelData.name }
            Repeater {
                model: plot.sensitivity ? [row.modelData.low_change, row.modelData.high_change] : [row.modelData.per_pallet]
                Item {
                    id: bar
                    required property real modelData
                    required property int index
                    readonly property real size: Math.abs(modelData) * plot.unit
                    y: plot.sensitivity ? 8 + index * 20 : 18
                    Rectangle {
                        x: plot.zero - (bar.modelData < 0 ? bar.size : 0)
                        width: bar.size
                        height: 18
                        radius: 3
                        color: bar.index ? plot.look.second : plot.look.first
                    }
                    Label {
                        x: bar.modelData < 0 ? plot.zero - bar.size - width - 6 : plot.zero + bar.size + 6
                        height: 18
                        verticalAlignment: Text.AlignVCenter
                        font.pixelSize: 12
                        text: plot.sensitivity ? (bar.modelData > 0 ? "+" : "") + bar.modelData.toFixed(1) : "$" + bar.modelData.toFixed(2)
                    }
                }
            }
            // Zero, or the price to compare with.
            Rectangle { x: plot.zero + (plot.sensitivity ? 0 : 2.5 * plot.unit); y: -3; width: 1.5; height: 60; color: plot.look.quiet }
            TapHandler { onTapped: Quarter.setProposal(row.modelData.key) }
        }
    }
}
