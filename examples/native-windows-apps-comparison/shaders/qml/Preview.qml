import QtQuick

// One study. Its properties are the uniforms of the shader, by name.
ShaderEffect {
    id: preview

    required property string shader
    property bool follow: true

    readonly property real aspect: width / Math.max(1, height)
    property real dark: 0
    property real time: 0
    property real speed: 1
    property real gloss: 0
    property real hue: 0
    readonly property point mouse: follow && pointer.active ? Qt.point(pointer.point.x / width, pointer.point.y / height)
                                                            : Qt.point(0.5, 0.5)
    readonly property real pressed: follow && press.active ? 1 : 0

    fragmentShader: Qt.resolvedUrl("../assets/shaders/" + shader)

    // Where the pointer was last, also when it has left.
    QtObject {
        id: pointer
        property bool active: false
        property point point
    }
    HoverHandler {
        onPointChanged: if (hovered) {
            pointer.point = point.position
            pointer.active = true
        }
    }
    // As the pointer goes down, without waiting for a drag.
    PointHandler { id: press }
}
