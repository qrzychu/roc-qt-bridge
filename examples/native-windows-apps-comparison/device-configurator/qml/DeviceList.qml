import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

ColumnLayout {
    id: page

    readonly property string hint: Configurator.real ? "HID devices: only " + Configurator.allowed_hid + " can be used." : "Simulated. None of your own devices is touched."

    spacing: 8

    RowLayout {
        spacing: 8
        Label { text: "Devices"; font { pixelSize: 18; weight: Font.DemiBold } }
        Pill { text: Configurator.badge; tone: text === "Removed" ? "#b25d00" : "#2f8dcb" }
        Item { Layout.fillWidth: true }
        Button { text: "Refresh"; onClicked: Configurator.refresh() }
    }

    Switch {
        text: "Virtual Echo Device"
        enabled: Configurator.offline
        checked: Configurator.kind === "echo"
        onToggled: {
            Configurator.useEcho(checked)
            checked = Qt.binding(() => Configurator.kind === "echo")
        }
    }

    ListView {
        id: list
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 2
        model: Configurator.devices
        ScrollBar.vertical: ScrollBar {}
        delegate: ItemDelegate {
            id: device
            required property configuratorDevicesRow modelData
            width: ListView.view.width
            leftPadding: 12
            rightPadding: 12
            topPadding: 8
            bottomPadding: 8
            enabled: Configurator.offline && modelData.allowed
            // The style has no look for a highlighted one that is disabled.
            highlighted: enabled && modelData.address === Configurator.address
            font.bold: modelData.address === Configurator.address
            Accessible.name: modelData.name
            onClicked: Configurator.choose(modelData.address)
            contentItem: RowLayout {
                opacity: device.modelData.allowed ? 1 : 0.5
                spacing: 8
                Pill {
                    Layout.preferredWidth: 46
                    text: device.modelData.bus
                    tone: device.modelData.bus === "COM" ? "#2f8dcb" : "#3a8a4d"
                }
                Label { Layout.fillWidth: true; elide: Text.ElideRight; font.bold: device.font.bold; text: device.modelData.name }
                Label { text: device.modelData.ids; opacity: 0.7; font.family: "Consolas" }
            }
        }
        Label {
            visible: list.count === 0
            text: "No devices."
            opacity: 0.7
        }
    }

    Label {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        font.pixelSize: 12
        opacity: 0.7
        text: page.hint
    }

    ColumnLayout {
        visible: !Configurator.real
        spacing: 0
        Label { text: "Plugged in"; font.weight: Font.DemiBold }
        Repeater {
            model: Configurator.simulated
            delegate: CheckBox {
                id: plug
                required property configuratorSimulatedRow modelData
                text: modelData.name
                checked: modelData.plugged
                Accessible.name: "plug in " + modelData.address
                onToggled: {
                    Configurator.plug(modelData.address, checked)
                    checked = Qt.binding(() => plug.modelData.plugged)
                }
            }
        }
    }

    Label { text: "Open a saved HID device"; font.weight: Font.DemiBold }
    RowLayout {
        spacing: 8
        TextField {
            Layout.fillWidth: true
            placeholderText: "Saved HID path"
            enabled: Configurator.offline
            text: Configurator.saved
            onTextEdited: Configurator.saved = text
        }
        Button {
            text: "Use saved path"
            enabled: Configurator.offline && Configurator.saved !== ""
            onClicked: Configurator.choose(Configurator.saved)
        }
    }

    Switch {
        text: "My real devices"
        enabled: Configurator.offline
        checked: Configurator.real
        onToggled: Configurator.listReal(checked)
    }
}
