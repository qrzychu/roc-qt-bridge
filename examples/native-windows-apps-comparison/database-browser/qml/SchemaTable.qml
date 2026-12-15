import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// A table or view: click the name for its rows, the arrow for its columns.
ColumnLayout {
    id: table

    required property databaseTablesRow modelData
    property bool expanded: false

    spacing: 0

    RowLayout {
        spacing: 0
        ToolButton {
            text: table.expanded ? "▾" : "▸"
            Accessible.name: "columns of " + table.modelData.name
            onClicked: table.expanded = !table.expanded
        }
        ItemDelegate {
            Layout.fillWidth: true
            text: table.modelData.name + "  ·  " + table.modelData.kind
            Accessible.name: table.modelData.name
            onClicked: Database.selectTable(table.modelData.name)
        }
    }
    Repeater {
        model: table.expanded ? table.modelData.details : []
        Label {
            required property string modelData
            Layout.leftMargin: 44
            Layout.bottomMargin: 4
            text: modelData
            opacity: 0.8
        }
    }
}
