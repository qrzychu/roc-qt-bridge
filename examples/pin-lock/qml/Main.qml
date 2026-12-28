import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// Door is the one Roc object. Its props say how the lock is (status,
// tries_left, note); the PIN itself stays in Roc.
ApplicationWindow {
    width: 360
    height: 240
    visible: true
    title: "PIN lock"

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 8

        Label {
            text: "Status: " + Door.status
            font.pixelSize: 20
            Accessible.name: text
        }
        Label {
            visible: Door.status === "Closed"
            text: "Tries left: " + Door.tries_left
            Accessible.name: text
        }
        TextField {
            id: pin
            Layout.fillWidth: true
            placeholderText: "PIN"
            Accessible.name: "PIN"
            echoMode: TextInput.Password
            enabled: Door.status !== "Blocked"
            onAccepted: open.clicked()
        }
        RowLayout {
            Button {
                id: open
                text: "Open"
                enabled: Door.status === "Closed"
                onClicked: { Door.tryPin(pin.text); pin.text = "" }
            }
            Button {
                text: "Close"
                enabled: Door.status === "Open"
                onClicked: Door.close()
            }
            Button {
                text: "Change PIN"
                onClicked: { Door.changePin(pin.text); pin.text = "" }
            }
        }
        Label {
            text: Door.note
            color: "firebrick"
            Accessible.name: text
        }
        Item { Layout.fillHeight: true }
    }
}
