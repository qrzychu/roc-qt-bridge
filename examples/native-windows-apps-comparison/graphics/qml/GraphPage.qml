import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

Card {
    id: page

    Drawing {
        objectName: "graph"
        Layout.preferredWidth: 720
        Layout.preferredHeight: 300
        Layout.alignment: Qt.AlignHCenter
        Accessible.name: "Compiler stages"
        clip: true
        shapes: Stages.shapes
        view: Stages.view
        colors: page.colors
        onInput: event => Stages.canvas(event)
    }
    RowLayout {
        Layout.topMargin: 8
        ColumnLayout {
            Label { text: Stages.selected }
            Label { text: Stages.hovered; opacity: 0.7 }
            Label { text: Stages.readout; opacity: 0.7 }
        }
        Item { Layout.fillWidth: true }
        Button { text: "Reset view"; enabled: Stages.moved; onClicked: Stages.reset() }
    }
}
