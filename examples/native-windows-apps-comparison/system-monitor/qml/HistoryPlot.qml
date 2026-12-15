import QtQuick
import QtGraphs

// The last 60 samples of one or two measurements.
Plot {
    id: plot

    required property var values
    property var others: []
    required property real end
    property bool filled: !others.length
    property bool firstVisible: true
    property bool secondVisible: true

    function show(line, values) {
        line.clear()
        // The newest is always at the right.
        line.append(Array.from(values, (value, i) => Qt.point(60 - values.length + i, value)))
    }

    onValuesChanged: { show(first, values); show(top, filled ? values : []) }
    onOthersChanged: show(second, others)
    Component.onCompleted: { show(first, values); show(top, filled ? values : []); show(second, others) }

    marginBottom: -20 // no labels there
    axisX: ValueAxis { min: 0; max: 59; labelsVisible: false; gridVisible: false; subGridVisible: false; lineVisible: false }
    axisY: ValueAxis {
        max: plot.end
        tickInterval: plot.end / 4
        labelDecimals: plot.end < 8 ? 2 : plot.end < 40 ? 1 : 0
        subGridVisible: false
        lineVisible: false
    }

    AreaSeries {
        color: Qt.alpha(plot.look.first, 0.2)
        borderWidth: 0
        borderColor: "transparent"
        upperSeries: LineSeries { id: top }
    }
    LineSeries { id: first; color: plot.look.first; width: 2; visible: plot.firstVisible }
    LineSeries { id: second; color: plot.look.second; width: 2; visible: plot.secondVisible }
}
