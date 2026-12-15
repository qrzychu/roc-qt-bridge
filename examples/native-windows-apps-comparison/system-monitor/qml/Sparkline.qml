import QtQuick
import QtQuick.Shapes

// A line without axes, from its lowest to its highest value. The shape is in an
// item with a size of its own: a shape that is laid out by its size, and drawn
// to fit it, never gets done.
Item {
    id: spark

    required property var values
    property color color

    implicitWidth: 125
    implicitHeight: 28

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: spark.color
            strokeWidth: 2
            fillColor: "transparent"
            PathPolyline {
                path: {
                    const low = Math.min(...spark.values), range = Math.max(...spark.values) - low
                    const step = spark.width / Math.max(1, spark.values.length - 1)
                    return spark.values.map((value, i) =>
                        Qt.point(i * step, range > 0 ? 2 + (spark.height - 4) * (1 - (value - low) / range) : spark.height / 2))
                }
            }
        }
    }
}
