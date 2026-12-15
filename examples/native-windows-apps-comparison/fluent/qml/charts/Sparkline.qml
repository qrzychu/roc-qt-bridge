import QtQuick
import QtQuick.Shapes

// A line without axes: only how the values went.
Item {
    id: spark

    property var values: []
    readonly property real low: Math.min(...values)
    readonly property real high: Math.max(...values)

    function pointOf(value, step) {
        return Qt.point(3 + step / (values.length - 1) * (width - 8), height - 4 - (value - low) / Math.max(0.001, high - low) * (height - 8))
    }

    implicitHeight: 36

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        layer.enabled: true // without it, Qt 6.8 draws it outside the page too
        ShapePath {
            strokeColor: palette.accent
            strokeWidth: 2
            fillColor: "transparent"
            joinStyle: ShapePath.RoundJoin
            capStyle: ShapePath.RoundCap
            PathPolyline { path: spark.values.map((value, step) => spark.pointOf(value, step)) }
        }
    }
    Rectangle {
        readonly property point end: spark.pointOf(spark.values[spark.values.length - 1], spark.values.length - 1)
        x: end.x - 4
        y: end.y - 4
        width: 8; height: 8; radius: 4
        color: palette.accent
    }
}
