import QtQuick
import "tones.js" as Tones

// A short status in a pill. `tone`: "accent", "success", "warning", "critical",
// or "neutral" for one without a color.
Rectangle {
    id: badge

    property string text
    property string tone: "accent"
    readonly property bool dark: palette.windowText.hslLightness > 0.5
    readonly property color ink: tone === "neutral" ? palette.windowText : Tones.ink(tone, dark, palette.accent)

    implicitWidth: label.implicitWidth + 16
    implicitHeight: label.implicitHeight + 4
    radius: height / 2
    color: Qt.alpha(ink, dark ? 0.18 : 0.12)

    Text {
        id: label
        anchors.centerIn: parent
        text: badge.text
        color: badge.ink
        font { pixelSize: 12; weight: Font.DemiBold }
    }
}
