import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// A file, or a group of files.
ItemDelegate {
    id: row

    required property inspectorRowsRow modelData
    readonly property bool expanded: modelData.expanded

    objectName: modelData.key
    text: modelData.title
    highlighted: Inspector.selected === modelData.key
    onClicked: Inspector.select(modelData.key)

    contentItem: RowLayout {
        spacing: 6
        ToolButton {
            objectName: "expander"
            visible: row.modelData.group
            implicitWidth: 24
            implicitHeight: 24
            padding: 0
            text: row.expanded ? "▾" : "▸"
            Accessible.name: "files of " + row.modelData.title
            onClicked: Inspector.toggleGroup(row.modelData.key)
        }
        Label {
            Layout.leftMargin: row.modelData.depth * 30
            Layout.fillWidth: true
            text: row.modelData.title
            elide: Text.ElideMiddle
            textFormat: Text.PlainText
        }
        Label { text: row.modelData.size; opacity: 0.7 }
    }
}
