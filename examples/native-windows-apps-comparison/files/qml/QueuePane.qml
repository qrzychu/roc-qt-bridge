import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// The files that were picked, as a list or in groups.
ColumnLayout {
    spacing: 8

    RowLayout {
        Label { text: "Queue"; font { pixelSize: 16; weight: Font.DemiBold } }
        Item { Layout.fillWidth: true }
        BusyIndicator { implicitWidth: 20; implicitHeight: 20; visible: Inspector.reading_folder }
        Label { text: Inspector.count; opacity: 0.7 }
    }
    Label { text: Inspector.queue_size; opacity: 0.7; visible: text !== "" }
    CheckBox {
        text: "Group by file type"
        checked: Inspector.grouped
        onToggled: Inspector.toggleGrouped()
    }
    ListView {
        id: list
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        model: Inspector.rows
        Accessible.role: Inspector.grouped ? Accessible.Tree : Accessible.List
        Accessible.name: "Picked files"
        ScrollBar.vertical: ScrollBar { }
        delegate: QueueRow { width: list.width }

        Label {
            anchors.centerIn: parent
            visible: list.count === 0
            text: "Drop files here"
            opacity: 0.5
        }
    }
    Label { text: Inspector.group_title; visible: text !== "" }
}
