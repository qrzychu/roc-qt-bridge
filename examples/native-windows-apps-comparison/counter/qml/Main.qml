import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// Fluent 2, with the style that comes with Qt 6.8.
ApplicationWindow {
    id: window

    // Windows' setting, as the style sees it.
    readonly property bool dark: palette.windowText.hslLightness > 0.5
    readonly property var tones: dark ? ({ Negative: "#ff99a4", Positive: "#6ccb5f", Zero: "#c5c5c5" })
                                      : ({ Negative: "#c42b1c", Positive: "#0f7b0f", Zero: "#5d5d5d" })

    width: 420
    height: 236
    minimumWidth: 320
    minimumHeight: 220
    visible: true
    title: "Counter"
    color: dark ? "#202020" : "#f3f3f3"

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 24
        spacing: 16

        Label {
            text: "Counter"
            font { family: "Segoe UI"; pixelSize: 28; weight: Font.DemiBold }
        }

        // A card: raised surface, thin border, 8 px corners.
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 8
            color: window.dark ? "#2b2b2b" : "#fbfbfb"
            border.color: window.dark ? "#1d1d1d" : "#e5e5e5"

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                RowLayout {
                    spacing: 12
                    Label {
                        text: "Count: " + Counter.count
                        font { family: "Segoe UI"; pixelSize: 32; weight: Font.DemiBold }
                    }
                    Rectangle {
                        implicitWidth: badge.implicitWidth + 16
                        implicitHeight: 22
                        radius: 11
                        color: "transparent"
                        border.color: window.tones[Counter.badge]
                        Label {
                            id: badge
                            anchors.centerIn: parent
                            text: Counter.badge
                            color: window.tones[Counter.badge]
                            font.pixelSize: 12
                        }
                    }
                }
                RowLayout {
                    spacing: 8
                    Button { text: "Decrease"; onClicked: Counter.decrease() }
                    Button { text: "Reset"; flat: true; onClicked: Counter.reset() }
                    Button { text: "Increase"; highlighted: true; onClicked: Counter.increase() }
                }
            }
        }
    }
}
