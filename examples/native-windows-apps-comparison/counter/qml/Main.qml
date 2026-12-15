import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ApplicationWindow {
    width: 420
    height: 236
    visible: true
    title: "Counter"

    ColumnLayout {
        anchors.centerIn: parent
        spacing: 16

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 12
            Label { text: "Count: " + Counter.count; font.pixelSize: 28 }
            Label {
                text: Counter.badge
                color: ({ Negative: "firebrick", Positive: "seagreen", Zero: "gray" })[Counter.badge]
            }
        }
        RowLayout {
            Button { text: "Decrease"; onClicked: Counter.decrease() }
            Button { text: "Reset"; onClicked: Counter.reset() }
            Button { text: "Increase"; highlighted: true; onClicked: Counter.increase() }
        }
    }
}
