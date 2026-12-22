import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// EXPERIMENT (tokens-research): buttons for the slots of main.roc, and what
// the state holds, as texts the UI tests read.
ApplicationWindow {
    width: 900
    height: 700
    visible: true
    title: "Tokens"

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12

        Flow {
            Layout.fillWidth: true
            spacing: 6
            Button { text: "Add 3"; onClicked: Lab.add(3) }
            Button { text: "Add 1"; onClicked: Lab.add(1) }
            Button { text: "Add 1000"; onClicked: Lab.add(1000) }
            Button { text: "Drop first"; onClicked: Lab.dropFirst() }
            Button { text: "Slice first"; onClicked: Lab.sliceFirst() }
            Button { text: "Slice last"; onClicked: Lab.sliceLast() }
            Button { text: "Drop all"; onClicked: Lab.dropAll() }
            Button { text: "Select first"; onClicked: Lab.selectFirst() }
            Button { text: "Unselect"; onClicked: Lab.unselect() }
            Button { text: "Give"; onClicked: Lab.give() }
            Button { text: "Show"; onClicked: Lab.show() }
            Button { text: "Hold"; onClicked: Lab.hold() }
            Button { text: "Release"; onClicked: Lab.release() }
            Button { text: "Drop all and fail"; onClicked: Lab.dropAllAndFail() }
            Button { text: "Add 2 and fail"; onClicked: Lab.addAndFail(2) }
            Button { text: "Backup"; onClicked: Lab.backup() }
            Button { text: "Drop backup"; onClicked: Lab.dropBackup() }
            Button { text: "Rename first"; onClicked: Lab.renameFirst() }
            Button { text: "Rows add 3"; onClicked: Lab.rowsAdd(3) }
            Button { text: "Rows add 1000"; onClicked: Lab.rowsAdd(1000) }
            Button { text: "Rows remove first"; onClicked: Lab.rowsRemoveFirst() }
            Button { text: "Rows rename first"; onClicked: Lab.rowsRenameFirst() }
            Button { text: "Rows clear"; onClicked: Lab.rowsClear() }
            Button { text: "Cache add 3"; onClicked: Lab.cacheAdd(3) }
            Button { text: "Cache add 1000"; onClicked: Lab.cacheAdd(1000) }
            Button { text: "Cache remove 2"; onClicked: Lab.cacheRemove(2) }
            Button { text: "Cache rename 1"; onClicked: Lab.cacheRename(1) }
            Button { text: "Cache rename 1 x200"; onClicked: Lab.cacheRenameTimes(1, 200) }
            Button { text: "Cache reset"; onClicked: Lab.cacheReset() }
            Button { text: "Cache clear"; onClicked: Lab.cacheClear() }
            Button { text: "Churn 1000"; onClicked: Lab.churn(1000) }
            Button { text: "Measure"; onClicked: Lab.measure() }
            Button { text: "Forget"; onClicked: Shelf.forget() }
        }

        Label { text: "items: " + Lab.items; Accessible.name: text; Layout.fillWidth: true; elide: Text.ElideRight }
        Label { text: "saved: " + Lab.saved; Accessible.name: text; Layout.fillWidth: true; elide: Text.ElideRight }
        Label { text: "selected: " + Lab.selected; Accessible.name: text }
        Label { text: "rows: " + Lab.rows; Accessible.name: text; Layout.fillWidth: true; elide: Text.ElideRight }
        Label { text: "cached: " + Lab.cached; Accessible.name: text }
        Label { text: "next: " + Lab.next; Accessible.name: text }
        Label { text: "holding: " + Lab.holding; Accessible.name: text }
        Label { text: "version: " + Lab.version; Accessible.name: text }
        Label { text: "handles: " + Lab.handles.count; Accessible.name: text }
        Label { text: "measured: " + Lab.measured; Accessible.name: text }
        Label { text: "checked: " + Lab.checked; Accessible.name: text }
        Label { text: "kept: " + Shelf.kept; Accessible.name: text }
        Label { text: "looks: " + Shelf.looks; Accessible.name: text }
        Item { Layout.fillHeight: true }
    }
}
