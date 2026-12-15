import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// A tree, given as the rows that are visible now (the app works them out): each
// has a key, label, icon, depth, branch and open. With `columns`, also kind,
// metric and tone.
ListView {
    id: tree

    property string key
    property bool columns: false
    property real rowHeight: 32

    signal chosen(string key)
    signal toggled(string key)

    implicitHeight: contentHeight
    interactive: false
    currentIndex: -1

    delegate: ItemDelegate {
        id: row
        required property var modelData
        readonly property string key: modelData.key
        width: tree.width
        height: tree.rowHeight
        highlighted: key === tree.key
        text: modelData.label
        onClicked: tree.chosen(key)
        contentItem: RowLayout {
            spacing: 6
            FontIcon { Layout.leftMargin: row.modelData.depth * 18 + 26; text: row.modelData.icon; font.pixelSize: 14; color: row.modelData.branch ? palette.accent : palette.windowText }
            Label { Layout.fillWidth: true; text: row.text; elide: Text.ElideRight }
            Caption { Layout.preferredWidth: 60; visible: tree.columns; text: row.modelData.kind }
            Item {
                Layout.preferredWidth: 84
                Layout.fillHeight: true
                visible: tree.columns
                Badge { anchors.verticalCenter: parent.verticalCenter; text: row.modelData.metric; tone: row.modelData.tone }
            }
        }
    }

    // Next to the rows and not in them, so that a click here doesn't choose.
    Repeater {
        parent: tree.contentItem
        model: tree.model
        IconButton {
            required property var modelData
            required property int index
            x: modelData.depth * 18 + 10
            y: index * tree.rowHeight + (tree.rowHeight - height) / 2
            z: 2 // the rows have 1
            implicitWidth: 22
            implicitHeight: 22
            visible: modelData.branch
            glyph: modelData.open ? "" : ""
            glyphSize: 9
            name: (modelData.open ? "Collapse " : "Expand ") + modelData.label
            onClicked: tree.toggled(modelData.key)
        }
    }
}
