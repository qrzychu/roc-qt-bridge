import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// People.rows is one page of a view of a QtCache in Roc (main.roc): filtered,
// sorted and cut into pages there. DataGrid.qml shows it and sends back what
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
                { role: "name", title: "Name", width: 260, editable: true },
                { role: "city", title: "City", width: 180, editable: true },
                { role: "age", title: "Age", width: 100 },
                { role: "score", title: "Score", width: 120 },
                { role: "id", title: "Id", width: 100 }
            ]
            keyRole: "id"
            selectedKey: People.selected
            sortRole: People.column
            descending: People.descending
            searchText: People.search
            page: People.page
            pages: People.pages
            total: People.total
            pageSize: People.pageSize
            onSearchEdited: text => People.setSearch(text)
            onSortRequested: role => People.sortBy(role)
            onRowSelected: key => People.select(key)
            onCellEdited: (key, role, text) => role === "name" ? People.rename(key, text) : People.move(key, text)
            onPageRequested: page => People.setPage(page)
            onPageSizeRequested: size => People.setPageSize(size)
        }
    }
}
