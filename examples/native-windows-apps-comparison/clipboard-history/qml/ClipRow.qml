import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// One entry of the history: kind, first words, and the app it comes from.
ItemDelegate {
    id: row

    required property clipsRowsRow modelData

    objectName: modelData.key
    text: modelData.preview
    highlighted: Clips.selected === modelData.key
    onClicked: Clips.select(modelData.key)

    contentItem: RowLayout {
        spacing: 8
        Label {
            Layout.preferredWidth: 48
            text: row.modelData.format
            opacity: 0.7
        }
        Label {
            visible: row.modelData.pinned
            text: "★"
            Accessible.name: "Pinned"
        }
        Label {
            Layout.fillWidth: true
            text: row.modelData.preview
            elide: Text.ElideRight
            textFormat: Text.PlainText
        }
        Label {
            Layout.maximumWidth: 130
            text: row.modelData.source
            opacity: 0.7
            elide: Text.ElideRight
        }
    }
}
