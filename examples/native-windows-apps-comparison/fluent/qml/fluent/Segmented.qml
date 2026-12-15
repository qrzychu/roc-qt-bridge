import QtQuick
import QtQuick.Controls.FluentWinUI3

// A few choices next to each other, one of them chosen. `options`: { key, label }.
Rectangle {
    id: bar

    property var options: []
    property string key

    signal chosen(string key)

    implicitWidth: row.implicitWidth + 4
    implicitHeight: 34
    radius: 6
    color: Qt.alpha(palette.windowText, 0.05)
    border.color: Qt.alpha(palette.windowText, 0.09)
    Accessible.role: Accessible.PageTabList

    Row {
        id: row
        x: 2
        y: 2
        Repeater {
            model: bar.options
            AbstractButton {
                id: segment
                required property var modelData
                readonly property string key: modelData.key
                width: Math.max(56, label.implicitWidth + 28)
                height: 30
                checked: key === bar.key
                text: modelData.label
                onClicked: bar.chosen(key)
                background: Rectangle {
                    radius: 5
                    color: segment.checked ? palette.alternateBase : Qt.alpha(palette.windowText, segment.hovered ? 0.05 : 0)
                    border.color: Qt.alpha(palette.windowText, segment.checked ? 0.12 : 0)
                    Rectangle {
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                        width: 16
                        height: 3
                        radius: 1.5
                        visible: segment.checked
                        color: palette.accent
                    }
                }
                contentItem: Label {
                    id: label
                    text: segment.text
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }
    }
}
