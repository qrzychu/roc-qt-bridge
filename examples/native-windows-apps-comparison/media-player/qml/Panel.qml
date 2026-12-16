import QtQuick
import QtQuick.Controls.FluentWinUI3

// A dialog that is open while Roc says so.
Dialog {
    id: dialog

    required property string panel

    anchors.centerIn: parent
    modal: true
    width: 480
    visible: Aurora.panel === panel
    // Closed with Escape, or by a click next to it.
    onClosed: if (Aurora.panel === panel) Aurora.show("Closed")
    footer: DialogButtonBox {
        Button { text: "Done"; highlighted: true; onClicked: Aurora.show("Closed") }
    }
}
