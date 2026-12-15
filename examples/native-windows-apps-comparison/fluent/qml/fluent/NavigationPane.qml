import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// The pages of an app: icons with text, or with `narrow` only the icons. `model`
// has rows with a key, label and icon. What is inside goes below the list.
ColumnLayout {
    id: pane

    property alias model: list.model
    property alias listName: list.accessibleName
    property string key
    property string title
    property bool narrow: false
    readonly property real paneWidth: narrow ? 52 : 230 // the width it should have
    property real rowHeight: 36
    property alias query: search.text
    property alias searchName: search.accessibleName
    default property alias footer: below.data

    signal chosen(string key)
    signal searched(string text)

    spacing: 8

    Label {
        Layout.margins: 14
        Layout.bottomMargin: 0
        visible: !pane.narrow
        text: pane.title
        font { pixelSize: 14; weight: Font.DemiBold }
    }
    SearchBox {
        id: search
        property string accessibleName: "Search"
        Layout.fillWidth: true
        Layout.leftMargin: 12
        Layout.rightMargin: 12
        visible: !pane.narrow
        placeholderText: "Find controls..."
        Accessible.name: accessibleName
        onEdited: text => pane.searched(text)
    }
    ListView {
        id: list
        property string accessibleName: "Pages"
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.topMargin: pane.narrow ? 8 : 0
        clip: true
        currentIndex: -1
        Accessible.name: accessibleName
        delegate: ItemDelegate {
            id: entry
            required property var modelData
            readonly property string key: modelData.key
            width: list.width
            height: pane.rowHeight
            highlighted: key === pane.key
            text: modelData.label
            Accessible.name: text
            ToolTip.visible: pane.narrow && hovered
            ToolTip.text: text
            onClicked: pane.chosen(key)
            contentItem: RowLayout {
                spacing: 14
                FontIcon { Layout.leftMargin: pane.narrow ? 2 : 4; text: entry.modelData.icon }
                Label { Layout.fillWidth: true; visible: !pane.narrow; text: entry.text; elide: Text.ElideRight }
            }
        }
        Column {
            x: 16
            visible: list.count === 0
            spacing: 6
            Caption { text: "No matching controls." }
            Button { text: "Clear search"; onClicked: pane.searched("") }
        }
    }
    ColumnLayout {
        id: below
        Layout.fillHeight: false
        Layout.bottomMargin: 8
        spacing: 2
    }
}
