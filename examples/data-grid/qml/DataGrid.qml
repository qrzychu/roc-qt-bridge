pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// A table for one page of a view of a QtCache (QtObject.with_view in Roc):
// a search field, headers that sort, the rows, and the paging. It shows what
// it is given and says what the user asked for; the model decides.
//
//     DataGrid {
//         rows: People.rows                       // the view's list prop
//         columns: [{ role: "name", title: "Name", width: 220, editable: true }, ...]
//         keyRole: "id"; selectedKey: People.selected
//         sortRole: People.column; descending: People.descending
//         page: People.page; pages: People.pages; total: People.total; pageSize: People.pageSize
//         onSortRequested: role => People.sortBy(role)
//         ...
//     }
//
// The rows are a ListView, not a TableView: the platform's list model has one
// column and a role for each field, which is what a ListView's delegate reads.
// A row is one delegate with a cell for each column, so a row that moves keeps
// its delegate, and a changed field updates the one cell bound to it.
Item {
    id: grid

    // The list model: a row has a role for each field.
    required property var rows
    // { role, title, width, editable }: the role is the field's name.
    required property list<var> columns
    // The role that tells rows apart, and its value in the selected row. The
    // selection is a key, not a row number, so it stays with its row when the
    // rows are sorted or filtered, and comes back when the row is on the page again.
    property string keyRole: "id"
    property var selectedKey: -1
    property string sortRole: ""
    property bool descending: false
    property string searchText: ""
    property int page: 0
    property int pages: 1
    property int total: 0
    property int pageSize: 20
    property list<int> pageSizes: [10, 20, 50, 100]

    signal searchEdited(text: string)
    signal sortRequested(role: string)
    signal rowSelected(key: var)
    signal cellEdited(key: var, role: string, text: string)
    signal pageRequested(page: int)
    signal pageSizeRequested(size: int)

    readonly property int rowHeight: 30

    ColumnLayout {
        anchors.fill: parent
        spacing: 6

        TextField {
            Layout.fillWidth: true
            placeholderText: "Search"
            Accessible.name: "Search"
            text: grid.searchText
            onTextEdited: grid.searchEdited(text)
        }

        // The headers. A click sorts by the column, and again turns it around.
        Row {
            Layout.fillWidth: true
            Repeater {
                model: grid.columns
                delegate: Button {
                    id: header
                    required property var modelData
                    readonly property bool sorting: grid.sortRole === modelData.role
                    width: modelData.width
                    height: grid.rowHeight
                    flat: true
                    font.bold: true
                    text: modelData.title + (sorting ? (grid.descending ? " ▼" : " ▲") : "")
                    Accessible.name: modelData.title + (sorting ? (grid.descending ? ", last to first" : ", first to last") : "")
                    onClicked: grid.sortRequested(modelData.role)
                }
            }
        }

        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: grid.rows
            Accessible.role: Accessible.List
            Accessible.name: "Rows"
            ScrollBar.vertical: ScrollBar { }

            delegate: Rectangle {
                id: row
                required property var model
                required property int index
                // For tests: the row by the value of its first column.
                objectName: String(model[grid.columns[0].role])
                readonly property var rowKey: model[grid.keyRole]
                readonly property bool highlighted: rowKey === grid.selectedKey
                width: list.width
                height: grid.rowHeight
                color: highlighted ? palette.highlight : index % 2 ? palette.alternateBase : palette.base

                MouseArea {
                    anchors.fill: parent
                    onClicked: grid.rowSelected(row.rowKey)
                }

                Row {
                    Repeater {
                        model: grid.columns
                        delegate: Item {
                            id: cell
                            required property var modelData
                            readonly property string value: String(row.model[modelData.role])
                            width: modelData.width
                            height: grid.rowHeight

                            Label {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                visible: !editor.visible
                                verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideRight
                                text: cell.value
                                color: row.highlighted ? palette.highlightedText : palette.text
                            }
                            // The selected row is edited where it is.
                            TextField {
                                id: editor
                                anchors.fill: parent
                                visible: row.highlighted && cell.modelData.editable === true
                                text: cell.value
                                Accessible.name: "Edit " + cell.modelData.title
                                onEditingFinished: if (text !== cell.value) grid.cellEdited(row.rowKey, cell.modelData.role, text)
                            }
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Button {
                text: "Previous"
                enabled: grid.page > 0
                onClicked: grid.pageRequested(grid.page - 1)
            }
            Label {
                text: "Page " + (grid.page + 1) + " of " + grid.pages
                Accessible.name: text
            }
            Button {
                text: "Next"
                enabled: grid.page + 1 < grid.pages
                onClicked: grid.pageRequested(grid.page + 1)
            }
            Item { Layout.fillWidth: true }
            Label {
                text: grid.total + " found"
                Accessible.name: text
            }
            ComboBox {
                Accessible.name: "Rows on a page"
                model: grid.pageSizes
                currentIndex: grid.pageSizes.indexOf(grid.pageSize)
                onActivated: grid.pageSizeRequested(grid.pageSizes[currentIndex])
            }
        }
    }
}
