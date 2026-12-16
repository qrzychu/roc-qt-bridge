import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import QtQuick.Shapes

Panel {
    title: "Tone synth"

    ColumnLayout {
        anchors.fill: parent
        spacing: 12
        Label { text: "A quiet tone to check your speakers with."; opacity: 0.7; Layout.fillWidth: true; wrapMode: Text.Wrap }
        RowLayout {
            Label { text: Aurora.frequency + " Hz"; font { pixelSize: 28; weight: Font.DemiBold } }
            Item { Layout.fillWidth: true }
            Label { text: Aurora.tone_on ? "Playing" : "Silent"; color: Aurora.tone_on ? "#70e2f5" : palette.windowText }
        }

        // The first 5 ms of the wave.
        Item {
            id: graph
            readonly property var points: Aurora.tone_shape.values
            Layout.fillWidth: true
            implicitHeight: 100
            Accessible.role: Accessible.Graphic
            Accessible.name: "Shape of the tone"
            Shape {
                ShapePath {
                    strokeColor: "#70e2f5"
                    strokeWidth: 2
                    fillColor: "transparent"
                    PathPolyline {
                        path: graph.points.map((y, i) => Qt.point(i * graph.width / Math.max(1, graph.points.length - 1), (1 - y * 0.95) * graph.height / 2))
                    }
                }
            }
        }

        Label { text: "Frequency"; Layout.bottomMargin: -8 }
        Slider {
            Layout.fillWidth: true
            Accessible.name: "Frequency"
            from: 110
            to: 1760
            value: Aurora.frequency
            onMoved: Aurora.frequency = Math.round(value)
        }
        ComboBox {
            Accessible.name: "Waveform"
            Layout.fillWidth: true
            model: ["Sine", "Triangle", "Square"].map(name => ({ name: name }))
            textRole: "name"
            valueRole: "name"
            currentIndex: ["Sine", "Triangle", "Square"].indexOf(Aurora.wave)
            onActivated: Aurora.chooseWave(currentValue)
        }
        RowLayout {
            Button { text: "Start"; highlighted: true; enabled: !Aurora.tone_on; onClicked: Aurora.startTone() }
            Button { text: "Stop tone"; enabled: Aurora.tone_on; onClicked: Aurora.stopTone() }
            Button { text: "Reset to 440 Hz"; flat: true; onClicked: Aurora.resetTone() }
        }
    }
}
