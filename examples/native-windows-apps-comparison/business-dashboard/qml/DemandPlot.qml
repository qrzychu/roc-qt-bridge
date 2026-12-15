import QtQuick
import QtQuick.Shapes
import QtQuick.Controls.FluentWinUI3

// Orders by week: closed weeks as a solid line, booked ones dashed, and where
// 8 of 10 scenarios end up as a band. Qt Graphs 6.8 has no dashed lines, so
// these are shapes. Click a week for its numbers.
Item {
    id: plot

    required property Look look
    required property var weeks
    required property int capacity
    required property int picked
    signal weekClicked(int week)

    readonly property int lowest: 800
    readonly property int highest: 1300
    readonly property real axisWidth: 44
    readonly property real axisHeight: 24

    readonly property var closed: weeks.filter(w => w.closed)
    readonly property var open: weeks.filter(w => !w.closed)

    function xOf(week) { return axisWidth + 20 + (week - 1) * (width - axisWidth - 40) / 12 }
    function yOf(pallets) {
        const inside = Math.max(lowest, Math.min(highest, pallets))
        return 8 + (highest - inside) / (highest - lowest) * (height - axisHeight - 8)
    }
    function line(weeks, field) { return weeks.map(w => Qt.point(xOf(w.week), yOf(w[field]))) }

    implicitHeight: 210

    Repeater {
        model: [800, 900, 1000, 1100, 1200, 1300]
        Item {
            id: level
            required property int modelData
            y: plot.yOf(modelData)
            width: plot.width
            Label { anchors.verticalCenter: parent.verticalCenter; text: level.modelData; font.pixelSize: 11; color: plot.look.quiet }
            Rectangle { x: plot.axisWidth; width: parent.width - x; height: 1; color: plot.look.line }
        }
    }
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            fillColor: Qt.alpha(plot.look.first, 0.18)
            PathPolyline { path: plot.line(plot.open, "high").concat(plot.line(plot.open, "low").reverse()) }
        }
        ShapePath {
            strokeColor: plot.look.first
            strokeWidth: 2
            strokeStyle: ShapePath.DashLine
            dashPattern: [3, 2]
            fillColor: "transparent"
            PathPolyline { path: plot.line(plot.closed.slice(-1).concat(plot.open), "demand") }
        }
        ShapePath {
            strokeColor: plot.look.first
            strokeWidth: 2
            fillColor: "transparent"
            PathPolyline { path: plot.line(plot.closed, "demand") }
        }
        ShapePath {
            strokeColor: plot.look.bad
            strokeWidth: 1.5
            strokeStyle: ShapePath.DashLine
            dashPattern: [1.5, 2]
            fillColor: "transparent"
            startX: plot.axisWidth; startY: plot.yOf(plot.capacity)
            PathLine { x: plot.width; y: plot.yOf(plot.capacity) }
        }
    }
    Repeater {
        model: plot.weeks
        Item {
            id: week
            required property var modelData
            readonly property bool picked: modelData.week === plot.picked
            x: plot.xOf(modelData.week) - width / 2
            width: (plot.width - plot.axisWidth - 40) / 12
            height: plot.height
            Accessible.name: "week " + modelData.week

            Rectangle {
                readonly property real size: week.picked ? 14 : 10
                anchors.horizontalCenter: parent.horizontalCenter
                y: plot.yOf(week.modelData.demand) - size / 2
                width: size; height: size; radius: size / 2
                color: plot.look.first
                border { width: 2; color: week.picked ? plot.look.text : plot.look.card }
            }
            Label {
                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                text: "W" + week.modelData.week
                font { pixelSize: 11; weight: week.picked ? Font.Bold : Font.Normal }
                color: week.modelData.closed ? plot.look.text : plot.look.quiet
            }
            TapHandler { onTapped: plot.weekClicked(week.modelData.week) }
            HoverHandler { id: hover }
            ToolTip.visible: hover.hovered
            ToolTip.text: week.modelData.demand + (week.modelData.closed ? " ordered" : " booked, " + week.modelData.low + "–" + week.modelData.high + " likely")
        }
    }
}
