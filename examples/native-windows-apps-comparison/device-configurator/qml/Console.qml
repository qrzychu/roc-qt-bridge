import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

ColumnLayout {
    id: page

    spacing: 10

    RowLayout {
        spacing: 8
        Label { text: "Console"; font { pixelSize: 18; weight: Font.DemiBold } }
        Pill { text: Configurator.frames + " frames" }
        Item { Layout.fillWidth: true }
        Switch {
            text: "Listen"
            enabled: Configurator.can_listen
            checked: Configurator.listening
            onToggled: {
                Configurator.listen(checked)
                // A simulated device can end it at once.
                checked = Qt.binding(() => Configurator.listening)
            }
        }
        Button { text: "Read"; enabled: Configurator.online && Configurator.can_listen; onClicked: Configurator.receive() }
        Button { text: "Clear"; onClicked: Configurator.clear() }
    }

    RowLayout {
        spacing: 10
        Choice {
            Layout.fillWidth: false
            Layout.preferredWidth: 110
            label: "Format"
            options: ["ASCII", "Hex"]
            tags: ["Ascii", "Hex"]
            value: Configurator.format
            onPicked: v => Configurator.format = v
        }
        ColumnLayout {
            spacing: 4
            Label { text: "Command"; font.pixelSize: 12 }
            TextField {
                Layout.fillWidth: true
                Accessible.name: "Command"
                placeholderText: "PING or 50 49 4E 47"
                font.family: "Consolas"
                text: Configurator.payload
                onTextEdited: Configurator.payload = text
                onAccepted: if (Configurator.online) Configurator.sendCommand()
            }
        }
        Button {
            Layout.alignment: Qt.AlignBottom
            text: "Send"
            highlighted: true
            enabled: Configurator.online
            onClicked: Configurator.sendCommand()
        }
    }

    Label {
        Layout.fillWidth: true
        elide: Text.ElideRight
        font.family: "Consolas"
        text: Configurator.detail
    }

    component Cells: RowLayout {
        id: cells
        required property list<string> texts
        spacing: 8
        Label { Layout.preferredWidth: 40; opacity: 0.7; text: cells.texts[0] }
        Label { Layout.preferredWidth: 36; text: cells.texts[1]; color: text === "TX" ? "#4ea3dc" : text === "RX" ? "#4caf63" : palette.windowText }
        Label { Layout.preferredWidth: 50; text: cells.texts[2] }
        Label { Layout.fillWidth: true; Layout.preferredWidth: 300; elide: Text.ElideRight; font.family: "Consolas"; text: cells.texts[3] }
        Label { Layout.fillWidth: true; Layout.preferredWidth: 140; elide: Text.ElideRight; font.family: "Consolas"; textFormat: Text.PlainText; text: cells.texts[4] }
    }

    Cells {
        Layout.fillWidth: true
        Layout.leftMargin: 12
        Layout.rightMargin: 12
        opacity: 0.7
        texts: ["#", "I/O", "Bytes", "Hex", "ASCII"]
    }
    ListView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        model: Configurator.rows
        ScrollBar.vertical: ScrollBar {}
        delegate: ItemDelegate {
            id: row
            required property traffic modelData
            width: ListView.view.width
            leftPadding: 12
            rightPadding: 12
            highlighted: modelData.number === Configurator.selected
            Accessible.name: "row " + modelData.number
            onClicked: Configurator.selectRow(modelData.number)
            contentItem: Cells { texts: [row.modelData.number, row.modelData.side.toUpperCase(), row.modelData.count, row.modelData.hex, row.modelData.ascii] }
        }
    }
}
