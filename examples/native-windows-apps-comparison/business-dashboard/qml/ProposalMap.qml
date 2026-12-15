import QtQuick
import QtQuick.Controls.FluentWinUI3

// Impact against readiness, with the threshold as a cross.
Item {
    id: plot

    required property Look look
    required property var proposals

    implicitHeight: 320

    component Small: Label {
        font.pixelSize: 11
        color: plot.look.quiet
    }

    Item {
        id: map
        readonly property real start: Math.min(50, Quarter.threshold)
        function part(value) { return (value - start) / (100 - start) }

        anchors { fill: parent; leftMargin: 34; bottomMargin: 24; topMargin: 8; rightMargin: 12 }
        Rectangle { anchors.fill: parent; color: "transparent"; border.color: plot.look.line }
        Rectangle { x: map.part(Quarter.threshold) * map.width; width: 1; height: map.height; color: plot.look.quiet }
        Rectangle { y: (1 - map.part(Quarter.threshold)) * map.height; height: 1; width: map.width; color: plot.look.quiet }

        Small { text: "Ready to invest"; anchors { right: parent.right; top: parent.top; margins: 6 } }
        Small { text: "Prepare first"; anchors { left: parent.left; top: parent.top; margins: 6 } }
        Small { text: "Quick wins"; anchors { right: parent.right; bottom: parent.bottom; margins: 6 } }
        Small { text: "Defer"; anchors { left: parent.left; bottom: parent.bottom; margins: 6 } }

        Repeater {
            model: plot.proposals
            Item {
                id: dot
                required property var modelData
                readonly property bool picked: Quarter.proposal === modelData.key
                x: map.part(modelData.readiness) * map.width
                y: (1 - map.part(modelData.impact)) * map.height
                Rectangle {
                    anchors.centerIn: parent
                    width: dot.picked ? 16 : 12; height: width; radius: width / 2
                    color: plot.look.first
                    border { width: 2; color: dot.picked ? plot.look.text : plot.look.card }
                    TapHandler { margin: 8; onTapped: Quarter.setProposal(dot.modelData.key) }
                }
                Label {
                    id: name
                    // The name goes where there is room for it.
                    x: dot.x > map.width - width - 16 ? -width - 12 : 12
                    y: -height / 2
                    text: dot.modelData.name
                    font.weight: dot.picked ? Font.DemiBold : Font.Normal
                }
            }
        }

        Small { text: "100"; anchors { right: parent.left; rightMargin: 6; top: parent.top } }
        Small { text: "Impact"; rotation: -90; anchors { horizontalCenter: parent.left; horizontalCenterOffset: -16; verticalCenter: parent.verticalCenter } }
        Small { text: map.start; anchors { right: parent.left; rightMargin: 6; bottom: parent.bottom } }
        Small { text: map.start; anchors { left: parent.left; top: parent.bottom; topMargin: 4 } }
        Small { text: "Readiness"; anchors { horizontalCenter: parent.horizontalCenter; top: parent.bottom; topMargin: 4 } }
        Small { text: "100"; anchors { right: parent.right; top: parent.bottom; topMargin: 4 } }
    }
}
