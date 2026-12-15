import QtQuick
import QtQuick.Shapes
import QtQuick.Templates as T

// A ProgressBar that is round, or a part of a circle. Qt's BusyIndicator only
// has the kind without an end.
T.ProgressBar {
    id: ring

    property real thickness: width >= 64 ? 7 : 3
    property real sweep: 360 // 180 for a half circle, open at the bottom
    property color color: palette.accent
    readonly property real start: sweep < 360 ? -90 - sweep / 2 : -90

    implicitWidth: 32
    implicitHeight: 32

    component Arc: ShapePath {
        id: arc
        property real from
        property real length
        strokeWidth: ring.thickness
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        PathAngleArc {
            centerX: ring.width / 2
            centerY: ring.height / 2
            radiusX: (ring.width - ring.thickness) / 2
            radiusY: radiusX
            startAngle: arc.from
            sweepAngle: arc.length
        }
    }

    contentItem: Shape {
        id: shape
        property real turn
        preferredRendererType: Shape.CurveRenderer
        layer.enabled: true // without it, Qt 6.8 draws it outside the page too
        NumberAnimation on turn {
            running: ring.indeterminate && ring.visible
            loops: Animation.Infinite
            from: 0; to: 360; duration: 1100
        }
        Arc {
            from: ring.start
            length: ring.sweep
            strokeColor: Qt.alpha(ring.palette.windowText, 0.1)
        }
        Arc {
            from: ring.start + (ring.indeterminate ? shape.turn : 0)
            length: ring.indeterminate ? 100 : ring.sweep * ring.position
            strokeColor: ring.color
        }
    }
}
