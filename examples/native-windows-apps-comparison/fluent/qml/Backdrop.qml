import QtQuick
import QtQuick.Shapes

// What is behind everything. Windows' Mica and Acrylic show what is behind the
// window; these are only painted, with the theme's accent.
Rectangle {
    id: backdrop

    property string kind

    color: palette.window

    Rectangle {
        anchors.fill: parent
        visible: backdrop.kind === "mica" || backdrop.kind === "mica-alt"
        opacity: backdrop.kind === "mica" ? 0.07 : 0.16
        gradient: Gradient {
            GradientStop { position: 0; color: palette.accent }
            GradientStop { position: 1; color: "transparent" }
        }
    }
    Rectangle {
        anchors.fill: parent
        visible: backdrop.kind === "acrylic"
        opacity: 0.22
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: palette.accent }
            GradientStop { position: 0.5; color: "transparent" }
            GradientStop { position: 1; color: palette.accent }
        }
    }
    Repeater {
        model: backdrop.kind === "glow" ? [Qt.point(0.1, 0.1), Qt.point(0.95, 0.75)] : []
        Shape {
            id: glow
            required property point modelData
            anchors.fill: parent
            ShapePath {
                strokeWidth: -1
                fillGradient: RadialGradient {
                    centerX: glow.width * glow.modelData.x
                    centerY: glow.height * glow.modelData.y
                    focalX: centerX
                    focalY: centerY
                    centerRadius: glow.width * 0.5
                    GradientStop { position: 0; color: Qt.alpha(palette.accent, 0.38) }
                    GradientStop { position: 1; color: Qt.alpha(palette.accent, 0) }
                }
                PathRectangle { width: glow.width; height: glow.height }
            }
        }
    }
}
