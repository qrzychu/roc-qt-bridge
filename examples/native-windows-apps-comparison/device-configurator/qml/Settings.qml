import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

ColumnLayout {
    id: page

    readonly property bool hid: Configurator.kind === "hid"
    readonly property bool serial: Configurator.kind === "serial"

    spacing: 10

    RowLayout {
        spacing: 8
        Label {
            Layout.fillWidth: true
            elide: Text.ElideRight
            text: Configurator.target
            font { pixelSize: 18; weight: Font.DemiBold }
        }
        Button { text: "Disconnect"; enabled: !Configurator.offline; onClicked: Configurator.close() }
        Button { text: "Apply && connect"; Accessible.name: "Apply & connect"; highlighted: true; enabled: Configurator.can_connect; onClicked: Configurator.open() }
    }

    RowLayout {
        visible: !page.hid
        spacing: 10
        uniformCellSizes: true
        Choice { label: "Baud"; options: ["9600", "19200", "38400", "57600", "115200", "230400", "460800", "921600"]; value: Configurator.baud; onPicked: v => Configurator.baud = v }
        Choice { label: "Data bits"; options: ["5", "6", "7", "8"]; value: Configurator.bits; onPicked: v => Configurator.bits = v }
        Choice { label: "Parity"; options: ["None", "Odd", "Even"]; tags: ["NoParity", "Odd", "Even"]; value: Configurator.parity; onPicked: v => Configurator.parity = v }
        Choice { label: "Stop bits"; options: ["1", "1.5", "2"]; tags: ["One", "OnePointFive", "Two"]; value: Configurator.stops; onPicked: v => Configurator.stops = v }
        Choice { label: "Flow control"; options: ["None", "RTS/CTS", "XON/XOFF"]; tags: ["NoFlow", "RtsCts", "XonXoff"]; value: Configurator.flow; onPicked: v => Configurator.flow = v }
    }
    RowLayout {
        visible: !page.hid
        spacing: 16
        Switch { text: "DTR"; checked: Configurator.dtr; onToggled: Configurator.dtr = checked }
        Switch { text: "RTS"; checked: Configurator.rts; enabled: Configurator.flow !== "RtsCts"; onToggled: Configurator.rts = checked }
        Item { Layout.fillWidth: true }
        Label { text: "Applying opens the port again."; font.pixelSize: 12; opacity: 0.7 }
        Button { visible: page.serial; text: "Flush output"; enabled: Configurator.online; onClicked: Configurator.flushOutput() }
    }
    Label {
        visible: page.hid
        text: "The report ID is the first byte. It is 00 if the device has no report IDs."
        font.pixelSize: 12
        opacity: 0.7
    }
    RowLayout {
        visible: !page.serial
        spacing: 10
        ColumnLayout {
            spacing: 4
            Label { text: "HID feature report · hex"; font.pixelSize: 12 }
            TextField {
                Layout.fillWidth: true
                Accessible.name: "HID feature report · hex"
                font.family: "Consolas"
                text: Configurator.feature
                onTextEdited: Configurator.feature = text
            }
        }
        Button { Layout.alignment: Qt.AlignBottom; text: "Get feature"; enabled: Configurator.online; onClicked: Configurator.readFeature() }
        Button { Layout.alignment: Qt.AlignBottom; text: "Set feature"; enabled: Configurator.online; onClicked: Configurator.writeFeature() }
    }
}
