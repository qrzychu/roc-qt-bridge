import QtQuick

// The visualisation. The properties are the uniforms of shaders/aurora.frag.
ShaderEffect {
    readonly property real aspect: width / Math.max(1, height)
    property real time: 0
    property real bass: 0
    property real middle: 0
    property real treble: 0

    fragmentShader: Qt.resolvedUrl("../assets/shaders/aurora.frag.qsb")
}
