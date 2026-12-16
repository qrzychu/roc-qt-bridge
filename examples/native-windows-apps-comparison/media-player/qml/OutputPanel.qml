import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

Panel {
    title: "Audio output"

    ColumnLayout {
        anchors.fill: parent
        Label { text: "Music, films and the tone use this output."; opacity: 0.7; wrapMode: Text.Wrap; Layout.fillWidth: true }
        ComboBox {
            id: outputs
            Accessible.name: "Output device"
            Layout.fillWidth: true
            model: Aurora.outputs.values
            textRole: "name"
            valueRole: "id"
            currentIndex: Math.max(0, Aurora.outputs.values.findIndex(output => output.id === Aurora.output))
            onActivated: Aurora.output = currentValue
        }
    }
}
