import QtQuick
import QtQuick.Layouts

// Rows from Roc in columns: { title, field, width }. A column without a width
// takes what is left; the others and all but the first `textColumns` are numbers.
ColumnLayout {
    id: theTable

    required property Look look
    required property var columns
    required property var rows
    property int textColumns: 1
    property string keyField: "key"
    property var picked // the key of the marked row
    property string kind // before the first cell, in the row's name
    signal rowClicked(var key)

    readonly property real rest: columns.reduce((rest, column) => rest - column.width, width) / columns.filter(column => !column.width).length

    Layout.fillWidth: true
    spacing: 0

    Row {
        Repeater {
            model: theTable.columns
            Cell {
                required property var modelData
                required property int index
                width: modelData.width || theTable.rest
                number: index >= theTable.textColumns
                text: modelData.title
                font.weight: Font.DemiBold
            }
        }
    }
    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: theTable.look.line }
    Repeater {
        model: theTable.rows
        Rectangle {
            id: row
            required property var modelData
            readonly property var key: modelData[theTable.keyField]
            Layout.fillWidth: true
            implicitHeight: 34
            radius: 4
            color: Qt.alpha(theTable.look.text, key === theTable.picked ? 0.1 : 0)
            Accessible.name: [theTable.kind].concat(theTable.columns.map(column => modelData[column.field])).join(" | ")
            Rectangle { visible: row.key === theTable.picked; width: 3; height: 16; radius: 2; anchors.verticalCenter: parent.verticalCenter; color: theTable.look.brand }
            Row {
                Repeater {
                    model: theTable.columns
                    Cell {
                        required property var modelData
                        required property int index
                        width: modelData.width || theTable.rest
                        number: index >= theTable.textColumns
                        text: row.modelData[modelData.field]
                    }
                }
            }
            TapHandler { onTapped: theTable.rowClicked(row.key) }
        }
    }
}
