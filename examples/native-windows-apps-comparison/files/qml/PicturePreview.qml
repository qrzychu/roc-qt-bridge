pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Effects
import QtQuick.Layouts

// A picture as it is, with other contrast, or next to a calibration picture.
ColumnLayout {
    id: preview

    required property url source

    spacing: 8

    component Calibration: Row {
        Repeater {
            model: ["#102038", "#22566f", "#287e8c", "#de8152", "#f6deaa"]
            Rectangle {
                required property color modelData
                width: parent.width / 5
                height: parent.height
                color: modelData
            }
        }
    }
    // Only read when it is shown.
    component Source: Image {
        required property bool shown
        source: shown ? preview.source : ""
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        cache: false
    }

    ComboBox {
        id: view
        Layout.preferredWidth: 220
        Accessible.name: "Image view"
        textRole: "label"
        valueRole: "key"
        model: [
            { key: "original", label: "Original" },
            { key: "contrast", label: "Adjust contrast" },
            { key: "compare", label: "Compare to calibration" },
            { key: "calibration", label: "Calibration reference" }
        ]
    }
    StackLayout {
        currentIndex: view.currentIndex

        Picture { source: preview.source }

        ColumnLayout {
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Accessible.role: Accessible.Graphic
                Accessible.name: "Contrast-adjusted image"
                Source { id: plain; shown: view.currentIndex === 1; anchors.fill: parent; visible: false; layer.enabled: true }
                MultiEffect { anchors.fill: parent; source: plain; contrast: (contrast.value - 50) / 50 }
            }
            Slider { id: contrast; Layout.fillWidth: true; from: 0; to: 100; stepSize: 1; value: 50; Accessible.name: "Contrast" }
        }

        ColumnLayout {
            Item {
                id: compare
                // The picture's own shape, as large as fits.
                readonly property real shape: photo.implicitHeight > 0 ? photo.implicitWidth / photo.implicitHeight : 2
                Layout.fillWidth: true
                Layout.fillHeight: true
                Item {
                    id: surface
                    anchors.centerIn: parent
                    width: Math.min(compare.width, compare.height * compare.shape)
                    height: width / compare.shape
                    Accessible.role: Accessible.Graphic
                    Accessible.name: "Image comparison"
                    Calibration { anchors.fill: parent }
                    Item {
                        width: parent.width * divider.value / 100
                        height: parent.height
                        clip: true
                        Source { id: photo; shown: view.currentIndex === 2; width: surface.width; height: surface.height }
                    }
                    Rectangle { x: parent.width * divider.value / 100 - 1; width: 2; height: parent.height; color: "white" }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.SplitHCursor
                        function follow() { divider.value = Math.max(0, Math.min(100, mouseX / width * 100)) }
                        onPressed: follow()
                        onPositionChanged: follow()
                    }
                }
            }
            Slider { id: divider; Layout.fillWidth: true; from: 0; to: 100; stepSize: 1; value: 50; Accessible.name: "Comparison divider" }
            Label { text: "Comparison divider: " + Math.round(divider.value) + "%"; opacity: 0.7 }
        }

        Item {
            Calibration {
                anchors.centerIn: parent
                width: Math.min(parent.width, 480)
                height: width / 2
                Accessible.role: Accessible.Graphic
                Accessible.name: "Calibration reference"
            }
        }
    }
}
