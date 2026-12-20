import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// Long.items is a QtList in Roc (main.roc) and a list model here, like any
// other list prop. Each row is a button that can be pressed in: that is kept
// by the delegate, not by Roc, so it shows which rows kept their delegate.
ApplicationWindow {
    width: 520
    height: 520
    visible: true
    title: "Long list"

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12

        Flow {
            Layout.fillWidth: true
            spacing: 6
            Button { text: "Bump first"; onClicked: Long.bump(0) }
            Button { text: "Add"; onClicked: Long.add() }
            Button { text: "Remove second"; onClicked: Long.remove(1) }
            Button { text: "Remove first"; onClicked: Long.remove(0) }
            Button { text: "Remove last"; onClicked: Long.remove(Long.count - 1) }
            Button { text: "First down"; onClicked: Long.down(0) }
            Button { text: "Shift 1"; onClicked: Long.shift(1) }
            Button { text: "Shift 9"; onClicked: Long.shift(9) }
            Button { text: "Fill"; onClicked: Long.fill(10000) }
            Button { text: "Bump and fail"; onClicked: Long.bumpAndFail(0) }
            Button { text: "Bump row 99"; onClicked: Long.bump(99) }
            Button { text: "Insert Row 25"; onClicked: Long.insert("Row 25") }
            Button { text: "Rename first to Row 35"; onClicked: Long.rename(0, "Row 35") }
        }

        Label { text: Long.count + " rows"; Accessible.name: text }

        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: Long.items
            Accessible.role: Accessible.List
            Accessible.name: "Rows"
            ScrollBar.vertical: ScrollBar { }
            delegate: Button {
                required property string title
                required property int score
                objectName: title
                width: list.width - 12
                checkable: true
                flat: true
                text: title + ": " + score
            }
        }
    }
}
