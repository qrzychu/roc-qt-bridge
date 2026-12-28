import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// People.rows is a view of a QtCache in Roc (main.roc): filtered and sorted
// there, all of its rows, which the ListView in DataGrid.qml scrolls through. DataGrid.qml shows it and sends back what
// the user asks for.
ApplicationWindow {
    width: 820
    height: 760
    visible: true
    title: "Data grid"

    // Live data: Roc changes ten people each time.
    Timer {
        interval: 100
        repeat: true
        running: People.live
        onTriggered: People.tick()
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            Button { text: "Add"; onClicked: People.add() }
            Button {
                text: "Remove selected"
                enabled: People.selected >= 0
                onClicked: People.remove(People.selected)
            }
            Button { text: "Load again"; onClicked: People.reload() }
            Button { text: "Tick"; onClicked: People.tick() }
            Button { text: "100,000 people"; onClicked: People.fill(100000) }
            Switch {
                text: "Live updates"
                checked: People.live
                onToggled: People.setLive(checked)
            }
            Item { Layout.fillWidth: true }
            Label { text: People.updates + " updates"; Accessible.name: text }
            Label { text: People.count + " people"; Accessible.name: text }
        }

        DataGrid {
            Layout.fillWidth: true
            Layout.fillHeight: true
            rows: People.rows
            columns: [
                { role: "name", title: "Name", width: 260, editable: true, sortBy: "Name" },
                { role: "city", title: "City", width: 180, editable: true, sortBy: "City" },
                { role: "age", title: "Age", width: 100, sortBy: "Age" },
                { role: "score", title: "Score", width: 120, sortBy: "Score" },
                { role: "id", title: "Id", width: 100, sortBy: "Id" }
            ]
            keyRole: "id"
            selectedKey: People.selected
            sortedBy: People.column
            descending: People.descending
            searchText: People.search
            total: People.total
            onSearchEdited: text => People.setSearch(text)
            onSortRequested: by => People.sortBy(by)
            onRowSelected: key => People.select(key)
            onCellEdited: (key, role, text) => role === "name" ? People.rename(key, text) : People.move(key, text)
        }
    }
}
