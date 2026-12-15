import QtQuick
import QtQuick.Controls.FluentWinUI3

// Lines of text as they came, the newest in view.
Rectangle {
    id: lines

    property alias model: view.model
    property bool dark

    implicitHeight: 150
    radius: 4
    color: dark ? "#202020" : "#f3f3f3"

    ListView {
        id: view
        anchors.fill: parent
        anchors.margins: 8
        clip: true
        onCountChanged: Qt.callLater(positionViewAtEnd)
        ScrollBar.vertical: ScrollBar { }
        delegate: Label {
            required property string modelData
            width: ListView.view.width
            elide: Text.ElideRight
            textFormat: Text.PlainText
            font { family: "Consolas"; pixelSize: 12 }
            text: modelData
        }
    }
}
