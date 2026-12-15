import QtQuick
import QtQuick.Controls.FluentWinUI3

// From the planned profit to the forecast, one step for each driver. Roc says
// where each bar starts and ends.
Item {
    id: plot

    required property Look look
    required property var steps

    readonly property real highest: Math.max(1, ...steps.map(s => Math.max(s.from, s.to)))
    readonly property real lowest: Math.min(0, ...steps.map(s => Math.min(s.from, s.to)))
    function yOf(value) { return 22 + (highest - value) / (highest - lowest) * (height - 50) }

    implicitHeight: 260

    Rectangle { y: plot.yOf(0); width: parent.width; height: 1; color: plot.look.quiet }
    Repeater {
        model: plot.steps
        Item {
            id: step
            required property var modelData
            required property int index
            readonly property real high: plot.yOf(Math.max(modelData.from, modelData.to))
            readonly property real low: plot.yOf(Math.min(modelData.from, modelData.to))
            width: plot.width / plot.steps.length
            height: plot.height
            x: index * width
            Accessible.name: "step " + modelData.label + ": " + modelData.text
            Rectangle {
                x: parent.width * 0.18
                width: parent.width * 0.64
                y: step.high
                height: Math.max(2, step.low - step.high)
                radius: 2
                color: step.modelData.kind === "Total" ? plot.look.first : step.modelData.kind === "Gain" ? plot.look.good : plot.look.bad
            }
            // To where the next one starts.
            Rectangle {
                visible: step.index < plot.steps.length - 1
                x: parent.width * 0.82
                width: parent.width * 0.36
                y: plot.yOf(step.modelData.to)
                height: 1
                color: plot.look.quiet
            }
            Label { anchors.horizontalCenter: parent.horizontalCenter; y: step.high - height - 2; text: step.modelData.text; font.pixelSize: 12 }
            Label { anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom } text: step.modelData.label; font.pixelSize: 12; color: plot.look.quiet }
        }
    }
}
