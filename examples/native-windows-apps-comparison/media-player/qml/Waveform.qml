import QtQuick

// The peaks of a whole recording, with the part that was played in colour.
Row {
    id: waveform

    property var peaks: []
    property real played: 0

    spacing: 2
    Repeater {
        model: waveform.peaks
        Rectangle {
            required property real modelData
            required property int index
            anchors.verticalCenter: parent.verticalCenter
            width: waveform.width / waveform.peaks.length - waveform.spacing
            height: Math.max(2, modelData * waveform.height)
            radius: width / 2
            color: index < waveform.played * waveform.peaks.length ? "#70e2f5" : "#3e5c7a"
        }
    }
}
