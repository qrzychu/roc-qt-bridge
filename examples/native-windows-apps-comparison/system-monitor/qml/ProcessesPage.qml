import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

ColumnLayout {
    id: page

    required property Look look

    // Name, the slot's column (or none), width.
    readonly property var columns: [
        { title: "PID", column: "Pid", width: 90 },
        { title: "CPU", column: "Cpu", width: 90 },
        { title: "Working set", column: "Working", width: 130 },
        { title: "Private bytes", column: "Private", width: 140 },
        { title: "Threads", column: "Threads", width: 100 },
        { title: "Handles", column: "Handles", width: 100 }
    ]

    spacing: 10

    RowLayout {
        spacing: 12
        TextField {
            Layout.fillWidth: true
            Accessible.name: "Filter processes"
            placeholderText: "Executable name or process ID"
            text: Computer.query
            onTextEdited: Computer.query = text
        }
        Label { text: Computer.process_count }
    }

    Panel {
        look: page.look
        Layout.fillHeight: true
        heading: "Running processes"

        Row {
            id: header
            Layout.fillWidth: true
            Label {
                width: header.width - page.columns.reduce((sum, c) => sum + c.width, 0)
                padding: 8
                text: "Process"
                font.weight: Font.DemiBold
            }
            Repeater {
                model: page.columns
                ToolButton {
                    id: title
                    required property var modelData
                    readonly property bool sorted: Computer.column === modelData.column
                    width: modelData.width
                    Accessible.name: modelData.title
                    onClicked: Computer.sortBy(modelData.column)
                    contentItem: Label {
                        text: (title.sorted ? (Computer.descending ? "↓ " : "↑ ") : "") + title.modelData.title
                        font.weight: Font.DemiBold
                        horizontalAlignment: Text.AlignRight
                    }
                }
            }
        }
        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            implicitHeight: 100
            clip: true
            model: Computer.processes
            ScrollBar.vertical: ScrollBar { }
            delegate: Rectangle {
                id: row
                required property int index
                required property computerProcessesRow modelData
                readonly property var cells: [modelData.pid, modelData.cpu, modelData.working_set, modelData.private_bytes, modelData.threads, modelData.handles]
                width: ListView.view.width
                height: 30
                radius: 4
                color: index % 2 ? "transparent" : Qt.alpha(page.look.text, 0.04)
                Accessible.name: (index + 1) + ": " + modelData.name + " " + cells.join(" ")
                Row {
                    anchors.fill: parent
                    Label {
                        width: header.width - page.columns.reduce((sum, c) => sum + c.width, 0)
                        height: parent.height
                        leftPadding: 8
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                        text: row.modelData.name
                        textFormat: Text.PlainText
                    }
                    Repeater {
                        model: page.columns
                        Label {
                            required property int index
                            required property var modelData
                            width: modelData.width
                            height: parent.height
                            rightPadding: 8
                            horizontalAlignment: Text.AlignRight
                            verticalAlignment: Text.AlignVCenter
                            font.features: { "tnum": 1 }
                            text: row.cells[index]
                        }
                    }
                }
            }
        }
    }
}
